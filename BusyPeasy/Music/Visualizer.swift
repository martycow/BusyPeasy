import Foundation

/// Draws the sound on the bar's 72×16 screen. Every style stays within 32 colors, the most one frame can carry.
nonisolated struct Visualizer: Sendable {
    static let width = 72
    static let height = 16

    /// Falling marks above the spectrum bars.
    private var caps = [Float](repeating: 0, count: AudioFeatures.bandCount)

    init() {}

    /// `sinceBeat` is seconds since the last beat; `dt` is seconds since the previous frame.
    mutating func render(_ f: AudioFeatures, style: VisualizerStyle, palette: [RGBA], sinceBeat: Double, dt: Double) -> PixelBuffer {
        var out = PixelBuffer(width: Self.width, height: Self.height, fill: .black)
        let colors = palette.isEmpty ? [RGBA.white] : palette
        let fall = Float(max(0, min(0.5, dt)) * 0.9)
        for i in 0..<caps.count {
            let value = i < f.bands.count ? f.bands[i] : 0
            caps[i] = max(value, caps[i] - fall)
        }
        switch style {
        case .bars: bars(f, colors, &out)
        case .mirror: mirror(f, colors, &out)
        case .history: history(f, colors, &out)
        case .wave: wave(f, colors, &out)
        case .pulse: pulse(f, colors, sinceBeat, &out)
        }
        return out
    }

    /// 24 bars, two pixels wide with a one-pixel gap.
    private func bars(_ f: AudioFeatures, _ colors: [RGBA], _ out: inout PixelBuffer) {
        let h = Self.height
        for band in 0..<AudioFeatures.bandCount {
            let value = band < f.bands.count ? f.bands[band] : 0
            let color = PaletteMath.gradient(colors, Double(band) / Double(AudioFeatures.bandCount - 1))
            let x = band * 3
            let height = Int((value * Float(h)).rounded())
            if height > 0 {
                out.fillRect(x: x, y: h - height, w: 2, h: height, color)
            } else {
                // a faint floor so an empty band still has a place
                out.fillRect(x: x, y: h - 1, w: 2, h: 1, color.scaled(0.22))
            }
            let cap = Int((caps[band] * Float(h)).rounded())
            if cap > height, cap > 1 {
                out.fillRect(x: x, y: h - cap, w: 2, h: 1, .white)
            }
        }
    }

    /// Bass in the middle, highs at both edges, bars growing up and down from the center line.
    private func mirror(_ f: AudioFeatures, _ colors: [RGBA], _ out: inout PixelBuffer) {
        let pairs = AudioFeatures.bandCount / 2
        let middle = Self.height / 2
        for pair in 0..<pairs {
            let a = pair * 2 < f.bands.count ? f.bands[pair * 2] : 0
            let b = pair * 2 + 1 < f.bands.count ? f.bands[pair * 2 + 1] : 0
            let color = PaletteMath.gradient(colors, Double(pair) / Double(pairs - 1))
            let half = Int((max(a, b) * Float(middle)).rounded())
            let right = 37 + pair * 3
            let left = 33 - pair * 3
            if half > 0 {
                out.fillRect(x: right, y: middle - half, w: 2, h: half * 2, color)
                out.fillRect(x: left, y: middle - half, w: 2, h: half * 2, color)
            } else {
                out.fillRect(x: right, y: middle, w: 2, h: 1, color.scaled(0.22))
                out.fillRect(x: left, y: middle, w: 2, h: 1, color.scaled(0.22))
            }
        }
    }

    /// Loudness over the last seconds: the newest value is at the right edge.
    private func history(_ f: AudioFeatures, _ colors: [RGBA], _ out: inout PixelBuffer) {
        let h = Self.height
        let rows = (0..<h).map { PaletteMath.gradient(colors, Double($0) / Double(h - 1)) }
        let values = f.levelHistory
        for x in 0..<Self.width {
            let index = values.count - Self.width + x
            let value = index >= 0 && index < values.count ? values[index] : 0
            let height = max(1, Int((value * Float(h)).rounded()))
            for row in 0..<height {
                out[x, h - 1 - row] = value > 0 ? rows[row] : rows[0].scaled(0.22)
            }
        }
    }

    private func wave(_ f: AudioFeatures, _ colors: [RGBA], _ out: inout PixelBuffer) {
        let h = Self.height
        let center = Double(h - 1) / 2
        func y(_ x: Int) -> Int {
            let v = x < f.waveform.count ? Double(f.waveform[x]) : 0
            return max(0, min(h - 1, Int((center - v * center).rounded())))
        }
        // twelve color steps across the screen
        for x in 0..<Self.width {
            let color = PaletteMath.gradient(colors, Double(x / 6) / 11)
            let next = min(Self.width - 1, x + 1)
            out.line(x0: x, y0: y(x), x1: next, y1: y(next), f.isSilent ? color.scaled(0.3) : color)
        }
    }

    /// A block that fills the screen on the beat and shrinks back to the middle.
    private func pulse(_ f: AudioFeatures, _ colors: [RGBA], _ sinceBeat: Double, _ out: inout PixelBuffer) {
        let color = PaletteMath.pick(colors, f.beatCount)
        let hit = exp(-max(0, sinceBeat) / 0.28) * (0.6 + 0.4 * Double(f.beatStrength))
        let size = max(hit, 0.25 * Double(f.bass), f.isSilent ? 0 : 0.06)
        guard size > 0.01 else { return }
        let w = max(2, Int((Double(Self.width) * min(1, size * 1.05)).rounded()) / 2 * 2)
        let h = max(2, Int((Double(Self.height) * min(1, size * 1.4)).rounded()) / 2 * 2)
        out.fillRoundRect(x: (Self.width - w) / 2, y: (Self.height - h) / 2, w: w, h: h, radius: min(3, h / 2),
                          color.scaled(0.3 + 0.7 * min(1, size)))
    }
}
