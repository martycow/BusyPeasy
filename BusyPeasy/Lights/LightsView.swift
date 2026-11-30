import SwiftUI

/// "Свет": every lamp the app found, with a switch, brightness, color and warmth; rooms and saved scenes.
struct LightsView: View {
    private let model = LightsModel.shared
    @State private var sceneName = ""
    @State private var namingScene = false
    @State private var editing: String?

    var body: some View {
        Screen("Свет", subtitle: subtitle) {
            Button { Task { await model.scan() } } label: {
                if model.scanning { ProgressView().controlSize(.small) } else { Label("Найти лампы", systemImage: "arrow.clockwise") }
            }
            .disabled(model.scanning)
        } content: {
            if let error = model.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            if model.effectRunning {
                Label("Сейчас светом управляет раздел «Музыка». Ручные изменения вернутся к эффекту через секунду.", systemImage: "waveform")
                    .foregroundStyle(.secondary)
            }

            if model.lights.isEmpty {
                EmptyHint(symbol: "lightbulb.slash", title: "Лампы не найдены",
                          message: "Включите «Управление по LAN» для каждой лампы в приложении Govee Home (лампа → настройки). Mac и лампы должны быть в одной сети. Затем нажмите «Найти лампы».",
                          actionTitle: "Найти лампы") { Task { await model.scan() } }
            } else {
                allCard
                scenesCard
                let rooms = model.rooms
                ForEach(rooms, id: \.self) { room in
                    roomCard(room, lights: model.lights.filter { $0.room == room })
                }
                let loose = model.lights.filter { $0.room.isEmpty }
                if !loose.isEmpty {
                    roomCard(rooms.isEmpty ? "Лампы" : "Без комнаты", lights: loose, isRoom: false)
                }
            }
        }
        .alert("Сохранить сцену", isPresented: $namingScene) {
            TextField("Название", text: $sceneName)
            Button("Сохранить") {
                let name = sceneName.trimmingCharacters(in: .whitespaces)
                model.captureScene(name: name.isEmpty ? "Сцена \(model.scenes.count + 1)" : name)
                sceneName = ""
            }
            Button("Отмена", role: .cancel) { sceneName = "" }
        } message: {
            Text("Запомнит, что сейчас показывает каждая лампа: включена ли, яркость и цвет.")
        }
    }

    private var subtitle: String {
        let total = model.activeLights.count
        if total == 0 { return "Лампы Govee в локальной сети, без облака" }
        return "Горит \(model.onCount) из \(total). Управление напрямую по локальной сети."
    }

    private var allCard: some View {
        Card("Весь свет", symbol: "lightbulb.2.fill") {
            HStack(spacing: 12) {
                Button { model.setAll(.power(true)) } label: { Label("Включить", systemImage: "power") }
                Button { model.setAll(.power(false)) } label: { Label("Выключить", systemImage: "poweroff") }
                Divider().frame(height: 20)
                Image(systemName: "sun.min").foregroundStyle(.secondary)
                Slider(value: Binding(get: { averageBrightness }, set: { model.setAll(.brightness(Int($0))) }), in: 1...100)
                    .frame(maxWidth: 220)
                Image(systemName: "sun.max").foregroundStyle(.secondary)
                Divider().frame(height: 20)
                ColorPicker("Цвет", selection: Binding(get: { Color(RGBA(255, 255, 255)) }, set: { model.setAll(.color($0.rgba)) }), supportsOpacity: false)
                Menu("Белый") {
                    ForEach([(2700, "Тёплый"), (3500, "Мягкий"), (4500, "Нейтральный"), (5500, "Дневной"), (6500, "Холодный")], id: \.0) { kelvin, name in
                        Button("\(name) · \(kelvin) K") { model.setAll(.kelvin(kelvin)) }
                    }
                }.fixedSize()
            }
        }
    }

    private var averageBrightness: Double {
        let lit = model.activeLights.compactMap { model.states[$0.id]?.brightness }
        return lit.isEmpty ? 100 : Double(lit.reduce(0, +)) / Double(lit.count)
    }

