import Foundation

/// A lamp as the effects see it: who it is and how it should react. Order in the array is the order in the room.
nonisolated struct EffectLamp: Sendable, Hashable {
    var id: String
    var band: LampBand = .auto
    /// Brightness in quiet moments, 0…1.
    var floor = 0.04
    /// Brightness in the loudest moments, 0…1.
    var ceiling = 1.0
}

/// What a lamp should show: a color at full strength and how much to dim it.
nonisolated struct LampColor: Sendable, Hashable {
    var id: String
    var color: RGBA
    /// 0…1.
    var level: Double

    /// The color the lamp really gets.
    var shown: RGBA { color.scaled(level) }
}

nonisolated enum PaletteMath {
    /// A point on the line from the first color to the last, `t` 0…1.
    static func gradient(_ colors: [RGBA], _ t: Double) -> RGBA {
        guard colors.count > 1 else { return colors.first ?? .white }
        let x = max(0, min(1, t)) * Double(colors.count - 1)
        let i = min(colors.count - 2, Int(x))
        return colors[i].mixed(with: colors[i + 1], x - Double(i))
    }

    /// A point on the closed loop through all colors; `t` wraps at 1.
    static func loop(_ colors: [RGBA], _ t: Double) -> RGBA {
        guard colors.count > 1 else { return colors.first ?? .white }
        let x = (t - floor(t)) * Double(colors.count)
        let i = Int(x) % colors.count
        return colors[i].mixed(with: colors[(i + 1) % colors.count], x - floor(x))
    }

    static func pick(_ colors: [RGBA], _ index: Int) -> RGBA {
        guard !colors.isEmpty else { return .white }
        return colors[((index % colors.count) + colors.count) % colors.count]
    }
}

