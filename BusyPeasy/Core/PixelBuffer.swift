import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One LED: 8-bit RGB plus alpha (alpha is used only while composing layers).
nonisolated struct RGBA: Hashable, Sendable, Codable {
    var r: UInt8
    var g: UInt8
    var b: UInt8
    var a: UInt8

    init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    static let clear = RGBA(0, 0, 0, 0)
    static let black = RGBA(0, 0, 0)
    static let white = RGBA(255, 255, 255)

    /// "#RGB", "#RRGGBB", "#RRGGBBAA" or a name ("red", "orange"…). Nil for anything else.
    init?(hex text: String) {
        let s = text.trimmingCharacters(in: .whitespaces).lowercased()
        if let named = RGBA.named[s] { self = named; return }
        var h = s.hasPrefix("#") ? String(s.dropFirst()) : s
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return nil }
        if h.count == 6 {
            self.init(UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255))
        } else {
            self.init(UInt8(v >> 24 & 255), UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255))
        }
    }

    static let named: [String: RGBA] = [
        "white": RGBA(255, 255, 255), "black": RGBA(0, 0, 0), "red": RGBA(255, 59, 48), "orange": RGBA(255, 149, 0),
        "yellow": RGBA(255, 214, 10), "green": RGBA(52, 199, 89), "mint": RGBA(0, 220, 190), "cyan": RGBA(50, 200, 255),
        "blue": RGBA(10, 132, 255), "indigo": RGBA(94, 92, 230), "purple": RGBA(191, 90, 242), "pink": RGBA(255, 55, 95),
        "gray": RGBA(142, 142, 147), "grey": RGBA(142, 142, 147), "dim": RGBA(70, 70, 75), "amber": RGBA(255, 176, 0),
        "clear": .clear,
    ]

    /// "#RRGGBB".
    var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
    /// "#RRGGBBAA", the form the BUSY Bar API wants.
    var hex8: String { String(format: "#%02X%02X%02X%02X", r, g, b, a) }

    func scaled(_ f: Double) -> RGBA {
        let k = max(0, min(1, f))
        return RGBA(UInt8(Double(r) * k), UInt8(Double(g) * k), UInt8(Double(b) * k), a)
    }

    func withAlpha(_ alpha: Double) -> RGBA {
        RGBA(r, g, b, UInt8(max(0, min(1, alpha)) * 255))
    }

    func mixed(with other: RGBA, _ t: Double) -> RGBA {
        let k = max(0, min(1, t))
        func mix(_ x: UInt8, _ y: UInt8) -> UInt8 { UInt8(Double(x) + (Double(y) - Double(x)) * k) }
        return RGBA(mix(r, other.r), mix(g, other.g), mix(b, other.b), mix(a, other.a))
    }

    /// h, s, v in 0…1.
    static func hsv(_ h: Double, _ s: Double, _ v: Double) -> RGBA {
        let hh = (h - floor(h)) * 6
        let i = Int(hh)
        let f = hh - Double(i)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        let (r, g, b): (Double, Double, Double)
        switch i % 6 {
        case 0: (r, g, b) = (v, t, p)
        case 1: (r, g, b) = (q, v, p)
        case 2: (r, g, b) = (p, v, t)
        case 3: (r, g, b) = (p, q, v)
        case 4: (r, g, b) = (t, p, v)
        default: (r, g, b) = (v, p, q)
        }
        return RGBA(UInt8(r * 255), UInt8(g * 255), UInt8(b * 255))
    }

    /// Green → yellow → red for 0…1.
    static func ramp(_ t: Double) -> RGBA {
        let k = max(0, min(1, t))
        return hsv((1 - k) * 0.33, 1, 1)
    }

    var luminance: Double { (0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)) / 255 }
}

