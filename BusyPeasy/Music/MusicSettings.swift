import Foundation

/// How the lamps react to the sound.
nonisolated enum LightEffect: String, Codable, CaseIterable, Sendable, Identifiable {
    case pulse, spectrum, beatSwitch, chase, ambient

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pulse: L("Пульс")
        case .spectrum: L("Спектр")
        case .beatSwitch: L("Смена на бит")
        case .chase: L("Бегущий огонь")
        case .ambient: L("Фон")
        }
    }

    /// One line for the effect picker.
    var summary: String {
        switch self {
        case .pulse: L("Все лампы одного цвета: яркость качается вместе с басом, цвет меняется на бит.")
        case .spectrum: L("У каждой лампы своя часть спектра: от баса к верхам, со своим цветом и яркостью.")
        case .beatSwitch: L("На каждый бит все лампы резко переключаются на следующий цвет палитры, каждая со сдвигом.")
        case .chase: L("Яркое пятно бежит по лампам по порядку, скорость — по темпу музыки.")
        case .ambient: L("Цвета медленно плывут по палитре, громкость лишь слегка меняет яркость. Для фоновой музыки.")
        }
    }

    var symbol: String {
        switch self {
        case .pulse: "waveform.path.ecg"
        case .spectrum: "chart.bar.fill"
        case .beatSwitch: "metronome.fill"
        case .chase: "arrow.right.circle.fill"
        case .ambient: "sparkles"
        }
    }
}

/// Which part of the sound a lamp follows.
nonisolated enum LampBand: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Whatever the effect uses by default (bass for the pulse, the lamp's own part of the spectrum, and so on).
    case auto
    case bass, mid, treble
    /// Overall loudness.
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: L("Как в эффекте")
        case .bass: L("Бас")
        case .mid: L("Середина")
        case .treble: L("Верх")
        case .all: L("Весь звук")
        }
    }
}

/// Music settings of one lamp.
nonisolated struct LampSettings: Codable, Hashable, Sendable {
    /// Takes part in the effects.
    var on = true
    var band: LampBand = .auto
    /// Brightness when the sound is quiet, 0…100.
    var floor = 4.0
    /// Brightness at the loudest moments, 1…100.
    var ceiling = 100.0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        on = try c.decodeIfPresent(Bool.self, forKey: .on) ?? true
        band = try c.decodeIfPresent(LampBand.self, forKey: .band) ?? .auto
        floor = try c.decodeIfPresent(Double.self, forKey: .floor) ?? 4
        ceiling = try c.decodeIfPresent(Double.self, forKey: .ceiling) ?? 100
    }
}

/// A list of colors the effects walk through.
nonisolated struct Palette: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    /// "#RRGGBB", at least one.
    var colors: [String]

    var rgba: [RGBA] {
        let parsed = colors.compactMap { RGBA(hex: $0) }
        return parsed.isEmpty ? [.white] : parsed
    }

    static let builtin: [Palette] = [
        Palette(id: "neon", name: L("Неон"), colors: ["#FF2D95", "#7A5CFF", "#00D5FF", "#00FFA3"]),
        Palette(id: "sunset", name: L("Закат"), colors: ["#FF3B30", "#FF7A00", "#FFC400", "#FF2D6F", "#8E2DE2"]),
        Palette(id: "ocean", name: L("Океан"), colors: ["#0047FF", "#00A3FF", "#00E5D0", "#3D5AFE"]),
        Palette(id: "forest", name: L("Лес"), colors: ["#00C853", "#A4E400", "#00BFA5", "#FFD600"]),
        Palette(id: "fire", name: L("Огонь"), colors: ["#FF1E00", "#FF6A00", "#FFB300", "#FF3D00"]),
        Palette(id: "rainbow", name: L("Радуга"), colors: ["#FF0000", "#FF8A00", "#FFE600", "#00D639", "#00B2FF", "#3D3DFF", "#B400FF"]),
        Palette(id: "ice", name: L("Лёд"), colors: ["#FFFFFF", "#9FE8FF", "#3FA9FF", "#B49CFF"]),
        Palette(id: "candle", name: L("Тёплый свет"), colors: ["#FFB060", "#FF8A3C", "#FFD9A0", "#FF6A2A"]),
    ]
}

/// What the bar's screen shows while music plays.
nonisolated enum VisualizerStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case bars, mirror, history, wave, pulse

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bars: L("Столбики")
        case .mirror: L("Зеркало")
        case .history: L("Громкость")
        case .wave: L("Волна")
        case .pulse: L("Пульс")
        }
    }

    var summary: String {
        switch self {
        case .bars: L("Спектр: 24 столбика от баса к верхам.")
        case .mirror: L("Спектр от середины экрана в обе стороны.")
        case .history: L("Бегущий график громкости за последние секунды.")
        case .wave: L("Форма звуковой волны.")
        case .pulse: L("Вспышка на весь экран на каждый бит.")
        }
    }
}

