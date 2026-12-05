import ServiceManagement
import SwiftUI

/// The icon in the menu bar: filled while the bar is busy.
struct MenuBarLabel: View {
    private let device = DeviceModel.shared

    var body: some View {
        Image(systemName: device.busy.isBusy ? "rectangle.inset.filled.badge.record" : (device.reachable == true ? "rectangle.inset.filled" : "rectangle.dashed"))
    }
}

/// The panel under the menu bar icon: the bar's screen, pages, timer and lights at a glance.
struct MenuBarPanel: View {
    private let device = DeviceModel.shared
    private let engine = ScreenEngine.shared
    private let lights = LightsModel.shared
    private let music = MusicEngine.shared
    @Environment(\.openWindow) private var openWindow
    @State private var message = ""

    var body: some View {
        @Bindable var engine = engine
        VStack(alignment: .leading, spacing: 12) {
            LiveBarPreview(scale: 4)
                .frame(maxWidth: .infinity)

            HStack {
                Toggle("На баре", isOn: $engine.enabled).toggleStyle(.switch).controlSize(.small)
                Spacer()
                Button { engine.previous() } label: { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
                ShowingName().font(.callout).frame(maxWidth: 130)
                Button { engine.next() } label: { Image(systemName: "chevron.right") }.buttonStyle(.borderless)
            }

            HStack {
                TextField("Сообщение на бар", text: $message).textFieldStyle(.roundedBorder).onSubmit(send)
                Button { send() } label: { Image(systemName: "paperplane.fill") }.disabled(message.isEmpty)
            }

            Divider()

            HStack {
                Label("Таймер: \(device.busy.phase)", systemImage: "timer").font(.callout)
                Spacer()
                if device.busy.isRunning {
                    Button("Стоп") { device.stopBusy() }.controlSize(.small)
                } else {
                    Button("Старт") { device.startBusy() }.controlSize(.small)
                }
            }

            Divider()

            HStack {
                Label(musicTitle, systemImage: "waveform").font(.callout).lineLimit(1)
                    .foregroundStyle(music.isOn ? .primary : .secondary)
                Spacer()
                Button(music.isOn ? "Остановить" : L("Слушать")) { music.toggle() }.controlSize(.small)
            }
            if music.isOn {
                HStack {
                    Toggle("Свет", isOn: Binding(get: { music.settings.lightsOn }, set: { music.settings.lightsOn = $0 }))
                    Toggle("Экран бара", isOn: Binding(get: { music.settings.visualizer }, set: { music.settings.visualizer = $0 }))
                    Spacer()
                    if engine.owner == .guest, engine.guestMode == .instead {
                        Button("К страницам") { engine.dismissGuest() }.controlSize(.small)
                    }
                }
                .toggleStyle(.checkbox).controlSize(.small)
            }

            if !lights.lights.isEmpty {
                Divider()
                HStack {
                    Label("Свет: \(lights.onCount) из \(lights.activeLights.count)", systemImage: "lightbulb.2").font(.callout)
                    Spacer()
                    Button("Вкл") { lights.setAll(.power(true)) }.controlSize(.small)
                    Button("Выкл") { lights.setAll(.power(false)) }.controlSize(.small)
                }
                if !lights.scenes.isEmpty {
                    FlowRow(spacing: 6) {
                        ForEach(lights.scenes) { scene in
                            Button(scene.name) { lights.apply(scene: scene.id) }.controlSize(.small)
                        }
                    }
                }
                ForEach(lights.groups) { group in
                    HStack {
                        let state = lights.state(of: group)
                        Image(systemName: "square.on.square").font(.caption).foregroundStyle(state.on ? Color(LightsView.shown(state)) : Color.gray.opacity(0.5)).frame(width: 12)
                        Text(group.name).font(.callout.weight(.medium)).lineLimit(1)
                        Spacer()
                        Toggle("", isOn: Binding(get: { state.on }, set: { lights.set(.power($0), group: group.id) }))
                            .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    }
                }
                ForEach(lights.activeLights.prefix(8)) { light in
                    HStack {
                        let state = lights.states[light.id]
                        Circle().fill(state?.on == true ? Color(state!.kelvin > 0 ? RGBA(255, 217, 160) : state!.color) : Color.gray.opacity(0.3)).frame(width: 10, height: 10)
                        Text(light.name).font(.callout).lineLimit(1)
                        Spacer()
                        Toggle("", isOn: Binding(get: { state?.on ?? false }, set: { lights.set(.power($0), for: light.id) }))
                            .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    }
                }
            }

            Divider()
            HStack {
                Button("Открыть BusyPeasy") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Выйти") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 330)
    }

    private var musicTitle: String {
        switch music.phase {
        case .off: L("Музыка: не слушаю")
        case .starting: L("Музыка: подключаюсь…")
        case .waitingPermission: L("Музыка: жду разрешения")
        case .waitingForSound: L("Музыка: звука пока нет")
        case .listening: L("Музыка: слушаю")
        case .silent: L("Музыка: тишина")
        case .denied: L("Музыка: нет доступа к звуку")
        case .failed: L("Музыка: не получилось")
        }
    }

    private func send() {
        let text = message.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        engine.notify(text, seconds: max(5, Double(text.count) * 0.45))
        message = ""
    }
}

/// The Settings window.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("Основные", systemImage: "gearshape") }
            AISettingsView().tabItem { Label("ИИ", systemImage: "sparkles") }
            MCPSettingsView().tabItem { Label("Управление", systemImage: "paperplane") }
        }
        .frame(width: 600, height: 520)
    }
}

private struct GeneralSettings: View {
    private let engine = ScreenEngine.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var language = Loc.choice

    var body: some View {
        @Bindable var engine = engine
        Form {
            Section("Запуск") {
                Toggle("Открывать BusyPeasy при входе в систему", isOn: Binding(get: { launchAtLogin }, set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        launchAtLogin = on
                        loginError = nil
                    } catch {
                        loginError = String(localized: "Не получилось изменить автозапуск: \(error.localizedDescription)")
                    }
                }))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.orange) }
                Text("Виджеты на баре, правила автоматизации и синхронизация света работают, только пока приложение запущено. Окно при этом можно закрыть — приложение остаётся в строке меню.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Язык") {
                Picker("Язык интерфейса", selection: $language) {
                    Text("Как в системе").tag("")
                    Text(verbatim: "Русский").tag("ru")
                    Text(verbatim: "English").tag("en")
                }
                .onChange(of: language) { _, new in Loc.choose(new) }
                if language != Loc.launchChoice {
                    HStack {
                        Text("Язык сменится после перезапуска.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Перезапустить сейчас") { AppRelauncher.relaunch() }
                    }
                }
            }
            Section("Экран бара") {
                Toggle("Показывать виджеты на баре", isOn: $engine.enabled)
                Toggle("Листать страницы автоматически", isOn: $engine.rotate)
                Toggle("Уступать экран таймеру BUSY", isOn: $engine.yieldToBusy)
                Text("Пока идёт сессия, бар показывает свой таймер. После неё виджеты возвращаются.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Данные") {
                LabeledContent("Папка с виджетами, страницами и звуками") {
                    Button("Показать в Finder") { NSWorkspace.shared.open(Storage.folder) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Starts a fresh copy of the app and quits this one (used after a language change).
enum AppRelauncher {
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        // wait for this copy to quit, then open the app again
        task.arguments = ["-c", "sleep 1; /usr/bin/open -n \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
