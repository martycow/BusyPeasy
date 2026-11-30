import Foundation
import Testing
@testable import BusyPeasy

/// Synthetic sound for the analyser.
private enum Synth {
    static let rate = 48000.0

    static func sine(_ frequency: Double, seconds: Double, amplitude: Float = 0.5) -> [Float] {
        let count = Int(seconds * rate)
        return (0..<count).map { amplitude * Float(sin(2 * Double.pi * frequency * Double($0) / rate)) }
    }

    static func silence(seconds: Double) -> [Float] {
        [Float](repeating: 0, count: Int(seconds * rate))
    }

    /// Short clicks (one millisecond of full-scale sound) at a steady tempo.
    static func clicks(bpm: Double, seconds: Double, amplitude: Float = 0.9) -> [Float] {
        var out = silence(seconds: seconds)
        let period = 60 / bpm
        let width = Int(rate * 0.001)
        var t = 0.25
        while t < seconds - 0.01 {
            let start = Int(t * rate)
            for i in 0..<width where start + i < out.count { out[start + i] = amplitude }
            t += period
        }
        return out
    }

    /// A kick drum on every beat with a steady hi-hat between, like dance music.
    static func drums(bpm: Double, seconds: Double) -> [Float] {
        var out = silence(seconds: seconds)
        let period = 60 / bpm
        var t = 0.2
        while t < seconds - 0.3 {
            let start = Int(t * rate)
            for i in 0..<Int(rate * 0.18) where start + i < out.count {
                let x = Double(i) / rate
                out[start + i] += Float(0.8 * exp(-x / 0.05) * sin(2 * Double.pi * (55 + 60 * exp(-x / 0.02)) * x))
            }
            let hat = Int((t + period / 2) * rate)
            for i in 0..<Int(rate * 0.02) where hat + i < out.count {
                let x = Double(i) / rate
                out[hat + i] += Float(0.15 * exp(-x / 0.005) * sin(2 * Double.pi * 8000 * x))
            }
            t += period
        }
        return out
    }

    /// Feeds sound in blocks of 512 samples, like an audio device would.
    static func feed(_ analyzer: AudioAnalyzer, _ samples: [Float]) {
        var offset = 0
        while offset < samples.count {
            let end = min(samples.count, offset + 512)
            analyzer.process(Array(samples[offset..<end]))
            offset = end
        }
    }
}

/// Analysis snapshots that look like a song: a beat every half second, moving levels and spectrum.
private func songFeatures(at time: Double) -> AudioFeatures {
    var f = AudioFeatures()
    f.time = time
    f.stamp = time
    let beats = Int(time / 0.5)
    let sinceBeat = time - Double(beats) * 0.5
    f.beatCount = beats + 1
    f.lastBeatTime = Double(beats) * 0.5
    f.beatStrength = 0.9
    f.bpm = 120
    f.bass = Float(exp(-sinceBeat / 0.12))
    f.mid = Float(0.5 + 0.4 * sin(time * 2.3))
    f.treble = Float(0.4 + 0.3 * sin(time * 5.1))
    f.level = Float(0.55 + 0.35 * sin(time * 1.7))
    f.bands = (0..<AudioFeatures.bandCount).map { Float(0.5 + 0.45 * sin(time * 3 + Double($0) * 0.7)) }
    f.silentFor = 0
    f.heardSignal = true
    return f
}

private let sixLamps = (1...6).map { EffectLamp(id: "lamp\($0)") }

/// A lamp maker that is not Govee: only records what the show sends.
private final class FakeDriver: LightDriver, @unchecked Sendable {
    nonisolated let id = "fake"
    nonisolated let title = "Fake"
    nonisolated(unsafe) var streamed: [(id: String, color: RGBA, level: Double)] = []

    func discover() async throws -> [Light] { [] }
    func state(of light: Light) async -> LightState? { nil }
    func apply(_ change: LightChange, to light: Light) async throws {}
    nonisolated func stream(color: RGBA, level: Double, to light: Light) {
        streamed.append((light.id, color, level))
    }
}

@MainActor
struct MusicTests {
    // MARK: Analyser