/// A small RGBA bitmap. The front screen of the BUSY Bar is 72×16 of these.
nonisolated struct PixelBuffer: Sendable, Equatable, Hashable {
    let width: Int
    let height: Int
    var pixels: [RGBA]

    init(width: Int, height: Int, fill: RGBA = .clear) {
        self.width = max(0, width)
        self.height = max(0, height)
        pixels = Array(repeating: fill, count: self.width * self.height)
    }

    subscript(x: Int, y: Int) -> RGBA {
        get { x >= 0 && y >= 0 && x < width && y < height ? pixels[y * width + x] : .clear }
        set { if x >= 0 && y >= 0 && x < width && y < height { pixels[y * width + x] = newValue } }
    }

    /// Draws one pixel with alpha blending.
    mutating func plot(_ x: Int, _ y: Int, _ c: RGBA) {
        guard x >= 0, y >= 0, x < width, y < height, c.a > 0 else { return }
        let i = y * width + x
        if c.a == 255 { pixels[i] = c; return }
        let d = pixels[i]
        let a = Double(c.a) / 255
        let da = Double(d.a) / 255
        let outA = a + da * (1 - a)
        func ch(_ s: UInt8, _ t: UInt8) -> UInt8 {
            guard outA > 0 else { return 0 }
            return UInt8(min(255, (Double(s) * a + Double(t) * da * (1 - a)) / outA))
        }
        pixels[i] = RGBA(ch(c.r, d.r), ch(c.g, d.g), ch(c.b, d.b), UInt8(outA * 255))
    }

    mutating func fill(_ c: RGBA) {
        for i in pixels.indices { pixels[i] = c }
    }

    mutating func fillRect(x: Int, y: Int, w: Int, h: Int, _ c: RGBA) {
        guard w > 0, h > 0 else { return }
        for yy in max(0, y)..<min(height, y + h) where yy >= 0 {
            for xx in max(0, x)..<min(width, x + w) { plot(xx, yy, c) }
        }
    }

    mutating func strokeRect(x: Int, y: Int, w: Int, h: Int, _ c: RGBA) {
        guard w > 0, h > 0 else { return }
        for xx in x..<(x + w) { plot(xx, y, c); plot(xx, y + h - 1, c) }
        guard h > 2 else { return }
        for yy in (y + 1)..<(y + h - 1) { plot(x, yy, c); plot(x + w - 1, yy, c) }
    }

    /// Filled rectangle with cut corners (radius 1) or rounded corners (radius 2+).
    mutating func fillRoundRect(x: Int, y: Int, w: Int, h: Int, radius: Int, _ c: RGBA) {
        guard w > 0, h > 0 else { return }
        let r = max(0, min(radius, min(w, h) / 2))
        for yy in 0..<h {
            for xx in 0..<w {
                let dx = xx < r ? r - xx : (xx >= w - r ? xx - (w - r - 1) : 0)
                let dy = yy < r ? r - yy : (yy >= h - r ? yy - (h - r - 1) : 0)
                if dx > 0, dy > 0, dx * dx + dy * dy > r * r + r / 2 { continue }
                plot(x + xx, y + yy, c)
            }
        }
    }

    mutating func line(x0: Int, y0: Int, x1: Int, y1: Int, _ c: RGBA) {
        var x = x0, y = y0
        let dx = abs(x1 - x0), dy = -abs(y1 - y0)
        let sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1
        var err = dx + dy
        while true {
            plot(x, y, c)
            if x == x1 && y == y1 { break }
            let e2 = 2 * err
            if e2 >= dy { err += dy; x += sx }
            if e2 <= dx { err += dx; y += sy }
        }
    }

    /// Copies `src` on top. `tint` recolors opaque pixels and keeps their alpha (for one-color icons).
    mutating func blit(_ src: PixelBuffer, x: Int, y: Int, tint: RGBA? = nil, opacity: Double = 1) {
        for sy in 0..<src.height {
            for sx in 0..<src.width {
                var c = src.pixels[sy * src.width + sx]
                guard c.a > 0 else { continue }
                if let tint { c = RGBA(tint.r, tint.g, tint.b, c.a) }
                if opacity < 1 { c.a = UInt8(Double(c.a) * max(0, opacity)) }
                plot(x + sx, y + sy, c)
            }
        }
    }

    /// The same picture on black, fully opaque: what the LEDs actually show.
    func flattened(on background: RGBA = .black) -> PixelBuffer {
        var out = PixelBuffer(width: width, height: height, fill: background)
        out.blit(self, x: 0, y: 0)
        for i in out.pixels.indices { out.pixels[i].a = 255 }
        return out
    }

    var isBlank: Bool { !pixels.contains { $0.a > 0 && ($0.r > 8 || $0.g > 8 || $0.b > 8) } }

    // MARK: Images

    func cgImage(scale: Int = 1) -> CGImage? {
        let s = max(1, scale)
        let w = width * s, h = height * s
        guard w > 0, h > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let c = pixels[(y / s) * width + (x / s)]
                let i = (y * w + x) * 4
                // premultiplied
                let a = Double(c.a) / 255
                bytes[i] = UInt8(Double(c.r) * a); bytes[i + 1] = UInt8(Double(c.g) * a)
                bytes[i + 2] = UInt8(Double(c.b) * a); bytes[i + 3] = c.a
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)
        return provider.flatMap {
            CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }

    func pngData(scale: Int = 1) -> Data? {
        guard let image = cgImage(scale: scale) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Scales any picture into a `width`×`height` bitmap. `fit` keeps the whole picture (letterbox), otherwise it fills and crops.
    static func from(cgImage image: CGImage, width: Int, height: Int, fit: Bool = false, smooth: Bool = true) -> PixelBuffer {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let ok: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = smooth ? .high : .none
            let iw = CGFloat(image.width), ih = CGFloat(image.height)
            let sx = CGFloat(width) / iw, sy = CGFloat(height) / ih
            let s = fit ? min(sx, sy) : max(sx, sy)
            let dw = iw * s, dh = ih * s
            ctx.draw(image, in: CGRect(x: (CGFloat(width) - dw) / 2, y: (CGFloat(height) - dh) / 2, width: dw, height: dh))
            return true
        }
        var out = PixelBuffer(width: width, height: height)
        guard ok else { return out }
        for i in 0..<(width * height) {
            let a = bytes[i * 4 + 3]
            guard a > 0 else { continue }
            let k = 255.0 / Double(a)
            out.pixels[i] = RGBA(UInt8(min(255, Double(bytes[i * 4]) * k)), UInt8(min(255, Double(bytes[i * 4 + 1]) * k)),
                                 UInt8(min(255, Double(bytes[i * 4 + 2]) * k)), a)
        }
        return out
    }

    static func from(imageData data: Data, width: Int, height: Int, fit: Bool = false, smooth: Bool = true) -> PixelBuffer? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return from(cgImage: image, width: width, height: height, fit: fit, smooth: smooth)
    }

    /// Reads a picture at its own size (for small stored bitmaps).
    static func from(imageData data: Data) -> PixelBuffer? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return from(cgImage: image, width: image.width, height: image.height, fit: false, smooth: false)
    }

    // MARK: Device formats

    /// Reduces the picture to at most `limit` colors (median cut). Alpha is dropped: the result is on black.
    func quantized(limit: Int = 32) -> (palette: [RGBA], indices: [Int]) {
        let flat = flattened().pixels
        var unique: [RGBA: Int] = [:]
        for p in flat { unique[p, default: 0] += 1 }
        if unique.count <= limit {
            let palette = Array(unique.keys).sorted { $0.hex < $1.hex }
            let lookup = Dictionary(uniqueKeysWithValues: palette.enumerated().map { ($1, $0) })
            return (palette, flat.map { lookup[$0]! })
        }
        // median cut over the unique colors, weighted by how often they appear
        var boxes: [[(RGBA, Int)]] = [unique.map { ($0.key, $0.value) }]
        while boxes.count < limit {
            guard let i = boxes.indices.filter({ boxes[$0].count > 1 }).max(by: { Self.spread(boxes[$0]).1 < Self.spread(boxes[$1]).1 }) else { break }
            let box = boxes.remove(at: i)
            let channel = Self.spread(box).0
            let sorted = box.sorted { Self.value($0.0, channel) < Self.value($1.0, channel) }
            let total = sorted.reduce(0) { $0 + $1.1 }
            var acc = 0, cut = 1
            for (n, item) in sorted.enumerated() {
                acc += item.1
                if acc >= total / 2 { cut = max(1, min(sorted.count - 1, n + 1)); break }
            }
            boxes.append(Array(sorted[..<cut]))
            boxes.append(Array(sorted[cut...]))
        }
        let palette: [RGBA] = boxes.map { box in
            let total = Double(box.reduce(0) { $0 + $1.1 })
            let r = box.reduce(0.0) { $0 + Double($1.0.r) * Double($1.1) } / total
            let g = box.reduce(0.0) { $0 + Double($1.0.g) * Double($1.1) } / total
            let b = box.reduce(0.0) { $0 + Double($1.0.b) * Double($1.1) } / total
            return RGBA(UInt8(r), UInt8(g), UInt8(b))
        }
        var cache: [RGBA: Int] = [:]
        let indices: [Int] = flat.map { p in
            if let hit = cache[p] { return hit }
            var best = 0, bestD = Int.max
            for (n, q) in palette.enumerated() {
                let dr = Int(p.r) - Int(q.r), dg = Int(p.g) - Int(q.g), db = Int(p.b) - Int(q.b)
                let d = dr * dr + dg * dg + db * db
                if d < bestD { bestD = d; best = n }
            }
            cache[p] = best
            return best
        }
        return (palette, indices)
    }

    private static func value(_ c: RGBA, _ channel: Int) -> UInt8 { channel == 0 ? c.r : (channel == 1 ? c.g : c.b) }

    private static func spread(_ box: [(RGBA, Int)]) -> (Int, Int) {
        var best = (0, -1)
        for ch in 0..<3 {
            let vals = box.map { Int(value($0.0, ch)) }
            let range = (vals.max() ?? 0) - (vals.min() ?? 0)
            if range > best.1 { best = (ch, range) }
        }
        return best
    }

    /// XPM2 text for the BUSY Bar `xpmbitmap` element: at most 32 colors, one character per pixel.
    func xpm2() -> String {
        let (palette, indices) = quantized(limit: 32)
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEF")
        var lines = ["! XPM2", "\(width) \(height) \(max(1, palette.count)) 1"]
        if palette.isEmpty { lines.append("a c #000000") }
        for (i, c) in palette.enumerated() { lines.append("\(chars[i]) c \(c.hex)") }
        for y in 0..<height {
            lines.append(String((0..<width).map { chars[indices[y * width + $0]] }))
        }
        return lines.joined(separator: "\n")
    }
}
