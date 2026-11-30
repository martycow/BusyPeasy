import SwiftUI

/// Pictures and widgets made by language models. See docs/ARCHITECTURE.md, "AI".
enum AIModule {
    static func register(_ hub: DataHub) {
    }

    static func start() {
    }
}

/// The "ИИ-студия" screen.
struct AIStudioView: View {
    var body: some View {
        Screen("ИИ-студия", subtitle: "Картинки и виджеты по описанию") {
            EmptyHint(symbol: "sparkles", title: "Раздел в работе")
        }
    }
}

/// The AI part of the Settings window (keys, addresses, models).
struct AISettingsView: View {
    var body: some View {
        Form { Text("Раздел в работе") }
    }
}
