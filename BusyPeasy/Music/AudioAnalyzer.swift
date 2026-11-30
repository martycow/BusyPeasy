import Accelerate
import Foundation

/// What the analyser knows about the sound right now. All levels are after automatic gain, so 1 means "loud for this track".
nonisolated struct AudioFeatures: Sendable, Equatable {
    static let bandCount = 24
    static let historyCount = 72

    /// Seconds of audio analysed so far (the analyser's own clock).
    var time: Double = 0
    /// Overall loudness, 0…1.
    var level: Float = 0
    var bass: Float = 0
    var mid: Float = 0
    var treble: Float = 0
    /// 24 log-spaced bands from 40 Hz to 16 kHz, 0…1, smoothed.
    var bands: [Float] = Array(repeating: 0, count: AudioFeatures.bandCount)
    /// Grows by one on every beat.
    var beatCount = 0
    /// When the last beat happened, on the analyser's clock.
    var lastBeatTime: Double = -1000
    /// How hard the last beat hit, 0…1.
    var beatStrength: Float = 0
    /// Tempo in beats per minute; 0 while unknown.
    var bpm: Double = 0
    /// Loudness over the last 7 seconds, oldest first, 0…1.
    var levelHistory: [Float] = Array(repeating: 0, count: AudioFeatures.historyCount)
    /// The newest piece of the wave, −1…1.
    var waveform: [Float] = Array(repeating: 0, count: AudioFeatures.historyCount)
    /// Seconds since there was sound above the noise gate.
    var silentFor: Double = 1000
    /// A sample that is not zero has arrived (the source really delivers audio).
    var heardSignal = false
    /// The loudest raw sample of the last moments, 0…1, before automatic gain.
    var inputPeak: Float = 0
    /// System uptime when this snapshot was published; set by the pipeline.
    var stamp: Double = 0

    var isSilent: Bool { silentFor > 0.5 }

    /// Seconds since the last beat, for a reader whose clock (`ProcessInfo.systemUptime`) shows `now`.
    func sinceBeat(at now: Double) -> Double {
        (time - lastBeatTime) + max(0, now - stamp)
    }
}

