import SwiftUI

/// The sections of the main window.
enum AppSection: String, CaseIterable, Identifiable {
    case screen, widgets, lights, music, automation, sound, ai, device

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screen: L("Экран")
        case .widgets: L("Виджеты")
        case .lights: L("Свет")
        case .music: L("Музыка")
        case .automation: L("Автоматизация")
        case .sound: L("Звук и индикатор")
        case .ai: L("ИИ-студия")
        case .device: L("Устройство")
        }
    }

    var symbol: String {
        switch self {
        case .screen: "rectangle.inset.filled"
        case .widgets: "square.grid.2x2"
        case .lights: "lightbulb.2"
        case .music: "waveform"
        case .automation: "bolt.horizontal"
        case .sound: "speaker.wave.2"
        case .ai: "sparkles"
        case .device: "cable.connector"
        }
    }
}

/// What the window shows: the chosen section and the widget being edited.
@Observable
final class AppState {
    static let shared = AppState()

    var section: AppSection = .screen
    /// A widget open in the editor (a copy; saved on "Сохранить").
    var editing: WidgetDefinition?
    /// Where to put a widget the user is choosing in the library: page id and slot number.
    var picking: (pageID: String, slot: Int)?
    /// Layer to select when the editor opens (used once).
    var selectLayer: String?

    func edit(_ widget: WidgetDefinition) {
        editing = widget
        section = .widgets
    }
}

struct RootView: View {
    @State private var app = AppState.shared
    private let device = DeviceModel.shared
    private let engine = ScreenEngine.shared

    var body: some View {
        @Bindable var app = app
        NavigationSplitView {
            List(AppSection.allCases, selection: Binding(get: { app.section }, set: { if let s = $0 { app.section = s } })) { section in
                Label(section.title, systemImage: section.symbol).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
            .safeAreaInset(edge: .bottom) { sidebarFooter }
        } detail: {
            Group {
                switch app.section {
                case .screen: ScreenView()
                case .widgets:
                    if app.editing != nil {
                        EditorView(widget: Binding(get: { app.editing ?? WidgetDefinition(id: "", name: "") }, set: { app.editing = $0 }))
                    } else {
                        LibraryView()
                    }
                case .lights: LightsView()
                case .music: MusicView()
                case .automation: AutomationView()
                case .sound: SoundView()
                case .ai: AIStudioView()
                case .device: DeviceView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            AIModule.openInEditor = { widget in AppState.shared.edit(widget) }
        }
    }

    /// The live picture of the bar and its connection state, always in view.
    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            PixelPreview(buffer: engine.frame, scale: 2.5)
                .frame(maxWidth: .infinity)
            HStack(spacing: 6) {
                Circle().fill(device.reachable == true ? .green : (device.reachable == nil ? .gray : .red)).frame(width: 7, height: 7)
                Text(device.reachable == true ? device.name : (device.reachable == nil ? L("Ищу BUSY Bar…") : L("BUSY Bar не отвечает")))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if device.reachable == true {
                    Text("\(device.status.battery)%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
    }
}

struct AppCommands: Commands {
    var body: some Commands {
        CommandMenu("Бар") {
            Button("Следующая страница") { ScreenEngine.shared.next() }.keyboardShortcut("]", modifiers: .command)
            Button("Предыдущая страница") { ScreenEngine.shared.previous() }.keyboardShortcut("[", modifiers: .command)
            Divider()
            Button(ScreenEngine.shared.enabled ? "Вернуть экран бару" : L("Показывать на баре")) {
                ScreenEngine.shared.enabled.toggle()
            }.keyboardShortcut("b", modifiers: [.command, .shift])
            Divider()
            Button("Включить весь свет") { LightsModel.shared.setAll(.power(true)) }
            Button("Выключить весь свет") { LightsModel.shared.setAll(.power(false)) }
        }
        CommandGroup(after: .sidebar) {
            ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
                Button(section.title) { AppState.shared.section = section }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
        }
    }
}
