import CoreGraphics
import Foundation
import ImageIO

/// How a big picture is turned into LED pixels. Every field maps to a control the user sees the effect of at once.
nonisolated struct ConversionOptions: Codable, Equatable, Sendable {
    enum Fit: String, Codable, CaseIterable, Sendable, Identifiable {
        /// Fill the target and crop what sticks out.
        case fill
        /// Show the whole picture, with empty bars.
        case fit
        /// Squeeze to the target's shape.
        case stretch

        var id: String { rawValue }
        var title: String {
            switch self {
            case .fill: L("Заполнить")
            case .fit: L("Вписать")
            case .stretch: L("Растянуть")
            }
        }
    }

    enum Background: String, Codable, CaseIterable, Sendable, Identifiable {
        /// Leave the picture's own background.
        case keep
        /// Turn the background into unlit black pixels.
        case black
        /// Make the background transparent, so the picture can lie on top of other layers.
        case transparent

        var id: String { rawValue }
        var title: String {
            switch self {
            case .keep: L("Как есть")
            case .black: L("В чёрный")
            case .transparent: L("Прозрачный")
            }
        }
    }

    var fit = Fit.fill
    /// 1 = as fitted; more = closer.
    var zoom = 1.0
    /// −1…1: moves the crop window left/right and up/down.
    var offsetX = 0.0
    var offsetY = 0.0
    /// Cut the empty margins around the subject before fitting.
    var trim = false
    /// 0…1.
    var sharpen = 0.4
    /// 0…1.
    var contrast = 0.3
    /// 0…1: extra color strength, so LEDs do not look washed out.
    var saturation = 0.3
    /// Most colors in the result; 0 = no limit.
    var colors = 8
    var background = Background.black
    /// 0…1: how different from the background color a pixel must be to count as part of the picture,
    /// and how dark a pixel may be before it is switched off.
    var threshold = 0.18

    static func preferred(for target: PixelTarget) -> ConversionOptions {
        var o = ConversionOptions()
        if target.isIcon {
            o.trim = true
            o.fit = .fit
            o.colors = 6
        }
        return o
    }
}

/// A picture decoded once into plain bytes, at a working size that is plenty for a 72×16 result.
nonisolated struct SourceBitmap: Equatable, Sendable {
    let width: Int
    let height: Int
    /// RGBA, not premultiplied, row by row from the top.
    let bytes: [UInt8]

    static let maxSide = 512

    init?(cgImage image: CGImage, maxSide: Int = SourceBitmap.maxSide) {
        let iw = image.width, ih = image.height
        guard iw > 0, ih > 0 else { return nil }
        let scale = min(1, Double(maxSide) / Double(max(iw, ih)))
        let w = max(1, Int((Double(iw) * scale).rounded())), h = max(1, Int((Double(ih) * scale).rounded()))
        var raw = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = raw.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            // Small pictures (pixel art, icons) keep their hard edges; big ones are averaged.
            ctx.interpolationQuality = scale < 1 ? .high : .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        for i in 0..<(w * h) {
            let a = raw[i * 4 + 3]
            guard a > 0, a < 255 else { continue }
            let k = 255.0 / Double(a)
            raw[i * 4] = UInt8(min(255, Double(raw[i * 4]) * k))
            raw[i * 4 + 1] = UInt8(min(255, Double(raw[i * 4 + 1]) * k))
            raw[i * 4 + 2] = UInt8(min(255, Double(raw[i * 4 + 2]) * k))
        }
        width = w; height = h; bytes = raw
    }

    init?(data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        self.init(cgImage: image)
    }

    init(buffer: PixelBuffer) {
        width = buffer.width; height = buffer.height
        var raw = [UInt8](repeating: 0, count: buffer.width * buffer.height * 4)
        for (i, p) in buffer.pixels.enumerated() {
            raw[i * 4] = p.r; raw[i * 4 + 1] = p.g; raw[i * 4 + 2] = p.b; raw[i * 4 + 3] = p.a
        }
        bytes = raw
    }

    /// The working picture as PNG, for the history on disk.
    func pngData() -> Data? {
        var out = PixelBuffer(width: width, height: height)
        for i in 0..<(width * height) {
            out.pixels[i] = RGBA(bytes[i * 4], bytes[i * 4 + 1], bytes[i * 4 + 2], bytes[i * 4 + 3])
        }
        return out.pngData()
    }
}

