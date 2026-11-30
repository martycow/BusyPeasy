import SwiftUI

/// "Автоматизация": rules that tie the BUSY timer to the lights, the sound and the screen.
struct AutomationView: View {
    private let automation = Automation.shared
    private let lights = LightsModel.shared
    private let device = DeviceModel.shared

    var body: some View {
        @Bindable var automation = automation
        Screen(L("Автоматизация"), subtitle: L("Когда на баре что-то происходит — свет, звук и экран реагируют сами")) {
            Menu {
                ForEach(RuleTrigger.allCases) { trigger in
                    Button { add(trigger) } label: { Label(trigger.title, systemImage: trigger.symbol) }
                }
                Divider()
                Button("Готовый набор «Фокус»") { addFocusSet() }
            } label: { Label("Новое правило", systemImage: "plus") }
            .fixedSize()
        } content: {
            HStack(spacing: 10) {
                Image(systemName: "timer").foregroundStyle(.tint)
                Text("Таймер бара сейчас: \(device.busy.phase)")
                if let left = device.busyLeftMs, device.busy.isRunning {
                    Text(String(format: L("· осталось %d:%02d"), left / 60000, left / 1000 % 60)).foregroundStyle(.secondary)
                }
                Spacer()
                Text("Правила работают, пока BusyPeasy запущен.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if automation.rules.isEmpty {
                EmptyHint(symbol: "bolt.horizontal", title: L("Правил пока нет"),
                          message: L("Например: началась работа — приглушить свет и покрасить его в красный; закончилась — вернуть как было и сыграть мелодию."),
                          actionTitle: L("Добавить набор «Фокус»"), action: addFocusSet)
            }
            ForEach($automation.rules) { $rule in
                ruleCard($rule)
            }

            if !automation.log.isEmpty {
                Card(L("Что срабатывало"), symbol: "list.bullet.rectangle") {
                    ForEach(automation.log.prefix(12), id: \.self) { line in
                        Text(line).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func ruleCard(_ rule: Binding<Rule>) -> some View {
        Card {
            HStack {
                Image(systemName: rule.wrappedValue.trigger.symbol).foregroundStyle(.tint).font(.title3)
                TextField("Название", text: rule.name).textFieldStyle(.plain).font(.headline)
                Spacer()
                Button("Проверить") { automation.run(rule.wrappedValue) }.help(L("Выполнить действия сейчас"))
                Toggle("", isOn: rule.enabled).toggleStyle(.switch).labelsHidden()
                Button { automation.rules.removeAll { $0.id == rule.wrappedValue.id } } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
            }
            Picker("Когда", selection: rule.trigger) {
                ForEach(RuleTrigger.allCases) { Text($0.title).tag($0) }
            }.frame(maxWidth: 360)

            ForEach(rule.actions) { $action in
                HStack {
                    Image(systemName: "arrow.turn.down.right").foregroundStyle(.tertiary)
                    Picker("", selection: $action.kind) {
                        ForEach(RuleAction.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.labelsHidden().frame(width: 250)
                    actionValue($action)
                    Spacer()
                    Button { rule.wrappedValue.actions.removeAll { $0.id == action.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                }
            }
            Button {
                rule.wrappedValue.actions.append(RuleAction(kind: .sound, value: "ding"))
            } label: { Label("Добавить действие", systemImage: "plus") }.controlSize(.small)
        }
        .opacity(rule.wrappedValue.enabled ? 1 : 0.6)
    }

    @ViewBuilder
    private func actionValue(_ action: Binding<RuleAction>) -> some View {
        switch action.wrappedValue.kind {
        case .lightScene:
            if lights.scenes.isEmpty {
                Text("Сначала сохраните сцену в разделе «Свет»").font(.callout).foregroundStyle(.orange)
            } else {
                Picker("", selection: action.value) {
                    Text("Выберите сцену").tag("")
                    ForEach(lights.scenes) { Text($0.name).tag($0.id) }
                }.labelsHidden().frame(maxWidth: 220)
            }
        case .lightsColor:
            HexColorPicker(title: "", hex: Binding(get: { action.wrappedValue.value.isEmpty ? "#FF3B30" : action.wrappedValue.value }, set: { action.wrappedValue.value = $0 })).labelsHidden()
            Text("яркость")
            Slider(value: Binding(get: { Double(action.wrappedValue.level) }, set: { action.wrappedValue.level = Int($0) }), in: 1...100).frame(width: 120)
            Text("\(action.wrappedValue.level)%").monospacedDigit().frame(width: 40)
            groupPicker(action)
        case .sound:
            Picker("", selection: action.value) {
                ForEach(SoundLibrary.shared.sounds) { Text($0.name).tag($0.id) }
            }.labelsHidden().frame(maxWidth: 220)
        case .led:
            HexColorPicker(title: "", hex: Binding(get: { action.wrappedValue.value.isEmpty ? "#FF3B30" : action.wrappedValue.value }, set: { action.wrappedValue.value = $0 })).labelsHidden()
        case .message:
            TextField("Текст", text: action.value).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
        case .page:
            Picker("", selection: action.value) {
                Text("Выберите страницу").tag("")
                ForEach(ScreenEngine.shared.pages) { Text($0.name).tag($0.id) }
            }.labelsHidden().frame(maxWidth: 220)
        case .lightsOff:
            groupPicker(action)
        case .lightsRestore:
            EmptyView()
        }
    }

    /// "Every lamp" or one of the light groups.
    @ViewBuilder
    private func groupPicker(_ action: Binding<RuleAction>) -> some View {
        if !lights.groups.isEmpty {
            Picker("", selection: Binding(get: { action.wrappedValue.group ?? "" }, set: { action.wrappedValue.group = $0.isEmpty ? nil : $0 })) {
                Text("Все лампы").tag("")
                ForEach(lights.groups) { Text($0.name).tag($0.id) }
            }.labelsHidden().frame(maxWidth: 170)
        }
    }

    private func add(_ trigger: RuleTrigger) {
        automation.rules.append(Rule(name: trigger.title, trigger: trigger, actions: [RuleAction(kind: .sound, value: "ding")]))
    }

    /// Three rules that make a complete focus setup without any scenes saved yet.
    private func addFocusSet() {
        automation.rules.append(Rule(name: L("Фокус: свет в красный"), trigger: .busyStarted,
                                     actions: [RuleAction(kind: .lightsColor, value: "#FF3B30", level: 35), RuleAction(kind: .sound, value: "start")]))
        automation.rules.append(Rule(name: L("Отдых: мягкий зелёный"), trigger: .restStarted,
                                     actions: [RuleAction(kind: .lightsColor, value: "#34C759", level: 60), RuleAction(kind: .sound, value: "ding")]))
        automation.rules.append(Rule(name: L("Конец сессии: вернуть свет"), trigger: .busyEnded,
                                     actions: [RuleAction(kind: .lightsRestore), RuleAction(kind: .sound, value: "finish")]))
    }
}