    @Test func lowSineRaisesBassNotTreble() {
        let analyzer = AudioAnalyzer(sampleRate: Synth.rate)
        Synth.feed(analyzer, Synth.sine(60, seconds: 2))
        let f = analyzer.features()
        #expect(f.bass > 0.7, "bass \(f.bass)")
        #expect(f.treble < 0.1, "treble \(f.treble)")
        #expect(f.mid < 0.2, "mid \(f.mid)")
        #expect(f.level > 0.5, "level \(f.level)")
        // the picture: the left side of the spectrum is up, the right side is down
        #expect((f.bands[0...3].max() ?? 0) > 0.6, "low bands \(f.bands[0...3])")
        #expect((f.bands[12...].max() ?? 1) < 0.1, "high bands \(f.bands[12...])")
        #expect(!f.isSilent && f.heardSignal)
    }

    @Test func highSineRaisesTrebleNotBass() {
        let analyzer = AudioAnalyzer(sampleRate: Synth.rate)
        Synth.feed(analyzer, Synth.sine(5000, seconds: 2))
        let f = analyzer.features()
        #expect(f.treble > 0.7, "treble \(f.treble)")
        #expect(f.bass < 0.1, "bass \(f.bass)")
        #expect((f.bands[18...21].max() ?? 0) > 0.6, "bands near 5 kHz \(f.bands[18...21])")
        #expect((f.bands[0...8].max() ?? 1) < 0.1, "low bands \(f.bands[0...8])")
        #expect(f.beatCount <= 1, "a steady tone is not a rhythm, got \(f.beatCount) beats")
    }

    @Test func midSineLandsInTheMiddle() {
        let analyzer = AudioAnalyzer(sampleRate: Synth.rate)
        Synth.feed(analyzer, Synth.sine(1000, seconds: 2))
        let f = analyzer.features()
        #expect(f.mid > 0.7 && f.bass < 0.1 && f.treble < 0.1, "bass \(f.bass) mid \(f.mid) treble \(f.treble)")
    }

    @Test func automaticGainUsesFullRangeForQuietAndLoud() {
        for amplitude in [Float(0.01), 0.1, 0.9] {
            let analyzer = AudioAnalyzer(sampleRate: Synth.rate)
            Synth.feed(analyzer, Synth.sine(80, seconds: 2, amplitude: amplitude))
            let f = analyzer.features()
            #expect(f.bass > 0.7, "amplitude \(amplitude): bass \(f.bass)")
            #expect(f.level > 0.5, "amplitude \(amplitude): level \(f.level)")
            #expect(f.bands.max() ?? 0 > 0.6, "amplitude \(amplitude): bands \(f.bands)")
        }
    }

    @Test func clickTrainAt120IsBeatsWithTempoNear120() {
        let analyzer = AudioAnalyzer(sampleRate: Synth.rate)
        let seconds = 12.0
        Synth.feed(analyzer, Synth.clicks(bpm: 120, seconds: seconds))
        let f = analyzer.features()
        let expected = Int((seconds - 0.25) / 0.5)
        #expect(abs(f.beatCount - expected) <= 2, "beats \(f.beatCount), expected about \(expected)")
        #expect(abs(f.bpm - 120) < 4, "tempo \(f.bpm)")
    }

    @Test func drumsGiveBeatsAndTempo() {
        for bpm in [90.0, 120.0, 140.0] {
            let analyzer = AudioAnalyzer(sampleRate: 44100)
            let seconds = 12.0
            var samples = Synth.drums(bpm: bpm, seconds: seconds)
            // the same drums, as a 44.1 kHz device would give them: tempo scales with the rate
            let scale = 48000.0 / 44100.0
            samples = samples.map { $0 * 0.3 }
            Synth.feed(analyzer, samples)
            let f = analyzer.features()
            let real = bpm / scale
            let expected = Int(seconds * scale * real / 60)
            #expect(abs(f.beatCount - expected) <= 3, "\(bpm): beats \(f.beatCount), expected about \(expected)")
            #expect(abs(f.bpm - real) < 4, "\(bpm): tempo \(f.bpm), expected \(real)")
        }
    }

    @Test func silenceGivesZerosAndNoBeats() {
        let analyzer = AudioAnalyzer(sampleRate: Synth.rate)
        Synth.feed(analyzer, Synth.silence(seconds: 3))
        let f = analyzer.features()
        #expect(f.level == 0 && f.bass == 0 && f.mid == 0 && f.treble == 0)
        #expect(f.bands.allSatisfy { $0 == 0 })
        #expect(f.beatCount == 0)
        #expect(f.bpm == 0)
        #expect(f.isSilent)
        #expect(!f.heardSignal)
        #expect(f.levelHistory.allSatisfy { $0 == 0 })
    }

