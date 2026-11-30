import SwiftUI

/// "Свет": every lamp the app found, with a switch, brightness, color and warmth; groups of lamps and saved scenes.
struct LightsView: View {
    private let model = LightsModel.shared
    @State private var sceneName = ""
    @State private var namingScene = false
    /// Lamp or group whose name is being typed.
    @State private var renaming: String?
    @State private var newGroup = false
    @State private var editingGroup: String?

    var body: some View {
        Screen(L("Свет"), subtitle: subtitle) {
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
                EmptyHint(symbol: "lightbulb.slash", title: L("Лампы не найдены"),
                          message: L("Включите «Управление по LAN» для каждой лампы в приложении Govee Home (лампа → настройки). Mac и лампы должны быть в одной сети. Затем нажмите «Найти лампы»."),
                          actionTitle: L("Найти лампы")) { Task { await model.scan() } }
            } else {
                allCard
                groupsCard
                scenesCard
                lampsCard
            }
        }
        .alert("Сохранить сцену", isPresented: $namingScene) {
            TextField("Название", text: $sceneName)
            Button("Сохранить") {
                let name = sceneName.trimmingCharacters(in: .whitespaces)
                model.captureScene(name: name.isEmpty ? String(localized: "Сцена \(model.scenes.count + 1)") : name)
                sceneName = ""
            }
            Button("Отмена", role: .cancel) { sceneName = "" }
        } message: {
            Text("Запомнит, что сейчас показывает каждая лампа: включена ли, яркость и цвет.")
        }
    }

    private var subtitle: String {
        let total = model.activeLights.count
        if total == 0 { return L("Лампы Govee в локальной сети, без облака") }
        return String(localized: "Горит \(model.onCount) из \(total). Управление напрямую по локальной сети.")
    }

    private var allCard: some View {
        Card(L("Весь свет"), symbol: "lightbulb.2.fill") {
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
                WhiteMenu { model.setAll(.kelvin($0)) }
            }
        }
    }

    private var averageBrightness: Double {
        let lit = model.activeLights.compactMap { model.states[$0.id]?.brightness }
        return lit.isEmpty ? 100 : Double(lit.reduce(0, +)) / Double(lit.count)
    }

    // MARK: Groups

    private var groupsCard: some View {
        Card(L("Группы"), symbol: "square.on.square") {
            if model.groups.isEmpty {
                Text("Объедините несколько ламп, чтобы управлять ими как одной: например, все лампочки торшера или весь свет за монитором. Одна лампа может быть в нескольких группах.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(model.groups) { group in
                GroupRow(group: group, renaming: $renaming, editing: $editingGroup)
                Divider()
            }
            Button { newGroup = true } label: { Label("Новая группа", systemImage: "plus") }
                .popover(isPresented: $newGroup, arrowEdge: .bottom) {
                    GroupEditor(group: nil) { newGroup = false }
                }
        }
    }

    private var scenesCard: some View {
        Card(L("Сцены"), symbol: "theatermasks") {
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
                                    Circle().fill(state.on ? Color(LightsView.shown(state)) : Color.gray.opacity(0.3))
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

    private var lampsCard: some View {
        Card(L("Лампы"), symbol: "lightbulb") {
            Text("Перетащите лампу за значок слева, чтобы поменять порядок. Щёлкните по названию, чтобы переименовать.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(model.lights) { light in
                LightRow(light: light, renaming: $renaming)
                    .dropDestination(for: String.self) { items, _ in
                        guard let dragged = items.first, dragged != light.id else { return false }
                        withAnimation { model.move(dragged, before: light.id) }
                        return true
                    }
                if light.id != model.lights.last?.id { Divider() }
            }
            // a strip under the last lamp, to drop a lamp at the very end
            Color.clear.frame(height: 10)
                .dropDestination(for: String.self) { items, _ in
                    guard let dragged = items.first else { return false }
                    withAnimation { model.move(dragged, before: nil) }
                    return true
                }
        }
    }

    /// The color a lamp shows: its color, or a tint for white light.
    static func shown(_ state: LightState) -> RGBA {
        state.kelvin > 0 ? kelvinColor(state.kelvin) : state.color
    }

    static func kelvinColor(_ kelvin: Int) -> RGBA {
        let t = max(0, min(1, Double(kelvin - 2000) / 7000))
        return RGBA(255, 170, 80).mixed(with: RGBA(200, 225, 255), t)
    }
}

/// White light from warm to cold.
private struct WhiteMenu: View {
    var compact = false
    let pick: (Int) -> Void

    var body: some View {
        Menu {
            Button("Тёплый · 2700 K") { pick(2700) }
            Button("Мягкий · 3500 K") { pick(3500) }
            Button("Нейтральный · 4500 K") { pick(4500) }
            Button("Дневной · 5500 K") { pick(5500) }
            Button("Холодный · 6500 K") { pick(6500) }
        } label: {
            if compact { Image(systemName: "thermometer.sun") } else { Text("Белый") }
        }
        .menuIndicator(compact ? .hidden : .visible)
        .fixedSize()
        .help("Белый свет: от тёплого до холодного")
    }
}

/// A name that turns into a text field when clicked.
private struct EditableName: View {
    let id: String
    let name: String
    @Binding var renaming: String?
    var dimmed = false
    let commit: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        if renaming == id {
            TextField("Название", text: $draft)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 240)
                .focused($focused)
                .onAppear { draft = name; focused = true }
                .onSubmit { finish() }
                .onExitCommand { renaming = nil }
                .onChange(of: focused) { _, now in if !now, renaming == id { finish() } }
        } else {
            HStack(spacing: 5) {
                Text(name).font(.headline).foregroundStyle(dimmed ? .secondary : .primary).lineLimit(1)
                Image(systemName: "pencil").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .onTapGesture { renaming = id }
            .help("Переименовать")
        }
    }

    private func finish() {
        let cleaned = draft.trimmingCharacters(in: .whitespaces)
        if !cleaned.isEmpty, cleaned != name { commit(cleaned) }
        renaming = nil
    }
}

private struct LightRow: View {
    let light: Light
    @Binding var renaming: String?
    private let model = LightsModel.shared

    var body: some View {
        let state = model.states[light.id] ?? LightState(on: false)
        let online = model.online.contains(light.id)
        let shown = LightsView.shown(state)
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .frame(width: 16, height: 26)
                .contentShape(Rectangle())
                .draggable(light.id) {
                    Label(light.name, systemImage: "lightbulb").padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                }
                .help("Перетащите, чтобы поменять порядок")
            Circle()
                .fill(state.on ? Color(shown) : Color.gray.opacity(0.25))
                .frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(.white.opacity(0.15)))
                .shadow(color: state.on ? Color(shown).opacity(0.6) : .clear, radius: 6)
            VStack(alignment: .leading, spacing: 2) {
                EditableName(id: light.id, name: light.name, renaming: $renaming, dimmed: !light.enabled) { model.rename(light.id, to: $0) }
                HStack(spacing: 6) {
                    Text("\(light.model) · \(light.address)\(online ? "" : L(" · не отвечает"))")
                        .font(.caption).foregroundStyle(online ? Color.secondary : Color.orange)
                    ForEach(model.groups(of: light.id)) { group in
                        Text(group.name).font(.caption2).padding(.horizontal, 6).padding(.vertical, 1)
                            .background(.tint.opacity(0.18), in: Capsule())
                    }
                }
            }
            Spacer(minLength: 8)
            Slider(value: Binding(get: { Double(state.brightness) }, set: { model.set(.brightness(Int($0)), for: light.id) }), in: 1...100)
                .frame(width: 150).disabled(!online)
            ColorPicker("", selection: Binding(get: { Color(shown) }, set: { model.set(.color($0.rgba), for: light.id) }), supportsOpacity: false)
                .labelsHidden().disabled(!online)
            WhiteMenu(compact: true) { model.set(.kelvin($0), for: light.id) }.disabled(!online)
            Toggle("", isOn: Binding(get: { state.on }, set: { model.set(.power($0), for: light.id) }))
                .toggleStyle(.switch).labelsHidden().disabled(!online)
            Menu {
                Button("Переименовать") { renaming = light.id }
                Menu("Группы") {
                    ForEach(model.groups) { group in
                        let member = group.lightIDs.contains(light.id)
                        Button {
                            model.setMembership(light.id, in: group.id, !member)
                        } label: {
                            if member { Label(group.name, systemImage: "checkmark") } else { Text(group.name) }
                        }
                    }
                    if !model.groups.isEmpty { Divider() }
                    Button("Новая группа с этой лампой") {
                        let group = model.addGroup(name: "", lightIDs: [light.id])
                        renaming = group.id
                    }
                }
                Divider()
                Button("Выше") { model.shift(light.id, by: -1) }.disabled(model.lights.first?.id == light.id)
                Button("Ниже") { model.shift(light.id, by: 1) }.disabled(model.lights.last?.id == light.id)
                Divider()
                Button("Мигнуть, чтобы найти") { identify() }
                Button(light.enabled ? "Не трогать в общих командах" : L("Учитывать в общих командах")) { model.setEnabled(light.id, !light.enabled) }
                Divider()
                Button("Забыть лампу", role: .destructive) { model.forget(light.id) }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuIndicator(.hidden).fixedSize()
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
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
}

private struct GroupRow: View {
    let group: LightGroup
    @Binding var renaming: String?
    @Binding var editing: String?
    private let model = LightsModel.shared

    var body: some View {
        let members = model.lights(in: group)
        let state = model.state(of: group)
        let anyOnline = members.contains { model.online.contains($0.id) }
        HStack(spacing: 12) {
            HStack(spacing: -8) {
                ForEach(members.prefix(4)) { light in
                    let s = model.states[light.id]
                    Circle().fill(s?.on == true ? Color(LightsView.shown(s!)) : Color.gray.opacity(0.3))
                        .frame(width: 22, height: 22).overlay(Circle().stroke(.background, lineWidth: 1.5))
                }
            }
            .frame(minWidth: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                EditableName(id: group.id, name: group.name, renaming: $renaming) { name in
                    var updated = group
                    updated.name = name
                    model.updateGroup(updated)
                }
                Text(members.isEmpty ? L("В группе нет ламп") : members.map(\.name).joined(separator: ", "))
                    .font(.caption).foregroundStyle(members.isEmpty ? Color.orange : Color.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Slider(value: Binding(get: { Double(state.brightness) }, set: { model.set(.brightness(Int($0)), group: group.id) }), in: 1...100)
                .frame(width: 150).disabled(!anyOnline)
            ColorPicker("", selection: Binding(get: { Color(LightsView.shown(state)) }, set: { model.set(.color($0.rgba), group: group.id) }), supportsOpacity: false)
                .labelsHidden().disabled(!anyOnline)
            WhiteMenu(compact: true) { model.set(.kelvin($0), group: group.id) }.disabled(!anyOnline)
            Toggle("", isOn: Binding(get: { state.on }, set: { model.set(.power($0), group: group.id) }))
                .toggleStyle(.switch).labelsHidden().disabled(!anyOnline)
            Menu {
                Button("Переименовать") { renaming = group.id }
                Button("Изменить состав") { editing = group.id }
                Divider()
                Button("Выше") { model.shiftGroup(group.id, by: -1) }.disabled(model.groups.first?.id == group.id)
                Button("Ниже") { model.shiftGroup(group.id, by: 1) }.disabled(model.groups.last?.id == group.id)
                Divider()
                Button("Удалить группу", role: .destructive) { model.deleteGroup(group.id) }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuIndicator(.hidden).fixedSize()
            .popover(isPresented: Binding(get: { editing == group.id }, set: { if !$0 { editing = nil } }), arrowEdge: .trailing) {
                GroupEditor(group: group) { editing = nil }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Name and members of a group: for a new group, or to change an existing one.
private struct GroupEditor: View {
    let group: LightGroup?
    let done: () -> Void
    private let model = LightsModel.shared
    @State private var name = ""
    @State private var picked: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(group == nil ? "Новая группа" : L("Состав группы")).font(.headline)
            TextField("Название, например «Торшер»", text: $name).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.lights) { light in
                        Toggle(isOn: Binding(get: { picked.contains(light.id) }, set: { on in
                            if on { picked.insert(light.id) } else { picked.remove(light.id) }
                        })) {
                            HStack(spacing: 6) {
                                Text(light.name)
                                Text(light.model).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 240)
            HStack {
                Text("Выбрано: \(picked.count)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Отмена", action: done)
                Button(group == nil ? "Создать" : L("Сохранить")) {
                    // keep the order of the lamp list
                    let ids = model.lights.map(\.id).filter { picked.contains($0) }
                    if var updated = group {
                        let cleaned = name.trimmingCharacters(in: .whitespaces)
                        if !cleaned.isEmpty { updated.name = cleaned }
                        updated.lightIDs = ids
                        model.updateGroup(updated)
                    } else {
                        model.addGroup(name: name, lightIDs: ids)
                    }
                    done()
                }
                .buttonStyle(.borderedProminent)
                .disabled(picked.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear {
            name = group?.name ?? ""
            picked = Set(group?.lightIDs ?? [])
        }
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