/// Turns the analysis into a color for every lamp. Pure and deterministic: the same input gives the same lights,
/// so it can be tested without lamps. Knows nothing about drivers.
nonisolated struct EffectEngine: Sendable {
    var effect: LightEffect = .pulse
    var palette: [RGBA] = Palette.builtin[0].rgba
    /// Multiplies the sound levels before they become brightness; 1 is normal.
    var sensitivity = 1.0
    /// 0 = sharp, 1 = soft.
    var smoothness = 0.3
    /// Overall brightness limit, 0…1.
    var maxBrightness = 1.0

    private var lastBeatCount: Int?
    /// Palette position; grows by one on each beat.
    private var paletteStep = 0
    private var sinceBeat = 10.0
    private var sinceSwitch = 10.0
    /// 0…1: how far the pulse color has moved from the previous palette color to the current one.
    private var fade = 1.0
    /// Where the running light is, in lamps; keeps growing.
    private var head = 0.0
    /// Position of the ambient drift on the palette loop.
    private var drift = 0.0
    /// 1 while there is sound, sliding to 0 in silence.
    private var activity = 0.0
    private var levels: [String: Double] = [:]
    private var slow: [String: Double] = [:]
    private var positions: [String: Double] = [:]

    init() {}

    mutating func reset() {
        let (e, p, s, m, b) = (effect, palette, sensitivity, smoothness, maxBrightness)
        self = EffectEngine()
        (effect, palette, sensitivity, smoothness, maxBrightness) = (e, p, s, m, b)
    }

    /// One step of the show. `dt` is the time since the previous call, in seconds.
    mutating func frame(_ f: AudioFeatures, dt: Double, lamps: [EffectLamp]) -> [LampColor] {
        let dt = max(0, min(0.5, dt))
        let colors = palette.isEmpty ? [RGBA.white] : palette
        let count = lamps.count

        // beats
        var beat = false
        if let last = lastBeatCount, f.beatCount != last { beat = true }
        lastBeatCount = f.beatCount
        sinceBeat += dt
        sinceSwitch += dt
        if beat {
            sinceBeat = 0
            sinceSwitch = 0
            paletteStep += 1
            fade = 0
            // land the running light exactly on a lamp when the beat hits
            head = head.rounded()
        }
        let silent = f.isSilent
        activity += ((silent ? 0 : 1) - activity) * (1 - exp(-dt / 0.35))
        fade = min(1, fade + dt / 0.15)

        // Music without a clear beat must not freeze the beat-driven effects.
        if effect == .beatSwitch, !silent, sinceSwitch > 2.5 {
            sinceSwitch = 0
            paletteStep += 1
        }
        if effect == .chase {
            let tempo = f.bpm > 0 ? f.bpm : 120
            head += max(1, min(4, tempo / 60)) * dt * activity
        }
        drift += dt / 45 * (1 + 0.6 * Double(f.level))

        var out: [LampColor] = []
        out.reserveCapacity(count)
        for (index, lamp) in lamps.enumerated() {
            let low = max(0, min(1, lamp.floor))
            let high = max(low, min(1, lamp.ceiling))
            var color = RGBA.white
            /// 0…1 inside the lamp's own floor…ceiling range.
            var drive = 0.0
            var attack = 0.01 + 0.12 * smoothness
            var decay = 0.05 + 0.9 * smoothness

            switch effect {
            case .pulse:
                color = PaletteMath.pick(colors, paletteStep - 1).mixed(with: PaletteMath.pick(colors, paletteStep), fade)
                drive = pow(energy(lamp.band, f, auto: f.bass), 1.4) * activity
                // a kick lasts a few hundredths of a second: the lamp must get to full brightness within it
                attack *= 0.25

            case .spectrum:
                var place = (Double(index) + 0.5) / Double(max(1, count))
                var loudness = 0.0
                switch lamp.band {
                case .auto:
                    let part = slice(index, of: count, f.bands)
                    loudness = min(1, part.energy * sensitivity)
                    // the color leans to where the sound sits inside the lamp's part of the spectrum
                    let target = (Double(index) + part.center) / Double(max(1, count))
                    let previous = positions[lamp.id] ?? target
                    place = previous + (target - previous) * (1 - exp(-dt / 0.5))
                    positions[lamp.id] = place
                case .bass: place = 0.06; loudness = energy(.bass, f, auto: 0)
                case .mid: place = 0.5; loudness = energy(.mid, f, auto: 0)
                case .treble: place = 0.94; loudness = energy(.treble, f, auto: 0)
                case .all: loudness = energy(.all, f, auto: 0)
                }
                color = PaletteMath.gradient(colors, place)
                drive = pow(loudness, 1.2) * activity

            case .beatSwitch:
                color = PaletteMath.pick(colors, paletteStep + index)
                var flash = 0.5 + 0.5 * exp(-sinceSwitch / 0.22)
                if lamp.band != .auto { flash *= 0.55 + 0.45 * energy(lamp.band, f, auto: 0) }
                drive = flash * activity
                attack *= 0.2
                decay *= 0.3

            case .chase:
                let n = Double(max(1, count))
                let lap = Int((head / n).rounded(.down))
                color = PaletteMath.pick(colors, lap)
                // how long ago the light passed this lamp, in lamps
                var behind = (head - Double(index)).truncatingRemainder(dividingBy: n)
                if behind < 0 { behind += n }
                let tail = max(1.5, n * 0.5)
                var glow = behind <= tail ? pow(1 - behind / tail, 2) : 0
                let ahead = n - behind
                if ahead < 1 { glow = max(glow, pow(1 - ahead, 2)) }
                let loudness = energy(lamp.band, f, auto: f.level)
                drive = glow * (0.7 + 0.3 * loudness) * activity
                attack *= 0.2
                decay *= 0.3

            case .ambient:
                color = PaletteMath.loop(colors, drift + Double(index) / Double(max(1, count)) * 0.6)
                let loudness = energy(lamp.band, f, auto: f.level)
                let previous = slow[lamp.id] ?? loudness
                let calm = previous + (loudness - previous) * (1 - exp(-dt / 2))
                slow[lamp.id] = calm
                // background light stays on in pauses
                drive = 0.45 + 0.45 * calm
                attack = 0.6
                decay = 1.2
            }

            let target = low + (high - low) * max(0, min(1, drive))
            let previous = levels[lamp.id] ?? target
            let tau = target > previous ? attack : decay
            let level = previous + (target - previous) * (1 - exp(-dt / max(0.001, tau)))
            levels[lamp.id] = level
            out.append(LampColor(id: lamp.id, color: color, level: max(0, min(1, level * maxBrightness))))
        }
        return out
    }

    /// The loudness a lamp follows, with sensitivity applied, 0…1. `auto` is the measure the effect itself prefers.
    private func energy(_ band: LampBand, _ f: AudioFeatures, auto: Float) -> Double {
        let value: Float = switch band {
        case .auto: auto
        case .bass: f.bass
        case .mid: f.mid
        case .treble: f.treble
        case .all: f.level
        }
        return max(0, min(1, Double(value) * sensitivity))
    }

    /// Loudness of lamp `index`'s share of the spectrum and where inside that share the sound sits (0…1).
    private func slice(_ index: Int, of count: Int, _ bands: [Float]) -> (energy: Double, center: Double) {
        guard !bands.isEmpty, count > 0 else { return (0, 0.5) }
        let width = Double(bands.count) / Double(count)
        let start = min(bands.count - 1, Int(Double(index) * width))
        let end = max(start + 1, min(bands.count, Int((Double(index + 1) * width).rounded())))
        var top = 0.0, sum = 0.0, moment = 0.0
        for i in start..<end {
            let v = Double(bands[i])
            top = max(top, v)
            sum += v
            moment += v * (Double(i - start) + 0.5)
        }
        let n = Double(end - start)
        let center = sum > 0.01 ? moment / sum / n : 0.5
        return (0.6 * top + 0.4 * sum / n, center)
    }
}