    @Test func levelsFallBackToZeroAfterTheSoundStops() {
        let analyzer = AudioAnalyzer(sampleRate: Synth.rate)
        Synth.feed(analyzer, Synth.sine(100, seconds: 1) + Synth.silence(seconds: 2))
        let f = analyzer.features()
        #expect(f.level == 0 && f.bass == 0, "level \(f.level) bass \(f.bass)")
        #expect(f.bands.allSatisfy { $0 < 0.01 })
        #expect(f.isSilent && f.heardSignal)
        // the loud second is still in the history
        #expect((f.levelHistory.max() ?? 0) > 0.5)
        #expect(f.levelHistory.count == 72 && f.bands.count == 24)
    }

    // MARK: Ring buffer

    @Test func ringKeepsOrderAndDropsWhenFull() {
        let ring = AudioRing(capacity: 1024)
        let out = UnsafeMutablePointer<Float>.allocate(capacity: 2048)
        defer { out.deallocate() }
        var next: Float = 0
        var read: Float = 0
        // many laps around the ring
        for _ in 0..<50 {
            let block = (0..<300).map { _ -> Float in next += 1; return next }
            block.withUnsafeBufferPointer { ring.append($0) }
            let count = ring.read(into: out, limit: 2048)
            #expect(count == 300)
            for i in 0..<count {
                read += 1
                #expect(out[i] == read)
            }
        }
        // a block that does not fit is dropped whole, never half-written
        let big = [Float](repeating: 1, count: 800)
        big.withUnsafeBufferPointer { ring.append($0) }
        big.withUnsafeBufferPointer { ring.append($0) }
        #expect(ring.droppedBlocks == 1)
        #expect(ring.read(into: out, limit: 2048) == 800)
        #expect(ring.read(into: out, limit: 2048) == 0)
    }

    // MARK: Effects

    @Test func effectsNeverBeatTheRateLimit() {
        for effect in LightEffect.allCases {
            var show = LightShow()
            show.engine.effect = effect
            var sent: [String: [Double]] = [:]
            // a 100 Hz loop for 20 seconds: ten times more often than a lamp can take
            for step in 0..<2000 {
                let now = Double(step) * 0.01
                for update in show.tick(songFeatures(at: now), now: now, lamps: sixLamps) {
                    sent[update.id, default: []].append(now)
                }
            }
            for lamp in sixLamps {
                let times = sent[lamp.id] ?? []
                #expect(times.count > 20, "\(effect.rawValue): \(lamp.id) got only \(times.count) updates")
                #expect(Double(times.count) <= 20 * StreamLimiter.maxPerSecond + 1, "\(effect.rawValue): \(times.count) updates in 20 s")
                for (a, b) in zip(times, times.dropFirst()) {
                    #expect(b - a >= 1 / StreamLimiter.maxPerSecond - 1e-9, "\(effect.rawValue): updates \(b - a) s apart")
                }
                // and in every single second
                for second in 0..<20 {
                    let inSecond = times.filter { $0 >= Double(second) && $0 < Double(second + 1) }.count
                    #expect(inSecond <= Int(StreamLimiter.maxPerSecond), "\(effect.rawValue): \(inSecond) updates in one second")
                }
            }
        }
    }

    @Test func showDrivesAnyLightDriverThroughTheProtocol() {
        let driver = FakeDriver()
        // three of the six lamps belong to the fake maker, one has a driver nobody registered, two are unknown
        var lights: [String: Light] = [:]
        for lamp in sixLamps.prefix(3) {
            lights[lamp.id] = Light(id: lamp.id, driver: "fake", model: "X1", address: "10.0.0.9", name: lamp.id)
        }
        lights["lamp4"] = Light(id: "lamp4", driver: "nobody", model: "X2", address: "10.0.0.10", name: "lamp4")
        var show = LightShow()
        show.engine.effect = .beatSwitch
        for step in 0..<300 {
            let now = Double(step) / 30
            let updates = show.tick(songFeatures(at: now), now: now, lamps: sixLamps)
            LightShow.deliver(updates, to: lights) { $0.driver == driver.id ? driver : nil }
        }
        #expect(Set(driver.streamed.map(\.id)) == ["lamp1", "lamp2", "lamp3"])
        for id in ["lamp1", "lamp2", "lamp3"] {
            let count = driver.streamed.filter { $0.id == id }.count
            #expect(count > 10 && count <= 101, "\(id) got \(count) updates in 10 s")
        }
        #expect(driver.streamed.allSatisfy { $0.level >= 0 && $0.level <= 1 })
        #expect(Set(driver.streamed.map(\.color)).count >= 3, "the palette moves on beats")
    }

