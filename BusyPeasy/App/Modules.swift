import Foundation

/// The one place where feature modules plug into the app start-up.
/// Each module lives in its own folder and exposes an enum with these hooks.
enum Modules {
    static func registerSources(_ hub: DataHub) {
        hub.register(LightsSource())
        DataModule.register(hub)
        MusicModule.register(hub)
        AIModule.register(hub)
    }

    static func start() {
        LightsModel.shared.start()
        Automation.shared.start()
        MusicModule.start()
        AIModule.start()
        MCPModule.start()
    }

    static func stop() {
        MusicModule.stop()
        MCPModule.stop()
    }
}
