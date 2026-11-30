import SwiftUI

/// Light and screen synchronisation with the Mac's sound. See docs/ARCHITECTURE.md, "Music".
enum MusicModule {
    static func register(_ hub: DataHub) {
    }

    static func start() {
    }

    static func stop() {
    }
}

/// The "Музыка" screen.
struct MusicView: View {
    var body: some View {
        Screen("Музыка", subtitle: "Свет и экран бара под звук Mac") {
            EmptyHint(symbol: "waveform", title: "Раздел в работе")
        }
    }
}