    @Test func limiterSkipsChangesNobodySees() {
        var limiter = StreamLimiter()
        let first = limiter.allow("a", RGBA(200, 100, 50), at: 0)
        let tooSoon = limiter.allow("a", RGBA(255, 0, 0), at: 0.05)
        let sameToTheEye = limiter.allow("a", RGBA(201, 101, 51), at: 0.5)
        let changed = limiter.allow("a", RGBA(230, 100, 50), at: 0.6)
        let otherLamp = limiter.allow("b", RGBA(230, 100, 50), at: 0.6)
        let repeated = limiter.allow("a", RGBA(230, 100, 50), at: 3)
        let dark = limiter.allow("a", RGBA(0, 0, 0), at: 3.2)
        #expect(first)
        #expect(!tooSoon, "too soon")
        #expect(!sameToTheEye, "the same color to the eye")
        #expect(changed)
        #expect(otherLamp, "another lamp has its own clock")
        #expect(repeated, "an unchanged color is repeated now and then")
        #expect(dark, "going dark always counts")
    }

    @Test func effectsLookDifferentOnTheSameSound() {
        var looks: [LightEffect: [[LampColor]]] = [:]
        for effect in LightEffect.allCases {
            var engine = EffectEngine()
            engine.effect = effect
            var frames: [[LampColor]] = []
            for step in 0..<300 {
                let now = Double(step) / 30
                frames.append(engine.frame(songFeatures(at: now), dt: 1.0 / 30, lamps: sixLamps))
            }
            looks[effect] = frames
            #expect(frames.allSatisfy { $0.count == sixLamps.count && $0.map(\.id) == sixLamps.map(\.id) })
            #expect(frames.joined().allSatisfy { $0.level >= 0 && $0.level <= 1 })
        }
        let effects = LightEffect.allCases
        for i in effects.indices {
            for j in effects.indices where j > i {
                let a = looks[effects[i]]!, b = looks[effects[j]]!
                // count the moments when at least one lamp shows a clearly different color
                var different = 0
                for (fa, fb) in zip(a, b) {
                    let apart = zip(fa, fb).contains { x, y in
                        let (p, q) = (x.shown, y.shown)
                        return abs(Int(p.r) - Int(q.r)) + abs(Int(p.g) - Int(q.g)) + abs(Int(p.b) - Int(q.b)) > 60
                    }
                    if apart { different += 1 }
                }
                #expect(different > a.count / 2, "\(effects[i].rawValue) and \(effects[j].rawValue) differ in only \(different) of \(a.count) frames")
            }
        }
    }

    @Test func effectsHaveTheirOwnCharacter() {
        func run(_ effect: LightEffect, seconds: Double = 10) -> [[LampColor]] {
            var engine = EffectEngine()
            engine.effect = effect
            return (0..<Int(seconds * 30)).map { engine.frame(songFeatures(at: Double($0) / 30), dt: 1.0 / 30, lamps: sixLamps) }
        }
        // pulse: every lamp has the same color, and brightness swings with the bass
        let pulse = run(.pulse)
        #expect(pulse.allSatisfy { frame in Set(frame.map(\.color)).count == 1 })
        let pulseLevels = pulse.dropFirst(30).map { $0[0].level }
        #expect((pulseLevels.max() ?? 0) - (pulseLevels.min() ?? 0) > 0.5)

        // spectrum: lamps take different colors at the same moment
        let spectrum = run(.spectrum)
        #expect(Set(spectrum[100].map(\.color)).count >= 4)

        // beat switch: the color of a lamp jumps on beats and holds between them; neighbours are offset
        let beat = run(.beatSwitch)
        let colors = beat.map { $0[0].color }
        let changes = zip(colors, colors.dropFirst()).filter { $0 != $1 }.count
        #expect(changes >= 17 && changes <= 21, "color changed \(changes) times in 10 s at 120 BPM")
        #expect(beat[100][0].color != beat[100][1].color)

        // chase: at any moment one lamp is clearly the brightest, and the bright spot moves on
        let chase = run(.chase)
        var leaders = Set<String>()
        for frame in chase.dropFirst(30) {
            let sorted = frame.sorted { $0.level > $1.level }
            if sorted[0].level > 0.5 { leaders.insert(sorted[0].id) }
        }
        #expect(leaders.count == sixLamps.count, "the light visited \(leaders.count) of 6 lamps")

        // ambient: never dark, never jumps
        let ambient = run(.ambient)
        #expect(ambient.dropFirst(30).joined().allSatisfy { $0.level > 0.3 })
        for (a, b) in zip(ambient, ambient.dropFirst()) {
            #expect(abs(a[0].level - b[0].level) < 0.05)
        }
    }