/// Everything the user sets up on the "Музыка" screen. Saved to `music.json`.
nonisolated struct MusicSettings: Codable, Equatable, Sendable {
    static let fileName = "music.json"
    static let systemSource = "system"
    static let defaultInputSource = "input"
    static let inputPrefix = "input:"

    /// Where the sound comes from: `system` (what the Mac plays), `input` (the default input) or `input:<device UID>`.
    var source = MusicSettings.systemSource
    /// The saved "listening" switch: on from the moment the user presses start until they press stop.
    var listening = false
    /// The user has pressed start at least once. Without it nothing ever starts by itself.
    var startedOnce = false
    /// Start listening again when the app launches, if it was listening when it quit.
    var resumeOnLaunch = true
    /// The Mac's sound has reached the app at least once, so the system permission is in place.
    var tapHeardSound = false

    /// Drive the lamps.
    var lightsOn = true
    var effect: LightEffect = .pulse
    var paletteID = "neon"
    var userPalettes: [Palette] = []
    /// 0.4…2.5; 1 is normal.
    var sensitivity = 1.0
    /// 0 (sharp) … 1 (soft).
    var smoothness = 0.3
    /// Overall brightness limit, 5…100.
    var maxBrightness = 100.0
    /// Lamp id → its music settings.
    var lamps: [String: LampSettings] = [:]
    /// Lamp ids in the order effects walk them. Lamps that are not listed go last.
    var lampOrder: [String] = []

    /// Draw on the bar's screen.
    var visualizer = false
    var visualizerStyle: VisualizerStyle = .bars
    /// True: the picture is one more page in the rotation. False: it covers the pages while music plays.
    var visualizerAsPage = false
    /// Seconds the picture stays on screen when it is a page.
    var visualizerPageSeconds = 20.0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = MusicSettings()
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? d.source
        listening = try c.decodeIfPresent(Bool.self, forKey: .listening) ?? d.listening
        startedOnce = try c.decodeIfPresent(Bool.self, forKey: .startedOnce) ?? d.startedOnce
        resumeOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .resumeOnLaunch) ?? d.resumeOnLaunch
        tapHeardSound = try c.decodeIfPresent(Bool.self, forKey: .tapHeardSound) ?? d.tapHeardSound
        lightsOn = try c.decodeIfPresent(Bool.self, forKey: .lightsOn) ?? d.lightsOn
        effect = (try? c.decodeIfPresent(LightEffect.self, forKey: .effect)) ?? d.effect
        paletteID = try c.decodeIfPresent(String.self, forKey: .paletteID) ?? d.paletteID
        userPalettes = try c.decodeIfPresent([Palette].self, forKey: .userPalettes) ?? d.userPalettes
        sensitivity = try c.decodeIfPresent(Double.self, forKey: .sensitivity) ?? d.sensitivity
        smoothness = try c.decodeIfPresent(Double.self, forKey: .smoothness) ?? d.smoothness
        maxBrightness = try c.decodeIfPresent(Double.self, forKey: .maxBrightness) ?? d.maxBrightness
        lamps = try c.decodeIfPresent([String: LampSettings].self, forKey: .lamps) ?? d.lamps
        lampOrder = try c.decodeIfPresent([String].self, forKey: .lampOrder) ?? d.lampOrder
        visualizer = try c.decodeIfPresent(Bool.self, forKey: .visualizer) ?? d.visualizer
        visualizerStyle = (try? c.decodeIfPresent(VisualizerStyle.self, forKey: .visualizerStyle)) ?? d.visualizerStyle
        visualizerAsPage = (try? c.decodeIfPresent(Bool.self, forKey: .visualizerAsPage)) ?? d.visualizerAsPage
        visualizerPageSeconds = (try? c.decodeIfPresent(Double.self, forKey: .visualizerPageSeconds)) ?? d.visualizerPageSeconds
    }

    // MARK: Palettes

    var palettes: [Palette] { Palette.builtin + userPalettes }

    var palette: Palette {
        palettes.first { $0.id == paletteID } ?? Palette.builtin[0]
    }

    var paletteIsUserMade: Bool { userPalettes.contains { $0.id == paletteID } }

    // MARK: Source

    var usesSystemSound: Bool { source == MusicSettings.systemSource }

    /// The chosen input device, nil for the default input or for system sound.
    var inputUID: String? {
        source.hasPrefix(MusicSettings.inputPrefix) ? String(source.dropFirst(MusicSettings.inputPrefix.count)) : nil
    }

    // MARK: Lamps

    func lamp(_ id: String) -> LampSettings { lamps[id] ?? LampSettings() }

    /// The given lamp ids sorted by the user's order.
    func ordered(_ ids: [String]) -> [String] {
        var position: [String: Int] = [:]
        for (i, id) in lampOrder.enumerated() where position[id] == nil { position[id] = i }
        return ids.enumerated().sorted { a, b in
            let pa = position[a.element] ?? (lampOrder.count + a.offset)
            let pb = position[b.element] ?? (lampOrder.count + b.offset)
            return pa < pb
        }.map(\.element)
    }
}