/// Holds back updates a lamp cannot take or nobody would see.
nonisolated struct StreamLimiter: Sendable {
    /// Govee lamps take about ten color updates a second; more are dropped by the lamp.
    static let maxPerSecond = 10.0

    var minInterval = 1 / StreamLimiter.maxPerSecond
    /// An unchanged color is sent again this often, in case the last packet was lost.
    var refresh = 2.0
    /// The smallest change of a color channel (0…255) worth sending.
    var threshold = 4

    private var last: [String: Sent] = [:]

    private struct Sent: Sendable {
        var time: Double
        var color: RGBA
    }

    init() {}

    /// True when `color` should go to the lamp now; the limiter then counts it as sent.
    mutating func allow(_ id: String, _ color: RGBA, at now: Double) -> Bool {
        if let sent = last[id] {
            let elapsed = now - sent.time
            if elapsed < minInterval { return false }
            if elapsed < refresh, !visiblyDifferent(sent.color, color) { return false }
        }
        last[id] = Sent(time: now, color: color)
        return true
    }

    mutating func reset() { last.removeAll() }

    mutating func forget(_ id: String) { last[id] = nil }

    func visiblyDifferent(_ a: RGBA, _ b: RGBA) -> Bool {
        let change = max(abs(Int(a.r) - Int(b.r)), abs(Int(a.g) - Int(b.g)), abs(Int(a.b) - Int(b.b)))
        if change >= threshold { return true }
        // going fully dark, or coming out of the dark, always counts
        let darkA = a.r == 0 && a.g == 0 && a.b == 0
        let darkB = b.r == 0 && b.g == 0 && b.b == 0
        return darkA != darkB
    }
}

/// The effect engine plus the rate limit: give it the analysis, get the updates that should go out right now.
nonisolated struct LightShow: Sendable {
    var engine = EffectEngine()
    var limiter = StreamLimiter()
    /// What every lamp shows after the last step, sent or not.
    private(set) var current: [LampColor] = []
    private var lastTime: Double?

    init() {}

    mutating func reset() {
        engine.reset()
        limiter.reset()
        current = []
        lastTime = nil
    }

    /// `now` is any steadily growing clock in seconds.
    mutating func tick(_ f: AudioFeatures, now: Double, lamps: [EffectLamp]) -> [LampColor] {
        let dt = lastTime.map { now - $0 } ?? 0
        lastTime = now
        current = engine.frame(f, dt: dt, lamps: lamps)
        return current.filter { limiter.allow($0.id, $0.shown, at: now) }
    }

    /// Sends the updates through whatever driver each lamp has. Only the `LightDriver` protocol is used.
    static func deliver(_ updates: [LampColor], to lights: [String: Light], driver: (Light) -> (any LightDriver)?) {
        for update in updates {
            guard let light = lights[update.id], let driver = driver(light) else { continue }
            driver.stream(color: update.color, level: update.level, to: light)
        }
    }
}