    private var scenesCard: some View {
        Card("Сцены", symbol: "theatermasks") {
            if model.scenes.isEmpty {
                Text("Настройте лампы как нравится и сохраните это одной кнопкой. Сцены можно включать из меню-бара, правил автоматизации и команд.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            FlowRow {
                ForEach(model.scenes) { scene in
                    Button { model.apply(scene: scene.id) } label: {
                        HStack(spacing: 6) {
                            HStack(spacing: -4) {
                                ForEach(Array(scene.states.values.prefix(4).enumerated()), id: \.offset) { _, state in
                                    Circle().fill(state.on ? Color(state.kelvin > 0 ? RGBA(255, 217, 160) : state.color) : Color.gray.opacity(0.3))
                                        .frame(width: 12, height: 12).overlay(Circle().stroke(.background, lineWidth: 1))
                                }
                            }
                            Text(scene.name)
                        }
                    }
                    .contextMenu {
                        Button("Записать заново из текущего света") {
                            var updated = scene
                            var states: [String: LightState] = [:]
                            for light in model.activeLights { if let s = model.states[light.id] { states[light.id] = s } }
                            updated.states = states
                            model.saveScene(updated)
                        }
                        Button("Удалить", role: .destructive) { model.deleteScene(scene.id) }
                    }
                }
                Button { namingScene = true } label: { Label("Сохранить текущий свет", systemImage: "plus") }
            }
        }
    }

    private func roomCard(_ title: String, lights: [Light], isRoom: Bool = true) -> some View {
        Card(title, symbol: isRoom ? "sofa" : "lightbulb") {
            if isRoom {
                HStack {
                    Button("Включить комнату") { model.setAll(.power(true), room: title) }
                    Button("Выключить комнату") { model.setAll(.power(false), room: title) }
                }.controlSize(.small)
            }
            ForEach(lights) { light in
                LightRow(light: light, editing: $editing)
                if light.id != lights.last?.id { Divider() }
            }
        }
    }
}

private struct LightRow: View {
    let light: Light
    @Binding var editing: String?
    private let model = LightsModel.shared
    @State private var name = ""
    @State private var room = ""

    var body: some View {
        let state = model.states[light.id] ?? LightState(on: false)
        let online = model.online.contains(light.id)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Circle()
                    .fill(state.on ? Color(state.kelvin > 0 ? Self.kelvinColor(state.kelvin) : state.color) : Color.gray.opacity(0.25))
                    .frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(.white.opacity(0.15)))
                    .shadow(color: state.on ? Color(state.kelvin > 0 ? Self.kelvinColor(state.kelvin) : state.color).opacity(0.6) : .clear, radius: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(light.name).font(.headline).foregroundStyle(light.enabled ? .primary : .secondary)
                    Text("\(light.model) · \(light.address)\(online ? "" : " · не отвечает")")
                        .font(.caption).foregroundStyle(online ? Color.secondary : Color.orange)
                }
                Spacer()
                Slider(value: Binding(get: { Double(state.brightness) }, set: { model.set(.brightness(Int($0)), for: light.id) }), in: 1...100)
                    .frame(width: 150).disabled(!online)
                ColorPicker("", selection: Binding(get: { Color(state.kelvin > 0 ? Self.kelvinColor(state.kelvin) : state.color) }, set: { model.set(.color($0.rgba), for: light.id) }), supportsOpacity: false)
                    .labelsHidden().disabled(!online)
                Menu {
                    ForEach([(2700, "Тёплый"), (3500, "Мягкий"), (4500, "Нейтральный"), (5500, "Дневной"), (6500, "Холодный")], id: \.0) { kelvin, title in
                        Button("\(title) · \(kelvin) K") { model.set(.kelvin(kelvin), for: light.id) }
                    }
                } label: { Image(systemName: "thermometer.sun") }
                .menuIndicator(.hidden).fixedSize().disabled(!online).help("Белый свет: от тёплого до холодного")
                Toggle("", isOn: Binding(get: { state.on }, set: { model.set(.power($0), for: light.id) }))
                    .toggleStyle(.switch).labelsHidden().disabled(!online)
                Menu {
                    Button("Переименовать и выбрать комнату") {
                        name = light.name; room = light.room; editing = light.id
                    }
                    Button("Мигнуть, чтобы найти") { identify() }
                    Button(light.enabled ? "Не трогать в общих командах" : "Учитывать в общих командах") { model.setEnabled(light.id, !light.enabled) }
                    Divider()
                    Button("Забыть лампу", role: .destructive) { model.forget(light.id) }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuIndicator(.hidden).fixedSize()
            }
            if editing == light.id {
                HStack {
                    TextField("Название", text: $name).textFieldStyle(.roundedBorder)
                    TextField("Комната", text: $room).textFieldStyle(.roundedBorder).frame(maxWidth: 180)
                    Button("Готово") {
                        model.rename(light.id, to: name.trimmingCharacters(in: .whitespaces).isEmpty ? light.name : name)
                        model.setRoom(light.id, room.trimmingCharacters(in: .whitespaces))
                        editing = nil
                    }.keyboardShortcut(.defaultAction)
                    Button("Отмена") { editing = nil }
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// Three quick blinks, then the lamp returns to how it was.
    private func identify() {
        let before = model.states[light.id] ?? LightState()
        Task {
            for _ in 0..<3 {
                await model.apply(LightState(on: true, brightness: 100, color: RGBA(0, 120, 255), kelvin: 0), to: light.id)
                try? await Task.sleep(for: .milliseconds(350))
                await model.apply(LightState(on: true, brightness: 100, color: RGBA(255, 255, 255), kelvin: 0), to: light.id)
                try? await Task.sleep(for: .milliseconds(350))
            }
            await model.apply(before, to: light.id)
        }
    }

    static func kelvinColor(_ kelvin: Int) -> RGBA {
        let t = max(0, min(1, Double(kelvin - 2000) / 7000))
        return RGBA(255, 170, 80).mixed(with: RGBA(200, 225, 255), t)
    }
}

/// Lays out children left to right and wraps to the next line.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let s = view.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: maxX, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for view in subviews {
            let s = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
