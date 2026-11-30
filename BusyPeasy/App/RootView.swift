import SwiftUI

struct RootView: View {
    var body: some View {
        Text("BusyPeasy")
    }
}

struct MenuBarPanel: View {
    var body: some View { Text("BusyPeasy").padding() }
}

struct MenuBarLabel: View {
    var body: some View { Image(systemName: "rectangle.inset.filled") }
}

struct SettingsView: View {
    var body: some View { Text("Настройки").padding() }
}

struct AppCommands: Commands {
    var body: some Commands { EmptyCommands() }
}
