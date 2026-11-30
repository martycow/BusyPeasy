import AppIntents
import Foundation

/// Appears in System Settings → Focus → (a Focus) → Focus Filters. macOS runs it when that Focus turns on,
/// and again with every switch off when the Focus ends.
struct BarFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "BUSY Bar и свет"
    static let description = IntentDescription("Когда включается этот режим фокусирования: запустить сессию BUSY, включить сцену света, открыть страницу на баре.")

    @Parameter(title: "Запускать сессию BUSY", default: false) var startBusy: Bool
    @Parameter(title: "Сцена света") var scene: SceneEntity?
    @Parameter(title: "Страница на баре") var page: PageEntity?

    var displayRepresentation: DisplayRepresentation {
        var parts: [String] = []
        if startBusy { parts.append(L("сессия BUSY")) }
        if let scene { parts.append(String(localized: "свет «\(scene.name)»")) }
        if let page { parts.append(String(localized: "страница «\(page.name)»")) }
        return DisplayRepresentation(title: "BUSY Bar и свет", subtitle: "\(parts.isEmpty ? L("Ничего не делать") : parts.joined(separator: ", "))")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppBootstrap.start()
        let device = DeviceModel.shared
        let lights = LightsModel.shared
        let defaults = UserDefaults.standard
        let active = startBusy || scene != nil || page != nil
        if active {
            if device.host.isEmpty { await device.discover() }
            if startBusy {
                device.startBusy()
                defaults.set(true, forKey: "focus.startedBusy")
            }
            if let scene, let saved = lights.scenes.first(where: { $0.id == scene.id }) {
                if lights.lights.isEmpty { await lights.scan() }
                if !lights.hasRemembered { lights.remember() }
                for (id, state) in saved.states { await lights.apply(state, to: id) }
                defaults.set(true, forKey: "focus.changedLights")
            }
            if let page { ScreenEngine.shared.show(pageID: page.id) }
        } else {
            // The Focus ended: undo only what this filter did.
            if defaults.bool(forKey: "focus.startedBusy") {
                if device.host.isEmpty { await device.discover() }
                device.stopBusy()
                defaults.set(false, forKey: "focus.startedBusy")
            }
            if defaults.bool(forKey: "focus.changedLights") {
                lights.restore()
                defaults.set(false, forKey: "focus.changedLights")
            }
        }
        return .result()
    }
}
