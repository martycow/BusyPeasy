import SwiftUI

/// "Устройство": connection to the bar, its basic settings, the timer and the buttons.
struct DeviceView: View {
    private let device = DeviceModel.shared
    @State private var password = ""
    @State private var newPassword = ""
    @State private var nameDraft = ""
    @State private var note: String?
    @State private var snapshot: PixelBuffer?

    var body: some View {
        @Bindable var device = device
        Screen(L("Устройство"), subtitle: L("Связь с BUSY Bar по Wi-Fi или USB, без облака")) {
            Card(L("Связь"), symbol: "cable.connector") {
                HStack {
                    TextField("Адрес бара", text: $device.host).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                        .onSubmit { Task { await device.refreshStatus() } }
                    Button("Проверить") { Task { await device.refreshStatus() } }
                    Button {
                        Task {
                            device.host = ""
                            await device.discover()
                        }
                    } label: {
                        if device.searching { ProgressView().controlSize(.small) } else { Text("Найти сам") }
                    }
                    Spacer()
                    StatusDot(text: device.reachable == true ? L("На связи") : (device.reachable == nil ? L("Ищу…") : L("Не отвечает")),
                              color: device.reachable == true ? .green : (device.reachable == nil ? .gray : .red))
                }
                Text("По USB адрес всегда 10.0.4.20. По Wi-Fi — адрес из меню бара: Settings → Wi-Fi → сеть → View IP Address.")
                    .font(.caption).foregroundStyle(.secondary)
                if device.reachable == true {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                        GridRow { Text("Прошивка").foregroundStyle(.secondary); Text(device.status.firmware) }
                        GridRow { Text("Версия API").foregroundStyle(.secondary); Text(device.status.api) }
                        GridRow { Text("Батарея").foregroundStyle(.secondary); Text(String(localized: "\(device.status.battery)%\(device.status.charging ? L(", заряжается") : "")")) }
                        GridRow { Text("Работает").foregroundStyle(.secondary); Text(device.status.uptime) }
                    }
                    .font(.callout)
                } else if let error = device.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }
            }

            Card(L("Пароль API"), symbol: "lock.shield") {
                if device.accessMode == "enabled" {
                    Label("Сейчас баром может управлять любой, кто подключён к вашей Wi-Fi сети: пароль не задан.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    HStack {
                        SecureField("Новый пароль: 4–10 цифр", text: $newPassword).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                        Button("Задать пароль") {
                            Task {
                                if let error = await device.protect(with: newPassword) {
                                    note = error
                                } else {
                                    note = L("Пароль задан и сохранён в Связке ключей. Другим приложениям, которые управляют баром по Wi-Fi, он тоже понадобится.")
                                    newPassword = ""
                                }
                            }
                        }
                        .disabled(!(4...10).contains(newPassword.count) || !newPassword.allSatisfy(\.isNumber))
                    }
                } else if device.accessMode == "key" {
                    Label("Доступ по Wi-Fi защищён паролем.", systemImage: "checkmark.shield.fill").foregroundStyle(.green)
                }
                HStack {
                    SecureField("Пароль, если бар его требует", text: $password).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                    Button("Сохранить") {
                        device.token = password
                        password = ""
                        note = L("Пароль сохранён в Связке ключей.")
                        Task { await device.refreshStatus() }
                    }.disabled(password.isEmpty)
                    if device.token != nil {
                        Button("Забыть пароль") { device.token = nil; note = L("Пароль удалён из Связки ключей.") }
                    }
                }
                if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
            }

            Card(L("Экран и звук"), symbol: "sun.max") {
                HStack {
                    Toggle("Яркость сама подстраивается", isOn: Binding(get: { device.brightness == "auto" }, set: { device.setBrightness($0 ? "auto" : "60") }))
                    if device.brightness != "auto" {
                        Slider(value: Binding(get: { Double(device.brightness) ?? 60 }, set: { device.setBrightness(String(Int($0))) }), in: 0...100).frame(maxWidth: 240)
                        Text("\(device.brightness)%").monospacedDigit().frame(width: 44)
                    }
                }
                HStack {
                    Text("Громкость")
                    Slider(value: Binding(get: { Double(device.volume) }, set: { device.setVolume(Int($0)) }), in: 0...100).frame(maxWidth: 240)
                    Text("\(device.volume)%").monospacedDigit().frame(width: 44)
                }
                HStack {
                    Text("Имя бара")
                    TextField(device.name, text: $nameDraft).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                    Button("Переименовать") { device.rename(nameDraft); nameDraft = "" }.disabled(nameDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                HStack {
                    Text("Приоритет рисования")
                    Stepper(value: $device.priority, in: 1...100) { Text("\(device.priority)").monospacedDigit() }
                    Text("Встроенные приложения бара — около 50, сессия BUSY — 90. При 60 виджеты видны поверх часов бара, но уступают таймеру.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Card(L("Таймер"), symbol: "timer") {
                HStack(spacing: 10) {
                    Text("Сейчас: \(device.busy.phase)").font(.headline)
                    Spacer()
                    Button { device.startBusy(slot: "busy") } label: { Label("Старт BUSY", systemImage: "play.fill") }
                    Button { device.startBusy(slot: "custom") } label: { Label("Старт CUSTOM", systemImage: "play") }
                    Button { device.stopBusy() } label: { Label("Стоп", systemImage: "stop.fill") }.disabled(!device.busy.isRunning)
                }
                Text("Запускает сессию, сохранённую в бар для режима BUSY или CUSTOM — как кнопка на корпусе.").font(.caption).foregroundStyle(.secondary)
            }

            Card(L("Кнопки бара"), symbol: "dpad") {
                HStack(spacing: 8) {
                    ForEach([("busy", "BUSY"), ("custom", "CUSTOM"), ("apps", "APPS"), ("settings", "SETTINGS"), ("off", "OFF")], id: \.0) { key, title in
                        Button(title) { device.press(key) }
                    }
                    Divider().frame(height: 20)
                    Button { device.press("up") } label: { Image(systemName: "chevron.up") }
                    Button { device.press("down") } label: { Image(systemName: "chevron.down") }
                    Button("OK") { device.press("ok") }
                    Button { device.press("back") } label: { Image(systemName: "arrow.uturn.backward") }
                    Button { device.press("start") } label: { Image(systemName: "playpause.fill") }
                }
                HStack(alignment: .center, spacing: 12) {
                    Button("Что сейчас на экране бара") {
                        Task { snapshot = try? await device.client.screen() }
                    }
                    if let snapshot { PixelPreview(buffer: snapshot, scale: 4) }
                }
            }
        }
    }
}
