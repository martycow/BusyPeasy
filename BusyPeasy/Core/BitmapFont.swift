import Foundation

/// The pixel fonts a widget can use. All are fixed-width and include Cyrillic.
nonisolated enum FontID: String, Codable, CaseIterable, Sendable, Identifiable {
    case tiny      // 4×6
    case small     // 5×7
    case medium    // 5×8
    case normal    // 6×10
    case bold      // 6×13 bold
    case large     // 7×13 bold
    case huge      // 9×15 bold

    var id: String { rawValue }

    var file: String {
        switch self {
        case .tiny: "4x6"
        case .small: "5x7"
        case .medium: "5x8"
        case .normal: "6x10"
        case .bold: "6x13B"
        case .large: "7x13B"
        case .huge: "9x15B"
        }
    }

    var title: String {
        switch self {
        case .tiny: L("Крошечный 4×6")
        case .small: L("Мелкий 5×7")
        case .medium: L("Средний 5×8")
        case .normal: L("Обычный 6×10")
        case .bold: L("Жирный 6×13")
        case .large: L("Крупный 7×13")
        case .huge: L("Огромный 9×15")
        }
    }
}

/// A fixed-width bitmap font read from a BDF file.
nonisolated final class BitmapFont: Sendable {
    struct Glyph: Sendable {
        let width: Int
        let height: Int
        let xOffset: Int
        let yOffset: Int      // from the baseline, up
        let advance: Int
        let rows: [UInt32]    // one bit per pixel, the leftmost pixel is the highest of `width` bits
    }

    let ascent: Int
    let descent: Int
    let cellWidth: Int
    private let glyphs: [UInt32: Glyph]

    /// Height of the box that holds capital letters and digits, without the empty rows fonts keep for accents.
    let capHeight: Int

    var lineHeight: Int { ascent + descent }

    init?(bdf text: String) {
        var ascent = 0, descent = 0, cell = 0
        var glyphs: [UInt32: Glyph] = [:]
        var code: UInt32?
        var bbx = (0, 0, 0, 0)
        var advance = 0
        var rows: [UInt32] = []
        var inBitmap = false
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if inBitmap {
                if line == "ENDCHAR" {
                    if let code {
                        glyphs[code] = Glyph(width: bbx.0, height: bbx.1, xOffset: bbx.2, yOffset: bbx.3, advance: advance, rows: rows)
                    }
                    inBitmap = false
                    code = nil
                    rows = []
                } else if let v = UInt32(line, radix: 16) {
                    // rows are padded to whole bytes on the right
                    let bits = line.count * 4
                    rows.append(bbx.0 > 0 && bits >= bbx.0 ? v >> UInt32(bits - bbx.0) : v)
                }
                continue
            }
            let parts = line.split(separator: " ")
            guard let key = parts.first else { continue }
            switch key {
            case "FONT_ASCENT": ascent = Int(parts.last ?? "") ?? 0
            case "FONT_DESCENT": descent = Int(parts.last ?? "") ?? 0
            case "FONTBOUNDINGBOX": cell = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
            case "ENCODING": code = parts.count > 1 ? UInt32(parts[1]) : nil
            case "DWIDTH": advance = parts.count > 1 ? Int(parts[1]) ?? cell : cell
            case "BBX":
                if parts.count >= 5 {
                    bbx = (Int(parts[1]) ?? 0, Int(parts[2]) ?? 0, Int(parts[3]) ?? 0, Int(parts[4]) ?? 0)
                }
            case "BITMAP": inBitmap = true
            default: break
            }
        }
        guard !glyphs.isEmpty, ascent > 0 else { return nil }
        self.ascent = ascent
        self.descent = descent
        self.cellWidth = cell
        self.glyphs = glyphs
        // measure a capital "H"
        if let h = glyphs[72] {
            let used = h.rows.filter { $0 != 0 }.count
            capHeight = used > 0 ? used : ascent
        } else {
            capHeight = ascent
        }
    }

    private func glyph(_ scalar: Unicode.Scalar) -> Glyph? {
        glyphs[scalar.value] ?? glyphs[BitmapFont.fallback[scalar.value] ?? 63]
    }

    /// Characters the fonts lack, mapped to a close one.
    private static let fallback: [UInt32: UInt32] = [
        0x2014: 45, 0x2013: 45, 0x2012: 45, 0x2018: 39, 0x2019: 39, 0x201C: 34, 0x201D: 34, 0x00AB: 34, 0x00BB: 34,
        0x2026: 46, 0x00A0: 32, 0x202F: 32, 0x2009: 32, 0x0401: 0x0415, 0x0451: 0x0435,
    ]

    func width(of text: String, spacing: Int = 0) -> Int {
        var w = 0
        for scalar in text.unicodeScalars { w += (glyph(scalar)?.advance ?? cellWidth) + spacing }
        return max(0, w - spacing)
    }

    /// Draws `text` with its top-left corner at (x, y), where y is the top of the capital letters.
    @discardableResult
    func draw(_ text: String, into buffer: inout PixelBuffer, x: Int, y: Int, color: RGBA, spacing: Int = 0, clip: ClosedRange<Int>? = nil) -> Int {
        var pen = x
        // top of the cell so that capitals start at y
        let baseline = y + capHeight
        for scalar in text.unicodeScalars {
            guard let g = glyph(scalar) else { pen += cellWidth + spacing; continue }
            let top = baseline - g.yOffset - g.height
            for (ry, row) in g.rows.enumerated() where row != 0 {
                for cx in 0..<g.width where row & (1 << UInt32(g.width - 1 - cx)) != 0 {
                    let px = pen + g.xOffset + cx
                    if let clip, !clip.contains(px) { continue }
                    buffer.plot(px, top + ry, color)
                }
            }
            pen += g.advance + spacing
        }
        return pen - x
    }
}

nonisolated enum Fonts {
    private static let cache = FontCache()

    static func font(_ id: FontID) -> BitmapFont {
        cache.font(id)
    }

    /// Where the BDF files live: the app bundle, or `BUSYPEASY_FONTS` for command-line tests.
    static func url(_ id: FontID) -> URL? {
        if let dir = ProcessInfo.processInfo.environment["BUSYPEASY_FONTS"] {
            return URL(fileURLWithPath: dir).appendingPathComponent(id.file + ".bdf")
        }
        return Bundle.main.url(forResource: id.file, withExtension: "bdf", subdirectory: "Fonts")
            ?? Bundle.main.url(forResource: id.file, withExtension: "bdf")
    }
}

private nonisolated final class FontCache: @unchecked Sendable {
    private let lock = NSLock()
    private var fonts: [FontID: BitmapFont] = [:]

    func font(_ id: FontID) -> BitmapFont {
        lock.lock()
        defer { lock.unlock() }
        if let hit = fonts[id] { return hit }
        var loaded: BitmapFont?
        if let url = Fonts.url(id), let data = try? Data(contentsOf: url) {
            loaded = BitmapFont(bdf: String(decoding: data, as: UTF8.self))
        }
        // A font that fails to load must not crash drawing: fall back to an empty one-glyph font.
        let font = loaded ?? BitmapFont(bdf: "FONT_ASCENT 6\nFONT_DESCENT 1\nFONTBOUNDINGBOX 5 7 0 -1\nSTARTCHAR q\nENCODING 63\nDWIDTH 5 0\nBBX 5 7 0 -1\nBITMAP\n70\n88\n10\n20\n20\n00\n20\nENDCHAR")!
        fonts[id] = font
        return font
    }
}