    @Test func lampSettingsShapeTheLight() {
        var engine = EffectEngine()
        engine.effect = .pulse
        engine.maxBrightness = 0.5
        let lamps = [EffectLamp(id: "a", band: .auto, floor: 0.2, ceiling: 0.6), EffectLamp(id: "b", band: .treble, floor: 0, ceiling: 1)]
        var seen: [String: [Double]] = [:]
        for step in 0..<300 {
            for lamp in engine.frame(songFeatures(at: Double(step) / 30), dt: 1.0 / 30, lamps: lamps) {
                seen[lamp.id, default: []].append(lamp.level)
            }
        }
        // floor and ceiling of the lamp, then the overall limit
        #expect((seen["a"]?.min() ?? 0) >= 0.2 * 0.5 - 0.001)
        #expect((seen["a"]?.max() ?? 1) <= 0.6 * 0.5 + 0.001)
        #expect((seen["b"]?.max() ?? 1) <= 0.5 + 0.001)
        // a lamp that listens to another band moves differently
        #expect(seen["a"] != seen["b"])

        // in silence the beat effects go down to the floor instead of freezing bright
        var quiet = AudioFeatures()
        quiet.silentFor = 30
        var last: [LampColor] = []
        for _ in 0..<300 { last = engine.frame(quiet, dt: 1.0 / 30, lamps: lamps) }
        #expect(abs(last[0].level - 0.1) < 0.01, "level in silence \(last[0].level)")
        #expect(last[1].level < 0.01)
    }

    // MARK: Data source

    @Test func audioSourceGivesExactlyTheAgreedKeys() {
        let keys: Set<String> = ["audio.on", "audio.level", "audio.bass", "audio.mid", "audio.treble", "audio.beat", "audio.bpm"]
        let series: Set<String> = ["audio.bands", "audio.level.history"]
        let source = AudioSource()
        #expect(source.prefix == "audio")
        #expect(source.interval == 0)
        #expect(Set(source.tokens.map(\.key)) == keys.union(series))

        // samples: every value is there and looks real
        let sample = source.sample
        #expect(Set(sample.values.keys) == keys)
        #expect(Set(sample.series.keys) == series)
        #expect(sample.series["audio.bands"]?.count == 24)
        #expect(sample.series["audio.bands"]?.allSatisfy { $0 >= 0 && $0 <= 1 } == true)
        #expect((sample.series["audio.bands"]?.max() ?? 0) > 0.7)
        #expect(sample.series["audio.level.history"]?.count == 72)
        #expect(sample.series["audio.level.history"]?.allSatisfy { $0 >= 0 && $0 <= 100 } == true)
        #expect(sample.number("audio.on") == 1)
        for key in ["audio.level", "audio.bass", "audio.mid", "audio.treble"] {
            let value = sample.number(key) ?? -1
            #expect(value > 0 && value <= 100, "\(key) sample \(value)")
        }
        #expect((sample.number("audio.bpm") ?? 0) > 60)

        // live values
        var f = songFeatures(at: 10.03)
        f.levelHistory = (0..<72).map { Float($0) / 71 }
        let live = AudioSource.context(f, on: true, now: 10.03)
        #expect(Set(live.values.keys) == keys && Set(live.series.keys) == series)
        #expect(live.number("audio.on") == 1)
        #expect(live.number("audio.bpm") == 120)
        #expect(live.number("audio.beat") == 1, "30 ms after a beat")
        for key in ["audio.level", "audio.bass", "audio.mid", "audio.treble"] {
            let value = live.number(key) ?? -1
            #expect(value >= 0 && value <= 100, "\(key) = \(value)")
        }
        #expect(abs((live.number("audio.bass") ?? 0) - Double(f.bass) * 100) < 0.001)
        #expect(live.series["audio.bands"]?.count == 24)
        #expect(live.series["audio.bands"]?.allSatisfy { $0 >= 0 && $0 <= 1 } == true)
        #expect(live.series["audio.level.history"]?.count == 72)
        #expect(live.series["audio.level.history"]?.last == 100)
        #expect(Template.render("{{audio.level}} {{audio.bpm}}", live) == "\(Int((Double(f.level) * 100).rounded())) 120")

        // the beat flag lasts about 120 ms, also when the reader looks later than the analysis was made
        #expect(AudioSource.context(songFeatures(at: 10.10), on: true, now: 10.10).number("audio.beat") == 1)
        #expect(AudioSource.context(songFeatures(at: 10.20), on: true, now: 10.20).number("audio.beat") == 0)
        #expect(AudioSource.context(songFeatures(at: 10.03), on: true, now: 10.20).number("audio.beat") == 0)

        // not listening: everything is there and is zero
        let off = AudioSource.context(f, on: false, now: 10.03)
        #expect(Set(off.values.keys) == keys && Set(off.series.keys) == series)
        #expect(keys.allSatisfy { off.number($0) == 0 })
        #expect(off.series["audio.bands"] == [Double](repeating: 0, count: 24))
        #expect(off.series["audio.level.history"] == [Double](repeating: 0, count: 72))
    }

