import Foundation

/// PLACEHOLDER — DELETE AT MERGE.
///
/// The real `audio.*` source belongs to the music module (another branch). This stand-in exists only so that the
/// built-in widgets that read `audio.*` have a known source and sample values in this checkout: the contact sheet and the
/// test `everyBuiltinWidgetDrawsAtEverySize` stay green. It never listens to anything and gives "silence" at run time.
/// It MUST be removed when the branches are merged, together with its line in `DataModule.register`:
/// `DataHub.register` keeps the first source of a prefix, and `DataModule` registers before `MusicModule`,
/// so a forgotten placeholder would win over the real source and the audio widgets would show silence.
final class AudioSource: DataSource {
    let prefix = "audio"
    let title = "Звук Mac (заглушка)"

    let tokens: [TokenInfo] = [
        TokenInfo("audio.on", "1, пока приложение слушает звук", "1"),
        TokenInfo("audio.level", "Громкость, 0…100", "64"),
        TokenInfo("audio.bass", "Низкие частоты, 0…100", "78"),
        TokenInfo("audio.mid", "Средние частоты, 0…100", "52"),
        TokenInfo("audio.treble", "Высокие частоты, 0…100", "35"),
        TokenInfo("audio.beat", "1 на мгновение в момент удара", "1"),
        TokenInfo("audio.bpm", "Темп, ударов в минуту", "124"),
        TokenInfo("audio.bands", "Спектр: 24 полосы 0…1 (для слоя «Спектр звука»)", ""),
        TokenInfo("audio.level.history", "История громкости (для графика)", ""),
    ]

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens where !t.sample.isEmpty { ctx.set(t.key, t.sample) }
        ctx.series["audio.bands"] = (0..<24).map { band -> Double in
            let x = Double(band)
            return max(0.08, min(1, 0.85 * exp(-x / 14) + 0.25 * sin(x * 1.7) * sin(x * 0.6) + 0.12))
        }
        ctx.series["audio.level.history"] = (0..<72).map { i -> Double in
            let swing = 30 * abs(sin(Double(i) / 3.2))
            return 45 + swing + Double((i * 29) % 13)
        }
        return ctx
    }

    func now(params: [String: String]) -> DataContext? {
        var ctx = DataContext()
        ctx.set("audio.on", "0")
        for key in ["audio.level", "audio.bass", "audio.mid", "audio.treble", "audio.bpm"] { ctx.set(key, 0) }
        ctx.set("audio.beat", "0")
        ctx.series["audio.bands"] = Array(repeating: 0, count: 24)
        ctx.series["audio.level.history"] = Array(repeating: 0, count: 72)
        return ctx
    }
}
