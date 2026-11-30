import SwiftUI

/// Light and screen synchronisation with the Mac's sound.
///
/// The pieces, all in this folder:
/// - `AudioCapture` / `AudioRing` / `AudioPipeline` — listening (a Core Audio process tap or an input device);
/// - `AudioAnalyzer` — levels, spectrum, beats, tempo;
/// - `EffectEngine` / `LightShow` — lamp colors from the analysis, with the per-lamp rate limit;
/// - `Visualizer` — the 72×16 picture for the bar;
/// - `MusicEngine` — ties them together and keeps `MusicSettings`;
/// - `AudioSource` — `audio.*` values for widgets;
/// - `MusicView` — the screen.
enum MusicModule {
    static func register(_ hub: DataHub) {
        hub.register(AudioSource())
    }

    /// Runs at app start. Listening resumes only if the user left it on.
    static func start() {
        MusicEngine.shared.launch()
    }

    /// Runs when the app quits: restores the lamps and releases the audio tap.
    static func stop() {
        MusicEngine.shared.shutdown()
    }

    /// Waits until the lamps really got their old look back after `stop()`; the app must not exit before that.
    static func settle() async {
        await MusicEngine.shared.settle()
    }
}
