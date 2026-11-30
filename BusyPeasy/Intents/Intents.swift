import AppIntents
import Foundation

// Actions for Shortcuts, Spotlight and Siri. They run inside the app, so the app is started in the background when needed.

struct ShowMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Показать сообщение на BUSY Bar"
    static let description = IntentDescription("Показывает текст на экране бара на несколько секунд.")
    static let openAppWhenRun = false

    @Parameter(title: "Текст") var text: String
    @Parameter(title: "Секунд", default: 8) var seconds: Int

    static var parameterSummary: some ParameterSummary { Summary("Показать \(\.$text) на баре на \(\.$seconds) с") }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppBootstrap.start()
        ScreenEngine.shared.notify(text, seconds: Double(max(2, seconds)))
        return .result()
    }
}

struct PageEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Страница бара"
    static let defaultQuery = PageQuery()

    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct PageQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [PageEntity] {
        ScreenEngine.shared.pages.filter { identifiers.contains($0.id) }.map { PageEntity(id: $0.id, name: $0.name) }
    }

    @MainActor
    func suggestedEntities() async throws -> [PageEntity] {
        ScreenEngine.shared.pages.map { PageEntity(id: $0.id, name: $0.name) }
    }
}

struct ShowPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Открыть страницу на BUSY Bar"
    static let description = IntentDescription("Переключает экран бара на выбранную страницу виджетов.")
    static let openAppWhenRun = false

    @Parameter(title: "Страница") var page: PageEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppBootstrap.start()
        ScreenEngine.shared.show(pageID: page.id)
        return .result()
    }
}

struct SetScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "Включить или выключить виджеты на BUSY Bar"
    static let openAppWhenRun = false

    @Parameter(title: "Показывать виджеты") var on: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        AppBootstrap.start()
        ScreenEngine.shared.enabled = on
        return .result()
    }
}

struct SetLightsIntent: AppIntent {
    static let title: LocalizedStringResource = "Включить или выключить весь свет"
    static let description = IntentDescription("Включает или выключает все лампы, которыми управляет BusyPeasy.")
    static let openAppWhenRun = false

    @Parameter(title: "Свет включён") var on: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        AppBootstrap.start()
        let lights = LightsModel.shared
        if lights.lights.isEmpty { await lights.scan() }
        for light in lights.activeLights {
            if let driver = lights.driver(for: light) { try? await driver.apply(.power(on), to: light) }
        }
        await lights.refreshStates()
        return .result()
    }
}

struct SceneEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Сцена света"
    static let defaultQuery = SceneQuery()

    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct SceneQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [SceneEntity] {
        LightsModel.shared.scenes.filter { identifiers.contains($0.id) }.map { SceneEntity(id: $0.id, name: $0.name) }
    }

    @MainActor
    func suggestedEntities() async throws -> [SceneEntity] {
        LightsModel.shared.scenes.map { SceneEntity(id: $0.id, name: $0.name) }
    }
}

struct ApplySceneIntent: AppIntent {
    static let title: LocalizedStringResource = "Включить сцену света"
    static let openAppWhenRun = false

    @Parameter(title: "Сцена") var scene: SceneEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppBootstrap.start()
        let lights = LightsModel.shared
        guard let saved = lights.scenes.first(where: { $0.id == scene.id }) else { return .result() }
        for (id, state) in saved.states { await lights.apply(state, to: id) }
        return .result()
    }
}

struct SoundEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Звук бара"
    static let defaultQuery = SoundQuery()

    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct SoundQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [SoundEntity] {
        SoundLibrary.shared.sounds.filter { identifiers.contains($0.id) }.map { SoundEntity(id: $0.id, name: $0.name) }
    }

    @MainActor
    func suggestedEntities() async throws -> [SoundEntity] {
        SoundLibrary.shared.sounds.map { SoundEntity(id: $0.id, name: $0.name) }
    }
}

struct PlaySoundIntent: AppIntent {
    static let title: LocalizedStringResource = "Проиграть звук на BUSY Bar"
    static let openAppWhenRun = false

    @Parameter(title: "Звук") var sound: SoundEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppBootstrap.start()
        if DeviceModel.shared.host.isEmpty { await DeviceModel.shared.discover() }
        SoundLibrary.shared.play(sound.id)
        return .result()
    }
}

struct StartBusyIntent: AppIntent {
    static let title: LocalizedStringResource = "Начать сессию BUSY"
    static let description = IntentDescription("Запускает на баре сессию, сохранённую для режима BUSY.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppBootstrap.start()
        if DeviceModel.shared.host.isEmpty { await DeviceModel.shared.discover() }
        DeviceModel.shared.startBusy()
        return .result()
    }
}

struct StopBusyIntent: AppIntent {
    static let title: LocalizedStringResource = "Закончить сессию BUSY"
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult {
        AppBootstrap.start()
        if DeviceModel.shared.host.isEmpty { await DeviceModel.shared.discover() }
        DeviceModel.shared.stopBusy()
        return .result()
    }
}

struct BusyPeasyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartBusyIntent(), phrases: ["Начать фокус в \(.applicationName)", "Start focus with \(.applicationName)"],
                    shortTitle: "Начать BUSY", systemImageName: "play.circle")
        AppShortcut(intent: StopBusyIntent(), phrases: ["Закончить фокус в \(.applicationName)", "Stop focus with \(.applicationName)"],
                    shortTitle: "Закончить BUSY", systemImageName: "stop.circle")
        AppShortcut(intent: SetLightsIntent(), phrases: ["Свет через \(.applicationName)", "Lights with \(.applicationName)"],
                    shortTitle: "Весь свет", systemImageName: "lightbulb.2")
        AppShortcut(intent: ShowMessageIntent(), phrases: ["Сообщение на бар через \(.applicationName)", "Message on the bar with \(.applicationName)"],
                    shortTitle: "Сообщение на бар", systemImageName: "text.bubble")
    }
}