/// Turns a stream of mono samples into levels, a spectrum, beats and a tempo. Uses vDSP.
/// Not thread-safe: feed it from one queue.
nonisolated final class AudioAnalyzer {
    struct Options: Sendable {
        /// Sound whose RMS is below this is treated as silence (about −70 dBFS).
        var noiseGate: Float = 0.0003
        /// Automatic gain never assumes the loudest sound is quieter than this, so hiss is not blown up to full scale.
        var minReference: Float = 0.004
        /// Follow the room's steady noise and gate it out. For microphones.
        var adaptiveGate = false

        static let system = Options()
        static let microphone = Options(noiseGate: 0.0006, minReference: 0.008, adaptiveGate: true)
    }

    let sampleRate: Double
    let fftSize: Int
    let hop: Int
    /// Seconds per analysis step.
    let frameDuration: Double
    let options: Options

    // Buffers, allocated once.
    private let window: UnsafeMutablePointer<Float>
    private let hann: UnsafeMutablePointer<Float>
    private let windowed: UnsafeMutablePointer<Float>
    private let real: UnsafeMutablePointer<Float>
    private let imag: UnsafeMutablePointer<Float>
    private let power: UnsafeMutablePointer<Float>
    private let pending: UnsafeMutablePointer<Float>
    private var pendingCount = 0
    private let setup: FFTSetup
    private let log2n: vDSP_Length

    // Spectrum layout.
    private var bandLow = [Float](repeating: 0, count: AudioFeatures.bandCount)
    private var bandHigh = [Float](repeating: 0, count: AudioFeatures.bandCount)
    private var bandTilt = [Float](repeating: 1, count: AudioFeatures.bandCount)
    private let bassBins: Range<Int>
    private let midBins: Range<Int>
    private let trebleBins: Range<Int>

    // Automatic gain: slow-falling peaks of each measure.
    private var fullPeak: Float = 0
    private var bassPeak: Float = 0
    private var midPeak: Float = 0
    private var treblePeak: Float = 0
    private var levelPeak: Float = 0
    private var spectrumPeak: Float = 0
    private var lowPeak: Float = 0
    private var wavePeak: Float = 0
    private var noiseEstimate: Float = .infinity
    private let release: Float

    // Smoothed outputs.
    private var level: Float = 0
    private var bass: Float = 0
    private var mid: Float = 0
    private var treble: Float = 0
    private var bands = [Float](repeating: 0, count: AudioFeatures.bandCount)
    private var inputPeak: Float = 0
    private let fastUp: Float
    private let fastDown: Float
    private let bandUp: Float
    private let bandDown: Float

    // Clock and silence.
    private var time: Double = 0
    private var lastSound: Double = -1000
    private var heardSignal = false

    // Beat detection: low-passed envelope → onsets → adaptive threshold.
    private var lowpass = [Biquad(), Biquad()]
    private var envelope1: Float = 0
    private var envelope2: Float = 0
    private let envelopeStep: Float
    private var previousEnvelope: (Float, Float) = (0, 0)
    private var onsets: [Float]
    private var onsetIndex = 0
    private var beatCount = 0
    private var lastBeat: Double = -1000
    private var beatStrength: Float = 0

    // Tempo: autocorrelation of the onset curve.
    private var tempoCurve: [Float]
    private var tempoIndex = 0
    private var tempoFilled = 0
    private var tempoScratch: [Float]
    private var correlation: [Float]
    private var sinceTempo: Double = 0
    private var recentTempos: [Double] = []
    private var lastTempoAt: Double = -1000
    private var bpm: Double = 0

    // Loudness history, ten values a second.
    private var history = [Float](repeating: 0, count: AudioFeatures.historyCount)
    private var historyPeak: Float = 0
    private var sinceHistory: Double = 0

    init(sampleRate: Double, options: Options = .system) {
        self.sampleRate = sampleRate > 1000 ? sampleRate : 48000
        self.options = options
        // About 43 ms of sound per spectrum at any sample rate.
        var n = 2048
        while Double(n) < self.sampleRate * 0.04 { n <<= 1 }
        fftSize = n
        hop = n / 4
        frameDuration = Double(hop) / self.sampleRate
        log2n = vDSP_Length(n.trailingZeroBitCount)
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!

        func buffer(_ count: Int) -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: count)
            p.initialize(repeating: 0, count: count)
            return p
        }
        window = buffer(n)
        hann = buffer(n)
        windowed = buffer(n)
        real = buffer(n / 2)
        imag = buffer(n / 2)
        power = buffer(n / 2)
        pending = buffer(hop)
        vDSP_hann_window(hann, vDSP_Length(n), Int32(vDSP_HANN_DENORM))

        let dt = Float(frameDuration)
        release = exp(-dt / 5)
        fastUp = 1 - exp(-dt / 0.008)
        fastDown = 1 - exp(-dt / 0.09)
        bandUp = 1 - exp(-dt / 0.012)
        bandDown = 1 - exp(-dt / 0.2)
        envelopeStep = 1 - exp(-1 / Float(self.sampleRate * 0.012))

        let binWidth = self.sampleRate / Double(n)
        func bins(_ low: Double, _ high: Double) -> Range<Int> {
            let a = max(1, Int((low / binWidth).rounded(.up)))
            let b = min(n / 2 - 1, Int((high / binWidth).rounded(.down)))
            return a..<max(a + 1, b + 1)
        }
        let top = min(16000, self.sampleRate * 0.45)
        bassBins = bins(30, 250)
        midBins = bins(250, 4000)
        trebleBins = bins(4000, top)
        let bottom = 40.0
        for i in 0..<AudioFeatures.bandCount {
            let low = bottom * pow(top / bottom, Double(i) / Double(AudioFeatures.bandCount))
            let high = bottom * pow(top / bottom, Double(i + 1) / Double(AudioFeatures.bandCount))
            bandLow[i] = Float(low / binWidth)
            bandHigh[i] = Float(high / binWidth)
            // Music has less energy up high; a mild lift keeps the right side of the picture alive.
            bandTilt[i] = Float(pow(sqrt(low * high) / 1000, 0.25))
        }

        lowpass[0].setLowpass(frequency: 150, sampleRate: self.sampleRate)
        lowpass[1].setLowpass(frequency: 150, sampleRate: self.sampleRate)
        onsets = [Float](repeating: 0, count: max(8, Int((1.5 / frameDuration).rounded())))
        let tempoLength = max(64, Int((8 / frameDuration).rounded()))
        tempoCurve = [Float](repeating: 0, count: tempoLength)
        tempoScratch = [Float](repeating: 0, count: tempoLength)
        correlation = [Float](repeating: 0, count: tempoLength / 2 + 2)
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
        for p in [window, hann, windowed, real, imag, power, pending] { p.deallocate() }
    }

    // MARK: Input

    func process(_ samples: [Float]) {
        samples.withUnsafeBufferPointer { if let base = $0.baseAddress { process(base, count: $0.count) } }
    }

    func process(_ input: UnsafePointer<Float>, count: Int) {
        var offset = 0
        while offset < count {
            let take = min(hop - pendingCount, count - offset)
            (pending + pendingCount).update(from: input + offset, count: take)
            pendingCount += take
            offset += take
            if pendingCount == hop {
                pendingCount = 0
                step()
            }
        }
    }

    // MARK: Output

    func features() -> AudioFeatures {
        var out = AudioFeatures()
        out.time = time
        out.level = level
        out.bass = bass
        out.mid = mid
        out.treble = treble
        out.bands = bands
        out.beatCount = beatCount
        out.lastBeatTime = lastBeat
        out.beatStrength = beatStrength
        out.bpm = bpm
        out.silentFor = time - lastSound
        out.heardSignal = heardSignal
        out.inputPeak = inputPeak
        // history is a ring: the oldest value sits at the write position
        let slot = historySlot
        for i in 0..<AudioFeatures.historyCount {
            out.levelHistory[i] = history[(slot + i) % AudioFeatures.historyCount]
        }
        out.waveform = waveform()
        return out
    }

    private var historySlot = 0

    /// 72 points of the newest sound, each the strongest sample of its slice.
    private func waveform() -> [Float] {
        var out = [Float](repeating: 0, count: AudioFeatures.historyCount)
        guard time - lastSound < frameDuration * 2 else { return out }
        let slice = max(1, min(fftSize / AudioFeatures.historyCount, Int(sampleRate / 4000)))
        let start = fftSize - slice * AudioFeatures.historyCount
        let reference = max(wavePeak, options.minReference)
        for i in 0..<AudioFeatures.historyCount {
            var best: Float = 0
            for j in 0..<slice {
                let v = window[start + i * slice + j]
                if abs(v) > abs(best) { best = v }
            }
            out[i] = max(-1, min(1, best / reference))
        }
        return out
    }

    // MARK: One step (hop)

    private func step() {
        let n = fftSize
        let dt = frameDuration
        time += dt

        // slide the window and add the new samples at its end
        window.update(from: window + hop, count: n - hop)
        (window + (n - hop)).update(from: pending, count: hop)

        var hopPeak: Float = 0
        var hopRMS: Float = 0
        var windowRMS: Float = 0
        vDSP_maxmgv(pending, 1, &hopPeak, vDSP_Length(hop))
        vDSP_rmsqv(pending, 1, &hopRMS, vDSP_Length(hop))
        vDSP_rmsqv(window, 1, &windowRMS, vDSP_Length(n))
        if hopPeak > 0 { heardSignal = true }
        inputPeak = max(hopPeak, inputPeak * exp(-Float(dt) / 0.3))

        // Noise gate. A microphone hears the room all the time, so its gate follows the steady noise.
        var gate = options.noiseGate
        if options.adaptiveGate {
            if windowRMS < noiseEstimate {
                noiseEstimate = noiseEstimate.isFinite ? noiseEstimate + (windowRMS - noiseEstimate) * 0.2 : windowRMS
            } else {
                noiseEstimate *= exp(Float(dt) / 20)
            }
            noiseEstimate = min(noiseEstimate, 0.05 * max(levelPeak, options.minReference))
            gate = max(gate, noiseEstimate * 2)
        }
        let silent = windowRMS < gate
        if !silent { lastSound = time }

        // The beat envelope filter runs through silence too, so it has no jumps.
        let low = lowEnvelope()

        var rawLevel: Float = 0, rawBass: Float = 0, rawMid: Float = 0, rawTreble: Float = 0
        if silent {
            fullPeak *= release; bassPeak *= release; midPeak *= release; treblePeak *= release
            levelPeak *= release; spectrumPeak *= release; wavePeak *= release
            for i in 0..<AudioFeatures.bandCount { bands[i] += (0 - bands[i]) * bandDown }
        } else {
            spectrum()
            let bassAmp = amplitude(bassBins)
            let midAmp = amplitude(midBins)
            let trebleAmp = amplitude(trebleBins)
            let fullAmp = sqrt(bassAmp * bassAmp + midAmp * midAmp + trebleAmp * trebleAmp)
            track(&fullPeak, fullAmp)
            track(&bassPeak, bassAmp)
            track(&midPeak, midAmp)
            track(&treblePeak, trebleAmp)
            track(&levelPeak, hopRMS)
            track(&wavePeak, hopPeak)
            // A band that is far quieter than the whole sound must not be blown up to full scale.
            let shared = 0.05 * max(fullPeak, options.minReference)
            rawBass = min(1, bassAmp / max(bassPeak, shared))
            rawMid = min(1, midAmp / max(midPeak, shared))
            rawTreble = min(1, trebleAmp / max(treblePeak, shared))
            rawLevel = min(1, hopRMS / max(levelPeak, options.minReference * 0.5))
            updateBands()
        }
        smooth(&level, rawLevel, fastUp, fastDown)
        smooth(&bass, rawBass, fastUp, fastDown)
        smooth(&mid, rawMid, fastUp, fastDown)
        smooth(&treble, rawTreble, fastUp, fastDown)

        detectBeat(envelope: silent ? 0 : low, dt: dt)

        sinceTempo += dt
        if sinceTempo >= 0.5 {
            sinceTempo = 0
            estimateTempo()
        }

        historyPeak = max(historyPeak, level)
        sinceHistory += dt
        if sinceHistory >= 0.1 {
            sinceHistory -= 0.1
            history[historySlot] = historyPeak
            historySlot = (historySlot + 1) % AudioFeatures.historyCount
            historyPeak = 0
        }
    }

    private func track(_ peak: inout Float, _ value: Float) {
        if value > peak { peak += (value - peak) * 0.4 } else { peak *= release }
    }

    private func smooth(_ current: inout Float, _ target: Float, _ up: Float, _ down: Float) {
        current += (target - current) * (target > current ? up : down)
        if current < 0.0005 { current = 0 }
    }

    // MARK: Spectrum

    /// Fills `power` so that a full-scale sine gives about 1 in its bin.
    private func spectrum() {
        let n = fftSize
        let half = n / 2
        vDSP_vmul(window, 1, hann, 1, windowed, 1, vDSP_Length(n))
        var split = DSPSplitComplex(realp: real, imagp: imag)
        windowed.withMemoryRebound(to: DSPComplex.self, capacity: half) {
            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
        vDSP_zvmags(&split, 1, power, 1, vDSP_Length(half))
        // vDSP's packed real FFT is twice the textbook one, and the Hann window halves the amplitude.
        var scale = 4 / (Float(n) * Float(n))
        vDSP_vsmul(power, 1, &scale, power, 1, vDSP_Length(half))
        power[0] = 0
    }

    private func amplitude(_ bins: Range<Int>) -> Float {
        var sum: Float = 0
        vDSP_sve(power + bins.lowerBound, 1, &sum, vDSP_Length(bins.count))
        return sqrt(max(0, sum))
    }

    private func updateBands() {
        let half = fftSize / 2
        var raw = [Float](repeating: 0, count: AudioFeatures.bandCount)
        var top: Float = 0
        for i in 0..<AudioFeatures.bandCount {
            let low = bandLow[i], high = bandHigh[i]
            var sum: Float = 0
            if high - low < 1.5 {
                // narrower than a bin: read the spectrum between two bins
                let center = (low + high) / 2
                let k = min(half - 2, max(1, Int(center)))
                let f = min(1, max(0, center - Float(k)))
                sum = power[k] * (1 - f) + power[k + 1] * f
            } else {
                let a = min(half - 1, max(1, Int(low.rounded(.up))))
                let b = min(half, max(a + 1, Int(high.rounded(.up))))
                vDSP_sve(power + a, 1, &sum, vDSP_Length(b - a))
            }
            raw[i] = sqrt(max(0, sum)) * bandTilt[i]
            top = max(top, raw[i])
        }
        track(&spectrumPeak, top)
        let reference = max(spectrumPeak, options.minReference)
        // 40 dB below the loudest band is the bottom of the picture
        for i in 0..<AudioFeatures.bandCount {
            let db = 20 * log10(raw[i] / reference + 1e-9)
            let target = max(0, min(1, 1 + db / 40))
            bands[i] += (target - bands[i]) * (target > bands[i] ? bandUp : bandDown)
            if bands[i] < 0.002 { bands[i] = 0 }
        }
    }

    // MARK: Beats

    /// Loudness of everything below about 150 Hz, followed with a 25 ms lag so a sustained bass note is flat.
    private func lowEnvelope() -> Float {
        var e1 = envelope1, e2 = envelope2
        var first = lowpass[0], second = lowpass[1]
        let k = envelopeStep
        for i in 0..<hop {
            let y = second.process(first.process(pending[i]))
            e1 += (y * y - e1) * k
            e2 += (e1 - e2) * k
        }
        // denormals and filter blow-ups must not poison the state
        if !e1.isFinite || !e2.isFinite { e1 = 0; e2 = 0; first.reset(); second.reset() }
        if e2 < 1e-20 { e2 = 0 }
        envelope1 = e1; envelope2 = e2
        lowpass[0] = first; lowpass[1] = second
        return sqrt(e2)
    }

    private func detectBeat(envelope: Float, dt: Double) {
        if envelope > lowPeak { lowPeak += (envelope - lowPeak) * 0.4 } else { lowPeak *= release }
        // compare with two steps back: a kick rises over 10–20 ms
        let onset = max(0, envelope - previousEnvelope.0)
        previousEnvelope = (previousEnvelope.1, envelope)

        var mean: Float = 0, meanSquare: Float = 0
        vDSP_meanv(onsets, 1, &mean, vDSP_Length(onsets.count))
        vDSP_measqv(onsets, 1, &meanSquare, vDSP_Length(onsets.count))
        let deviation = sqrt(max(0, meanSquare - mean * mean))
        let reference = max(lowPeak, 0.05 * max(levelPeak, options.minReference * 0.5))
        // adaptive part: clearly above what the last second and a half looked like;
        // fixed part: a real hit, not ripple on a long bass note
        let threshold = max(mean + 1.5 * deviation, 0.15 * reference)
        if onset > threshold, time - lastBeat >= 0.25 {
            beatCount += 1
            lastBeat = time
            beatStrength = min(1, onset / reference)
        }
        onsets[onsetIndex] = onset
        onsetIndex = (onsetIndex + 1) % onsets.count

        tempoCurve[tempoIndex] = min(2, onset / max(reference, 1e-9))
        tempoIndex = (tempoIndex + 1) % tempoCurve.count
        tempoFilled = min(tempoCurve.count, tempoFilled + 1)
    }

    // MARK: Tempo

    private func estimateTempo() {
        let dt = frameDuration
        defer {
            // forget a tempo that has not been confirmed for a while
            if time - lastTempoAt > 4 { bpm = 0; recentTempos.removeAll(keepingCapacity: true) }
        }
        let count = tempoFilled
        guard Double(count) * dt >= 3.5 else { return }
        // oldest first
        let length = tempoCurve.count
        let start = (tempoIndex - count + length) % length
        for i in 0..<count { tempoScratch[i] = tempoCurve[(start + i) % length] }
        var mean: Float = 0
        vDSP_meanv(tempoScratch, 1, &mean, vDSP_Length(count))
        var shift = -mean
        vDSP_vsadd(tempoScratch, 1, &shift, &tempoScratch, 1, vDSP_Length(count))
        var zero: Float = 0
        vDSP_measqv(tempoScratch, 1, &zero, vDSP_Length(count))
        guard zero > 1e-7 else { return }

        // 67…200 beats a minute
        let shortest = max(2, Int((0.3 / dt).rounded(.down)))
        let longest = Int((0.9 / dt).rounded(.up))
        let maxLag = min(correlation.count - 1, count / 2)
        guard maxLag > longest + 2 else { return }
        tempoScratch.withUnsafeBufferPointer { x in
            guard let base = x.baseAddress else { return }
            for lag in shortest - 1...maxLag {
                var dot: Float = 0
                vDSP_dotpr(base, 1, base + lag, 1, &dot, vDSP_Length(count - lag))
                correlation[lag] = dot / Float(count - lag)
            }
        }
        var best = 0
        var bestScore: Float = 0
        for lag in shortest...longest {
            let tempo = 60 / (Double(lag) * dt)
            let octaves = log2(tempo / 120)
            let prior = Float(exp(-0.5 * (octaves / 0.8) * (octaves / 0.8)))
            // a real beat period also repeats at twice the distance
            let double = lag * 2 <= maxLag ? max(0, correlation[lag * 2]) : 0
            let score = (correlation[lag] + 0.5 * double) * prior
            if score > bestScore { bestScore = score; best = lag }
        }
        guard best > 0, correlation[best] / zero > 0.12 else { return }

        // Sharpen: the peaks at 2, 3 and 4 periods pin the period down better than one step of 10 ms can.
        var period = refinedPeak(around: Double(best), reach: 1, maxLag: maxLag) ?? Double(best)
        var weighted = period, weight = 1.0
        for multiple in 2...4 {
            let center = period * Double(multiple)
            guard Int(center) + multiple + 1 <= maxLag,
                  let peak = refinedPeak(around: center, reach: multiple, maxLag: maxLag),
                  correlation[Int(peak.rounded())] > 0.3 * correlation[best] else { break }
            weighted += peak
            weight += Double(multiple)
            period = weighted / weight
        }
        let tempo = 60 / (period * dt)
        guard tempo > 50, tempo < 220 else { return }
        recentTempos.append(tempo)
        if recentTempos.count > 5 { recentTempos.removeFirst() }
        bpm = recentTempos.sorted()[recentTempos.count / 2]
        lastTempoAt = time
    }

    /// The highest point of the correlation near `center`, placed between steps with a parabola.
    private func refinedPeak(around center: Double, reach: Int, maxLag: Int) -> Double? {
        let middle = Int(center.rounded())
        let low = max(2, middle - reach), high = min(maxLag - 1, middle + reach)
        guard low <= high else { return nil }
        var best = low
        for lag in low...high where correlation[lag] > correlation[best] { best = lag }
        guard best > 1, best < maxLag else { return Double(best) }
        let a = correlation[best - 1], b = correlation[best], c = correlation[best + 1]
        let bend = a - 2 * b + c
        guard bend < 0 else { return Double(best) }
        let offset = 0.5 * Double(a - c) / Double(bend)
        return Double(best) + max(-0.5, min(0.5, offset))
    }
}

/// One second-order filter section.
nonisolated struct Biquad {
    private var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var z1: Float = 0, z2: Float = 0

    mutating func setLowpass(frequency: Double, sampleRate: Double, q: Double = 0.7071) {
        let w = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(w) / (2 * q)
        let a0 = 1 + alpha
        b0 = Float((1 - cos(w)) / 2 / a0)
        b1 = Float((1 - cos(w)) / a0)
        b2 = b0
        a1 = Float(-2 * cos(w) / a0)
        a2 = Float((1 - alpha) / a0)
    }

    mutating func reset() { z1 = 0; z2 = 0 }

    /// Transposed direct form II.
    @inline(__always)
    mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}
