import Foundation
import Observation

/// What starts a rule.
nonisolated enum RuleTrigger: String, Codable, CaseIterable, Sendable, Identifiable {
    case busyStarted, busyEnded, restStarted, paused, appLaunched

    var id: String { rawValue }
    var title: String {
        switch self {
        case .busyStarted: L("Началась работа (BUSY)")
        case .busyEnded: L("Сессия закончилась")
        case .restStarted: L("Начался отдых")
        case .paused: L("Сессия на паузе")
        case .appLaunched: L("BusyPeasy запустился")
        }
    }
    var symbol: String {
        switch self {
        case .busyStarted: "play.circle.fill"
        case .busyEnded: "stop.circle.fill"
        case .restStarted: "cup.and.saucer.fill"
        case .paused: "pause.circle.fill"
        case .appLaunched: "power"
        }
    }
}

/// One thing a rule does.
nonisolated struct RuleAction: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case lightScene, lightsOff, lightsRestore, lightsColor, sound, led, message, page

        var title: String {
            switch self {
            case .lightScene: L("Включить сцену света")
            case .lightsOff: L("Выключить весь свет")
            case .lightsRestore: L("Вернуть свет как было")
            case .lightsColor: L("Покрасить весь свет")
            case .sound: L("Проиграть звук на баре")
            case .led: L("Мигнуть лампочкой бара")
            case .message: L("Показать сообщение на баре")
            case .page: L("Открыть страницу на баре")
            }
        }
    }

    var id: String = UUID().uuidString
    var kind: Kind
    /// Scene id, sound id, color "#RRGGBB", message text or page id, depending on `kind`.
    var value: String = ""
    /// Brightness for `lightsColor`, 1…100.
    var level: Int = 100
    /// Light group the action is for; nil = every lamp.
    var group: String?
}

nonisolated struct Rule: Codable, Hashable, Sendable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var trigger: RuleTrigger
    var actions: [RuleAction]
    var enabled = true
}

/// "When this happens on the bar, do that": the link between the BUSY timer and the room.
@Observable
final class Automation {
    static let shared = Automation()

    var rules: [Rule] = [] { didSet { if rules != oldValue { Storage.save(rules, to: "rules.json") } } }
    private(set) var log: [String] = []

    private init() {
        rules = Storage.load([Rule].self, from: "rules.json") ?? []
    }

    func start() {
        DeviceModel.shared.onBusyChange = { [weak self] old, new in self?.busyChanged(old, new) }
        fire(.appLaunched)
    }

    private func busyChanged(_ old: BusyState, _ new: BusyState) {
        if !new.isRunning, old.isRunning { fire(.busyEnded); return }
        if new.paused, !old.paused { fire(.paused); return }
        if new.isRest, !old.isRest { fire(.restStarted); return }
        if new.isBusy, !old.isBusy { fire(.busyStarted) }
    }

    func fire(_ trigger: RuleTrigger) {
        for rule in rules where rule.enabled && rule.trigger == trigger { run(rule) }
    }

    func run(_ rule: Rule) {
        note("«\(rule.name)»: \(rule.trigger.title.lowercased())")
        for action in rule.actions { perform(action) }
    }

    func perform(_ action: RuleAction) {
        let lights = LightsModel.shared
        switch action.kind {
        case .lightScene:
            if !lights.hasRemembered { lights.remember() }
            lights.apply(scene: action.value)
        case .lightsOff:
            if !lights.hasRemembered { lights.remember() }
            if let id = action.group, lights.group(id) != nil { lights.set(.power(false), group: id) } else { lights.setAll(.power(false)) }
        case .lightsRestore:
            lights.restore()
        case .lightsColor:
            if !lights.hasRemembered { lights.remember() }
            let color = RGBA(hex: action.value) ?? .white
            Task {
                let targets = action.group.flatMap { lights.group($0) }.map { lights.lights(in: $0) } ?? lights.activeLights
                for light in targets {
                    await lights.apply(LightState(on: true, brightness: max(1, min(100, action.level)), color: color, kelvin: 0), to: light.id)
                }
            }
        case .sound:
            SoundLibrary.shared.play(action.value)
        case .led:
            ScreenEngine.shared.blinkLED(RGBA(hex: action.value) ?? .white)
        case .message:
            ScreenEngine.shared.notify(action.value, seconds: 6)
        case .page:
            ScreenEngine.shared.show(pageID: action.value)
        }
    }

    private func note(_ text: String) {
        let stamp = Date().formatted(date: .omitted, time: .standard)
        log.insert("\(stamp)  \(text)", at: 0)
        if log.count > 50 { log.removeLast(log.count - 50) }
    }
}