    // MARK: Visualiser

    @Test func visualizerDrawsEveryStyleWithinTheBarLimits() {
        let palette = Palette.builtin.first { $0.id == "rainbow" }!.rgba
        for style in VisualizerStyle.allCases {
            var visualizer = Visualizer()
            var frame = PixelBuffer(width: 1, height: 1)
            for step in 0..<40 {
                let now = 10 + Double(step) / 30
                var f = songFeatures(at: now)
                f.levelHistory = (0..<72).map { Float(0.5 + 0.4 * sin(Double($0 + step) / 5)) }
                f.waveform = (0..<72).map { Float(0.8 * sin(Double($0 + step) / 4)) }
                frame = visualizer.render(f, style: style, palette: palette, sinceBeat: f.sinceBeat(at: now), dt: 1.0 / 30)
                #expect(frame.width == 72 && frame.height == 16)
                #expect(Set(frame.pixels).count <= 32, "\(style.rawValue) uses \(Set(frame.pixels).count) colors")
            }
            #expect(!frame.isBlank, "\(style.rawValue) draws nothing")
        }
        // silence is a calm picture, not a crash
        var visualizer = Visualizer()
        var quiet = AudioFeatures()
        quiet.silentFor = 10
        for style in VisualizerStyle.allCases {
            let frame = visualizer.render(quiet, style: style, palette: palette, sinceBeat: 100, dt: 0.033)
            #expect(frame.width == 72 && frame.height == 16)
        }
    }

    // MARK: Settings

    @Test func settingsSurviveSavingAndOldFiles() throws {
        var settings = MusicSettings()
        settings.effect = .chase
        settings.source = MusicSettings.inputPrefix + "BuiltInMicrophoneDevice"
        settings.userPalettes = [Palette(id: "mine", name: "Моя", colors: ["#FF0000", "#00FF00"])]
        settings.paletteID = "mine"
        settings.lamps["a"] = { var l = LampSettings(); l.on = false; l.band = .treble; l.floor = 10; l.ceiling = 60; return l }()
        settings.lampOrder = ["c", "a"]
        settings.visualizer = true
        settings.visualizerStyle = .mirror
        let data = try JSONEncoder().encode(settings)
        let back = try JSONDecoder().decode(MusicSettings.self, from: data)
        #expect(back == settings)
        #expect(back.inputUID == "BuiltInMicrophoneDevice" && !back.usesSystemSound)
        #expect(back.palette.rgba == [RGBA(255, 0, 0), RGBA(0, 255, 0)] && back.paletteIsUserMade)
        #expect(back.ordered(["a", "b", "c", "d"]) == ["c", "a", "b", "d"])
        #expect(back.lamp("a").band == .treble && back.lamp("unknown").on)

        // a file from an older version, or one with a value this version does not know
        let old = try JSONDecoder().decode(MusicSettings.self, from: Data(#"{"effect":"lasers","sensitivity":1.5,"paletteID":"gone"}"#.utf8))
        #expect(old.effect == .pulse && old.sensitivity == 1.5)
        #expect(old.palette.id == Palette.builtin[0].id)
        // nothing starts by itself on a fresh install
        #expect(!MusicSettings().listening && !MusicSettings().startedOnce && MusicSettings().usesSystemSound)
        #expect(Palette.builtin.allSatisfy { $0.rgba.count == $0.colors.count && $0.colors.count >= 2 })
    }
}
