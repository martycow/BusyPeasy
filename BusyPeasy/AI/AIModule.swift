import SwiftUI

/// Pictures and widgets made by language models. See docs/ARCHITECTURE.md, "AI".
enum AIModule {
    /// Set by the app: opens a widget in the widget editor. While it is nil, "Открыть в редакторе" is hidden.
    static var openInEditor: ((WidgetDefinition) -> Void)?

    static func register(_ hub: DataHub) {
    }

    static func start() {
    }
}

/// The AI part of the Settings window (keys, addresses, models).
struct AISettingsView: View {
    var body: some View {
        Form { Text("Раздел в работе") }
    }
}
