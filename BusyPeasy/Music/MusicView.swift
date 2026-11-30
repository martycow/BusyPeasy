import SwiftUI

/// The "Музыка" screen.
struct MusicView: View {
    var body: some View {
        Screen("Музыка", subtitle: "Свет и экран бара под звук Mac") {
            EmptyHint(symbol: "waveform", title: "Раздел в работе")
        }
    }
}