/// Turns a picture into LED pixels: find the background, crop, average each LED's patch, then make it punchy.
nonisolated enum ImageConversion {
    static func convert(_ source: SourceBitmap, to target: PixelTarget, options: ConversionOptions) -> PixelBuffer {
        convert(source, width: target.width, height: target.height, options: options)
    }

    static func convert(_ source: SourceBitmap, width: Int, height: Int, options o: ConversionOptions) -> PixelBuffer {
        var (out, lit) = sampled(source, width: width, height: height, options: o, content: nil)
        if o.colors > 0 { out = limited(out, lit: lit, colors: o.colors) }
        return finished(out, lit: lit, background: o.background)
    }

    /// The frames of an animation, converted so that they stay one picture: the same crop in every frame
    /// (with "trim", the box that holds the subject in all frames) and one set of colors for all of them.
    static func convertFrames(_ sources: [SourceBitmap], width: Int, height: Int, options o: ConversionOptions) -> [PixelBuffer] {
        guard sources.count > 1 else { return sources.map { convert($0, width: width, height: height, options: o) } }
        let content = o.trim ? sharedContent(sources, tolerance: o.threshold) : nil
        var parts = sources.map { sampled($0, width: width, height: height, options: o, content: content ?? ContentBox.whole) }
        if o.colors > 0 {
            // one palette from the lit pixels of all frames, so a color does not flicker between frames
            var all: [RGBA] = []
            for part in parts { for i in part.0.pixels.indices where part.lit[i] { all.append(RGBA(part.0.pixels[i].r, part.0.pixels[i].g, part.0.pixels[i].b)) } }
            if !all.isEmpty {
                var strip = PixelBuffer(width: all.count, height: 1)
                strip.pixels = all
                let (palette, map) = strip.quantized(limit: max(1, o.colors))
                var n = 0
                for f in parts.indices {
                    for i in parts[f].0.pixels.indices where parts[f].lit[i] {
                        parts[f].0.pixels[i] = palette[map[n]]
                        n += 1
                    }
                }
            }
        }
        return parts.map { finished($0.0, lit: $0.lit, background: o.background) }
    }

    static func convertFrames(_ sources: [SourceBitmap], to target: PixelTarget, options: ConversionOptions) -> [PixelBuffer] {
        convertFrames(sources, width: target.width, height: target.height, options: options)
    }

    /// A box inside a picture, in parts of its width and height (0…1).
    struct ContentBox: Equatable, Sendable {
        var x: Double, y: Double, w: Double, h: Double
        static let whole = ContentBox(x: 0, y: 0, w: 1, h: 1)
    }

    /// The box that holds everything that is not background, or nil when the picture is all background.
    static func content(_ source: SourceBitmap, tolerance: Double) -> ContentBox? {
        let sw = source.width, sh = source.height
        guard sw > 0, sh > 0 else { return nil }
        let mask = backgroundMask(source, tolerance: tolerance)
        var minX = sw, maxX = -1, minY = sh, maxY = -1
        for y in 0..<sh { for x in 0..<sw where !mask[y * sw + x] { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) } }
        guard maxX >= minX, maxY >= minY else { return nil }
        return ContentBox(x: Double(minX) / Double(sw), y: Double(minY) / Double(sh),
                          w: Double(maxX - minX + 1) / Double(sw), h: Double(maxY - minY + 1) / Double(sh))
    }

    /// The smallest box that holds the subject in every frame, so trimming does not make the subject jump or change size.
    static func sharedContent(_ sources: [SourceBitmap], tolerance: Double) -> ContentBox? {
        var x0 = 1.0, y0 = 1.0, x1 = 0.0, y1 = 0.0
        for source in sources {
            guard let box = content(source, tolerance: tolerance) else { continue }
            x0 = min(x0, box.x); y0 = min(y0, box.y); x1 = max(x1, box.x + box.w); y1 = max(y1, box.y + box.h)
        }
        guard x1 > x0, y1 > y0 else { return nil }
        return ContentBox(x: x0, y: y0, w: x1 - x0, h: y1 - y0)
    }

    /// Steps 1–5: the LED pixels before the color limit, and which of them are lit.
    /// `content`: the box to show when trimming; nil = find it in this picture.
    private static func sampled(_ source: SourceBitmap, width: Int, height: Int, options o: ConversionOptions, content: ContentBox?) -> (PixelBuffer, lit: [Bool]) {
        var out = PixelBuffer(width: width, height: height)
        let sw = source.width, sh = source.height
        guard sw > 0, sh > 0, width > 0, height > 0 else { return (out, [Bool](repeating: false, count: max(0, width * height))) }

        // 1. Which source pixels are background.
        let removeBackground = o.background != .keep
        let mask: [Bool] = removeBackground || o.trim ? backgroundMask(source, tolerance: o.threshold) : []
        func isBackground(_ i: Int) -> Bool { mask.isEmpty ? source.bytes[i * 4 + 3] < 16 : mask[i] }

        // 2. The part of the source to show.
        var base = (x: 0.0, y: 0.0, w: Double(sw), h: Double(sh))
        if o.trim, let content {
            base = (content.x * Double(sw), content.y * Double(sh), max(1, content.w * Double(sw)), max(1, content.h * Double(sh)))
        } else if o.trim {
            var minX = sw, maxX = -1, minY = sh, maxY = -1
            for y in 0..<sh { for x in 0..<sw where !mask[y * sw + x] { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) } }
            if maxX >= minX, maxY >= minY {
                base = (Double(minX), Double(minY), Double(maxX - minX + 1), Double(maxY - minY + 1))
            }
        }
        let zoom = max(0.25, o.zoom)
        var win = (w: base.w, h: base.h)
        let targetRatio = Double(width) / Double(height), baseRatio = base.w / base.h
        switch o.fit {
        case .stretch: break
        case .fill:
            if baseRatio > targetRatio { win.w = base.h * targetRatio } else { win.h = base.w / targetRatio }
        case .fit:
            if baseRatio > targetRatio { win.h = base.w / targetRatio } else { win.w = base.h * targetRatio }
        }
        win.w /= zoom; win.h /= zoom
        // The offsets move the window inside the slack between it and the base (or the picture inside the window).
        let slackX = base.w - win.w, slackY = base.h - win.h
        let originX = base.x + slackX / 2 + max(-1, min(1, o.offsetX)) * abs(slackX) / 2
        let originY = base.y + slackY / 2 + max(-1, min(1, o.offsetY)) * abs(slackY) / 2

        // 3. One LED = the average of its patch of the source. Background pixels are left out of the average,
        //    so edges stay the picture's own color instead of a muddy mix.
        let cellW = win.w / Double(width), cellH = win.h / Double(height)
        var lit = [Bool](repeating: false, count: width * height)
        for ty in 0..<height {
            for tx in 0..<width {
                let x0 = originX + Double(tx) * cellW, y0 = originY + Double(ty) * cellH
                let ix0 = Int(x0.rounded(.down)), ix1 = max(Int(x0.rounded(.down)), Int((x0 + cellW).rounded(.up)) - 1)
                let iy0 = Int(y0.rounded(.down)), iy1 = max(Int(y0.rounded(.down)), Int((y0 + cellH).rounded(.up)) - 1)
                // a patch bigger than 12×12 is sampled on a grid: enough for an average
                let stepX = max(1, (ix1 - ix0 + 1) / 12), stepY = max(1, (iy1 - iy0 + 1) / 12)
                var r = 0.0, g = 0.0, b = 0.0, a = 0.0, inside = 0.0, all = 0.0
                var yy = iy0
                while yy <= iy1 {
                    var xx = ix0
                    while xx <= ix1 {
                        all += 1
                        if xx >= 0, yy >= 0, xx < sw, yy < sh {
                            let i = yy * sw + xx
                            if !(removeBackground && isBackground(i)) {
                                let alpha = Double(source.bytes[i * 4 + 3]) / 255
                                if alpha > 0 {
                                    r += Double(source.bytes[i * 4]) * alpha
                                    g += Double(source.bytes[i * 4 + 1]) * alpha
                                    b += Double(source.bytes[i * 4 + 2]) * alpha
                                    a += alpha
                                    inside += 1
                                }
                            }
                        }
                        xx += stepX
                    }
                    yy += stepY
                }
                guard all > 0, a > 0 else { continue }
                let coverage = inside / all
                if removeBackground {
                    // an LED is on when the picture covers a fair part of its patch
                    guard coverage >= 0.34 else { continue }
                    out.pixels[ty * width + tx] = RGBA(UInt8(r / a), UInt8(g / a), UInt8(b / a))
                } else {
                    // on black, as the LEDs will show it
                    out.pixels[ty * width + tx] = RGBA(UInt8(r / all), UInt8(g / all), UInt8(b / all))
                }
                lit[ty * width + tx] = true
            }
        }

        // 4. Sharpen, then contrast and color strength.
        if o.sharpen > 0.01 { out = sharpened(out, lit: lit, amount: o.sharpen) }
        if o.contrast > 0.01 || o.saturation > 0.01 {
            for i in out.pixels.indices where lit[i] { out.pixels[i] = adjusted(out.pixels[i], contrast: o.contrast, saturation: o.saturation) }
        }

        // 5. Switch off what is too dark to be seen as a color.
        if removeBackground {
            let cut = max(0.02, o.threshold * 0.6)
            for i in out.pixels.indices where lit[i] {
                let p = out.pixels[i]
                if Double(max(p.r, max(p.g, p.b))) / 255 < cut { lit[i] = false }
            }
        }

        return (out, lit)
    }

    /// Step 7 (after the color limit): the background as asked.
    private static func finished(_ buffer: PixelBuffer, lit: [Bool], background: ConversionOptions.Background) -> PixelBuffer {
        var out = buffer
        for i in out.pixels.indices {
            if lit[i] {
                out.pixels[i].a = 255
            } else {
                out.pixels[i] = background == .transparent ? .clear : .black
            }
        }
        return out
    }

    /// Marks the pixels that belong to the background: everything reachable from the picture's edges through
    /// pixels close to the edge color, plus everything transparent. Flooding from the edges keeps same-colored
    /// details inside the subject (the white of an eye on a white page).
    static func backgroundMask(_ source: SourceBitmap, tolerance: Double) -> [Bool] {
        let w = source.width, h = source.height
        var mask = [Bool](repeating: false, count: w * h)
        guard w > 0, h > 0 else { return mask }
        let bytes = source.bytes

        // The background color: the most common color on the border, in coarse steps.
        var counts: [Int: (n: Int, r: Int, g: Int, b: Int)] = [:]
        var transparentBorder = 0, border = 0
        func visit(_ x: Int, _ y: Int) {
            let i = (y * w + x) * 4
            border += 1
            if bytes[i + 3] < 128 { transparentBorder += 1; return }
            let key = (Int(bytes[i]) >> 4) << 8 | (Int(bytes[i + 1]) >> 4) << 4 | Int(bytes[i + 2]) >> 4
            var e = counts[key] ?? (0, 0, 0, 0)
            e.n += 1; e.r += Int(bytes[i]); e.g += Int(bytes[i + 1]); e.b += Int(bytes[i + 2])
            counts[key] = e
        }
        for x in 0..<w { visit(x, 0); if h > 1 { visit(x, h - 1) } }
        if h > 2 { for y in 1..<(h - 1) { visit(0, y); if w > 1 { visit(w - 1, y) } } }

        var transparent = 0
        for i in 0..<(w * h) where bytes[i * 4 + 3] < 128 { mask[i] = true; transparent += 1 }
        // A picture that already has a cut-out background: the transparent part is the background, nothing else.
        if transparent * 50 >= w * h { return mask }
        guard let top = counts.values.max(by: { $0.n < $1.n }), top.n * 4 >= border - transparentBorder, top.n > 0 else {
            // No single border color (a photo): only transparency counts as background.
            return mask
        }
        let br = top.r / top.n, bg = top.g / top.n, bb = top.b / top.n
        // tolerance 0…1 → color distance 12…150 (of 441)
        let limit = 12 + max(0, min(1, tolerance)) * 138
        let limit2 = Int(limit * limit)
        func near(_ i: Int) -> Bool {
            let dr = Int(bytes[i * 4]) - br, dg = Int(bytes[i * 4 + 1]) - bg, db = Int(bytes[i * 4 + 2]) - bb
            return dr * dr + dg * dg + db * db <= limit2
        }
        var stack: [Int] = []
        stack.reserveCapacity(w + h)
        func push(_ x: Int, _ y: Int) {
            let i = y * w + x
            if !mask[i], near(i) { mask[i] = true; stack.append(i) }
        }
        for x in 0..<w { push(x, 0); push(x, h - 1) }
        for y in 0..<h { push(0, y); push(w - 1, y) }
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            if x > 0 { push(x - 1, y) }
            if x < w - 1 { push(x + 1, y) }
            if y > 0 { push(x, y - 1) }
            if y < h - 1 { push(x, y + 1) }
        }
        return mask
    }

    private static func sharpened(_ buffer: PixelBuffer, lit: [Bool], amount: Double) -> PixelBuffer {
        var out = buffer
        let w = buffer.width, h = buffer.height
        let k = amount * 1.2
        for y in 0..<h {
            for x in 0..<w where lit[y * w + x] {
                var r = 0.0, g = 0.0, b = 0.0, n = 0.0
                for dy in -1...1 {
                    for dx in -1...1 {
                        let xx = x + dx, yy = y + dy
                        guard xx >= 0, yy >= 0, xx < w, yy < h else { continue }
                        // unlit neighbours count as black
                        let p = lit[yy * w + xx] ? buffer.pixels[yy * w + xx] : RGBA.black
                        r += Double(p.r); g += Double(p.g); b += Double(p.b); n += 1
                    }
                }
                let p = buffer.pixels[y * w + x]
                func ch(_ v: UInt8, _ blur: Double) -> UInt8 { UInt8(max(0, min(255, Double(v) + (Double(v) - blur) * k))) }
                out.pixels[y * w + x] = RGBA(ch(p.r, r / n), ch(p.g, g / n), ch(p.b, b / n), p.a)
            }
        }
        return out
    }

    private static func adjusted(_ p: RGBA, contrast: Double, saturation: Double) -> RGBA {
        var r = Double(p.r) / 255, g = Double(p.g) / 255, b = Double(p.b) / 255
        if saturation > 0 {
            let gray = 0.299 * r + 0.587 * g + 0.114 * b
            let s = 1 + saturation * 1.5
            r = gray + (r - gray) * s; g = gray + (g - gray) * s; b = gray + (b - gray) * s
        }
        if contrast > 0 {
            let c = 1 + contrast * 1.5
            r = (r - 0.5) * c + 0.5; g = (g - 0.5) * c + 0.5; b = (b - 0.5) * c + 0.5
        }
        func byte(_ v: Double) -> UInt8 { UInt8(max(0, min(1, v)) * 255) }
        return RGBA(byte(r), byte(g), byte(b), p.a)
    }

    /// Reduces the lit pixels to at most `colors` colors.
    private static func limited(_ buffer: PixelBuffer, lit: [Bool], colors: Int) -> PixelBuffer {
        let indices = buffer.pixels.indices.filter { lit[$0] }
        guard !indices.isEmpty else { return buffer }
        var strip = PixelBuffer(width: indices.count, height: 1)
        for (n, i) in indices.enumerated() { strip.pixels[n] = RGBA(buffer.pixels[i].r, buffer.pixels[i].g, buffer.pixels[i].b) }
        let (palette, map) = strip.quantized(limit: max(1, colors))
        var out = buffer
        for (n, i) in indices.enumerated() { out.pixels[i] = palette[map[n]] }
        return out
    }
}

nonisolated extension PixelBuffer {
    /// The number of different lit colors.
    var colorCount: Int {
        Set(pixels.filter { $0.a > 0 && ($0.r > 8 || $0.g > 8 || $0.b > 8) }.map { RGBA($0.r, $0.g, $0.b) }).count
    }

    /// The picture placed in the middle of a canvas of another size, cropped when it is bigger.
    func centered(width: Int, height: Int, fill: RGBA = .clear) -> PixelBuffer {
        var out = PixelBuffer(width: width, height: height, fill: fill)
        out.blit(self, x: (width - self.width) / 2, y: (height - self.height) / 2)
        return out
    }
}
