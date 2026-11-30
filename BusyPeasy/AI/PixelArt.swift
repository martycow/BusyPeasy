import Foundation

/// The picture sizes the studio makes: the three widget sizes of the 72×16 screen and three icon sizes.
nonisolated enum PixelTarget: String, Codable, CaseIterable, Sendable, Identifiable {
    case full, half, third, icon8, icon12, icon16

    var id: String { rawValue }

    var width: Int {
        switch self {
        case .full: 72
        case .half: 36
        case .third: 24
        case .icon8: 8
        case .icon12: 12
        case .icon16: 16
        }
    }

    var height: Int {
        switch self {
        case .full, .half, .third, .icon16: 16
        case .icon8: 8
        case .icon12: 12
        }
    }

    var isIcon: Bool { self == .icon8 || self == .icon12 || self == .icon16 }

    var title: String {
        switch self {
        case .full: L("Весь экран 72×16")
        case .half: L("Половина 36×16")
        case .third: L("Треть 24×16")
        case .icon8: L("Значок 8×8")
        case .icon12: L("Значок 12×12")
        case .icon16: L("Значок 16×16")
        }
    }

    /// The widget size with the same pixels, for the three screen sizes.
    var widgetSize: WidgetSize? {
        switch self {
        case .full: .full
        case .half: .half
        case .third: .third
        default: nil
        }
    }

    init(_ size: WidgetSize) {
        switch size {
        case .full: self = .full
        case .half: self = .half
        case .third: self = .third
        }
    }
}

/// How a picture is made.
nonisolated enum PictureMethod: String, Codable, CaseIterable, Sendable, Identifiable {
    /// The provider's image endpoint draws a big picture; the app turns it into LED pixels.
    case imageModel
    /// A text model writes the picture as a palette and rows of characters.
    case pixels

    var id: String { rawValue }

    var title: String {
        switch self {
        case .imageModel: L("Модель для картинок")
        case .pixels: L("По точкам")
        }
    }

    static func preferred(for provider: AIProviderID, target: PixelTarget) -> PictureMethod {
        provider.makesImages && !target.isIcon ? .imageModel : .pixels
    }
}

// MARK: - Prompts

nonisolated enum PixelPrompt {
    static let system = "You are a pixel artist who draws for a tiny RGB LED matrix. You answer with one JSON object and nothing else."

    /// Asks a text model for the picture as data: a palette plus rows of characters (the idea of `PixelIcon`).
    static func pixels(_ prompt: String, target: PixelTarget, colors: Int, allowText: Bool) -> String {
        let w = target.width, h = target.height
        let limit = max(1, min(20, colors))
        var lines = [
            "Draw this as pixel art: \(prompt.trimmingCharacters(in: .whitespacesAndNewlines))",
            "",
            "The canvas is exactly \(w) columns wide and \(h) rows high. Every pixel is one LED.",
            "",
            "Answer with one JSON object in this shape, with no other text and no code fence:",
            ##"{"palette": {"a": "#FF3B30", "b": "#FFD60A"}, "rows": ["..aa..", ".abba."]}"##,
            "",
            "Rules:",
            "- \"rows\" has exactly \(h) strings. Each string has exactly \(w) characters. Count them.",
            "- \".\" is an unlit pixel (black). Every other character must be a key of \"palette\".",
            "- Palette keys are single lowercase letters. Use at most \(limit) colors.",
            "- LEDs glow: use bright, saturated colors. Dark shades look like nothing, so do not use them.",
            "- Bold, simple shapes that read from across a room. No gradients, no dithering, no outline around the canvas.",
            target.isIcon ? "- The subject fills the canvas edge to edge and is centered."
                          : "- This is a wide strip: spread the scene across the full width and use the full height.",
            allowText ? "- Letters and digits are allowed where the description asks for them; make them at least 5 pixels high."
                      : "- No letters, digits or words unless the description asks for them.",
        ]
        if target == .icon8 {
            lines += ["", "Example for a heart on an 8×8 canvas:",
                      ##"{"palette": {"r": "#FF3B30", "p": "#FF8A80"}, "rows": [".rr..rr.", "rprrrrrr", "rprrrrrr", "rrrrrrrr", ".rrrrrr.", "..rrrr..", "...rr...", "........"]}"##]
        }
        return lines.joined(separator: "\n")
    }

    /// The follow-up when the first answer could not be used.
    static func retry(problems: [String], target: PixelTarget) -> String {
        "That answer cannot be used:\n" + problems.map { "- " + $0 }.joined(separator: "\n")
            + "\n\nSend the whole picture again as one JSON object: exactly \(target.height) rows of exactly \(target.width) characters, and a palette entry for every character except \".\"."
    }

    /// Wraps the user's description for an image model, so the result survives being shrunk to a few hundred LEDs.
    static func image(_ prompt: String, target: PixelTarget, plan: ImagePlan, colors: Int, allowText: Bool) -> String {
        var parts = [
            "\(prompt.trimmingCharacters(in: .whitespacesAndNewlines)).",
            "Style: chunky low-resolution pixel art for a tiny \(target.width)×\(target.height) RGB LED matrix sign. Bold, simple, blocky shapes with thick strokes, like an 8-bit game sprite seen from far away.",
            "Colors: at most \(max(2, colors)) flat, bright, saturated colors on a pure black (#000000) background. High contrast. No gradients, no shading, no glow, no texture, no fine detail.",
            plan.composition,
            "Do not draw the LED panel, a device, a frame or a border: only the artwork itself on black.",
        ]
        parts.append(allowText ? "Text only where the description asks for it, in very large blocky letters."
                               : "No text, letters, digits, captions or watermarks.")
        return parts.joined(separator: " ")
    }
}

/// Which picture size to ask an image model for, and how to tell it to compose the picture so the crop works.
nonisolated struct ImagePlan: Equatable, Sendable {
    /// "WIDTHxHEIGHT" for the request.
    var size: String
    /// A standard size every image model takes, used when `size` is refused.
    var fallback: String
    /// Sentence about composition for the prompt.
    var composition: String

    /// The API cannot make a 72×16 (9:2) picture: the widest it allows is 3:1, and older models only 3:2.
    /// So the picture is asked for as wide as allowed, the prompt keeps the subject in a central band of the
    /// right shape, and the conversion ("fill") crops that band out.
    ///
    /// Sizes: https://developers.openai.com/api/reference/resources/images ("Create image", `size`):
    /// any WIDTHxHEIGHT with both sides divisible by 16 and a ratio from 1:3 to 3:1 for gpt-image-2 and later;
    /// 1024x1024, 1536x1024, 1024x1536 for every GPT image model.
    static func plan(for target: PixelTarget, model: String) -> ImagePlan {
        let flexible = acceptsAnySize(model)
        switch target {
        case .full:
            let wide = "1536x512"
            return ImagePlan(size: flexible ? wide : "1536x1024", fallback: "1536x1024",
                             composition: band(target, in: flexible ? wide : "1536x1024"))
        case .half:
            let wide = "1536x688"
            return ImagePlan(size: flexible ? wide : "1536x1024", fallback: "1536x1024",
                             composition: band(target, in: flexible ? wide : "1536x1024"))
        case .third:
            return ImagePlan(size: "1536x1024", fallback: "1536x1024", composition: band(target, in: "1536x1024"))
        case .icon8, .icon12, .icon16:
            return ImagePlan(size: "1024x1024", fallback: "1024x1024",
                             composition: "Composition: one single centered subject that fills the square almost edge to edge, on black.")
        }
    }

    /// The same plan with the standard size, for a second try after the first size was refused.
    func usingFallback(for target: PixelTarget) -> ImagePlan {
        ImagePlan(size: fallback, fallback: fallback, composition: target.isIcon ? composition : Self.band(target, in: fallback))
    }

    static func acceptsAnySize(_ model: String) -> Bool {
        let m = model.lowercased()
        return m.hasPrefix("gpt-image-2") || m.hasPrefix("gpt-image-3") || m.hasPrefix("chatgpt-image")
    }

    /// Part of the picture's height that is left after cropping it to the target's shape (1 = nothing is cropped).
    static func keptHeight(_ target: PixelTarget, in size: String) -> Double {
        let parts = size.lowercased().split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return 1 }
        let band = parts[0] * Double(target.height) / Double(target.width)
        return min(1, band / parts[1])
    }

    private static func band(_ target: PixelTarget, in size: String) -> String {
        let kept = keptHeight(target, in: size)
        if kept > 0.9 {
            return "Composition: a wide horizontal scene that uses the whole picture, with the subject large and centered."
        }
        let percent = Int((kept * 100).rounded())
        let margin = (100 - percent) / 2
        return "Composition: an extremely wide panoramic strip. Only the central horizontal band will be kept — the middle \(percent)% of the picture's height; the top \(margin)% and the bottom \(margin)% are cropped away. Put the whole subject inside that band, large enough to fill the band's height, and spread it across the full width. Keep the areas above and below the band plain black."
    }
}

// MARK: - Parsing a pixel answer

/// A text model's picture, parsed and fitted to the target size.
nonisolated struct PixelAnswer: Equatable, Sendable {
    var buffer: PixelBuffer
    /// Things that were repaired on the way (rows padded, extra rows dropped…), in Russian for the user.
    var notes: [String] = []
}

/// The answer could not be used. `problems` are in English: they go back to the model for a second try.
nonisolated struct PixelParseError: Error, Equatable, Sendable {
    var problems: [String]
}

/// Reads a picture written as a palette plus rows of characters, forgiving the usual mistakes of language models:
/// code fences, prose around the JSON, `<think>` blocks, broken JSON, rows that are a little too long or short.
nonisolated enum PixelAnswerParser {
    static func parse(_ text: String, target: PixelTarget) throws -> PixelAnswer {
        try parse(text, width: target.width, height: target.height)
    }

    static func parse(_ text: String, width: Int, height: Int) throws -> PixelAnswer {
        let cleaned = AnswerText.clean(text)
        var palette: [Character: RGBA] = [:]
        var rows: [String] = []

        var found = false
        for candidate in AnswerText.jsonObjects(in: cleaned) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(candidate.utf8)) as? [String: Any] else { continue }
            let (p, r) = read(object)
            if !r.isEmpty {
                palette = p; rows = r; found = true
                break
            }
        }
        if !found {
            // Not JSON, or broken JSON: read it line by line.
            (palette, rows) = readLoose(cleaned, width: width)
        }
        guard !rows.isEmpty else {
            throw PixelParseError(problems: ["No picture found in the answer. Expected a JSON object with \"palette\" and \"rows\"."])
        }
        return try build(rows: rows, palette: palette, width: width, height: height)
    }

    static let paletteKeys = ["palette", "colors", "legend", "colours"]

    /// Palette and rows from a JSON object, accepting the common variations of key names and shapes.
    static func read(_ object: [String: Any]) -> ([Character: RGBA], [String]) {
        var palette: [Character: RGBA] = [:]
        var indexed: [RGBA] = []
        for key in paletteKeys {
            if let dict = object[key] as? [String: Any] {
                for (k, v) in dict {
                    guard let ch = k.first, k.count == 1, let hex = v as? String, let color = RGBA(hex: hex) else { continue }
                    palette[ch] = color
                }
            } else if let list = object[key] as? [Any] {
                for item in list {
                    if let hex = item as? String, let color = RGBA(hex: hex) {
                        indexed.append(color)
                    } else if let entry = item as? [String: Any] {
                        let k = (entry["char"] ?? entry["key"] ?? entry["symbol"] ?? entry["letter"]) as? String
                        let v = (entry["color"] ?? entry["hex"] ?? entry["value"]) as? String
                        if let ch = k?.first, let v, let color = RGBA(hex: v) { palette[ch] = color }
                    }
                }
            }
        }
        var rows: [String] = []
        for key in ["rows", "pixels", "grid", "data", "image", "lines"] {
            if let list = object[key] as? [String] {
                rows = list
            } else if let text = object[key] as? String {
                rows = text.split(whereSeparator: \.isNewline).map(String.init)
            } else if let grid = object[key] as? [[Any]] {
                // rows as lists: of one-character strings, of palette indices, or of "#RRGGBB"
                let letters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
                var hexKeys: [String: Character] = [:]
                rows = grid.map { row in
                    String(row.map { cell -> Character in
                        if let n = cell as? Int {
                            guard n >= 0, n < indexed.count, n < letters.count else { return "." }
                            let c = indexed[n]
                            if c.r < 10, c.g < 10, c.b < 10 { return "." }
                            palette[letters[n]] = c
                            return letters[n]
                        }
                        guard let s = cell as? String else { return "." }
                        if s.count == 1 { return s.first! }
                        if let color = RGBA(hex: s) {
                            if color.a == 0 || (color.r < 10 && color.g < 10 && color.b < 10) { return "." }
                            if let ch = hexKeys[color.hex] { return ch }
                            guard hexKeys.count < letters.count else { return "." }
                            let ch = letters[hexKeys.count]
                            hexKeys[color.hex] = ch
                            palette[ch] = color
                            return ch
                        }
                        return "."
                    })
                }
            }
            if !rows.isEmpty { break }
        }
        return (palette, rows)
    }

    /// Reads a non-JSON answer: palette lines like `a = #FF0000` or `"a": "#FF0000"`, and the longest run of
    /// lines that look like rows of the picture.
    private static func readLoose(_ text: String, width: Int) -> ([Character: RGBA], [String]) {
        let best = looseRuns(text, width: width).max { $0.count < $1.count } ?? []
        return (loosePalette(text), best)
    }

    /// Every `x: #hex` pair anywhere in the text, quoted or not.
    static func loosePalette(_ text: String) -> [Character: RGBA] {
        var palette: [Character: RGBA] = [:]
        let pattern = #"(?<![A-Za-z0-9#])["']?([A-Za-z0-9@*+%&$])["']?\s*[:=]\s*["']?(#[0-9A-Fa-f]{3,8})\b"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = text as NSString
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let key = ns.substring(with: match.range(at: 1))
                if let ch = key.first, let color = RGBA(hex: ns.substring(with: match.range(at: 2))) { palette[ch] = color }
            }
        }
        return palette
    }

    /// Runs of lines that look like rows of a picture, in the order they are written.
    static func looseRuns(_ text: String, width: Int) -> [[String]] {
        var runs: [[String]] = [], run: [String] = []
        func flush() {
            if !run.isEmpty { runs.append(run) }
            run = []
        }
        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            // rows often come as JSON string elements: "..aa..",
            if line.hasSuffix(",") { line.removeLast() }
            if line.count >= 2, let first = line.first, first == "\"" || first == "'", line.last == first {
                line = String(line.dropFirst().dropLast())
            }
            let looksLikeRow = line.count >= max(3, width / 2) && line.count <= width * 2
                && !line.contains(" ") && !line.contains(":") && !line.contains("=") && !line.contains("{") && !line.contains("[")
            if looksLikeRow { run.append(line) } else { flush() }
        }
        flush()
        return runs
    }

    /// `allowBlank`: a frame of an animation may be empty (something blinks); a still picture may not.
    static func build(rows input: [String], palette: [Character: RGBA], width: Int, height: Int, allowBlank: Bool = false) throws -> PixelAnswer {
        var rows = input.map { Array($0) }
        var notes: [String] = []
        var problems: [String] = []

        // Unusable when the shape is far from what was asked: fixing it would be guessing.
        let slack = max(2, width / 8)
        let wrong = rows.filter { abs($0.count - width) > slack }.count
        if rows.count < Int((Double(height) * 0.75).rounded(.up)) || rows.count > height * 2 {
            problems.append("Expected \(height) rows, got \(rows.count).")
        }
        if wrong * 4 > rows.count {
            let lengths = rows.prefix(16).map { String($0.count) }.joined(separator: ", ")
            problems.append("Every row must have exactly \(width) characters. Row lengths in the answer: \(lengths).")
        }
        if !problems.isEmpty { throw PixelParseError(problems: problems) }

        // Characters: "." and space are empty; palette keys; then the app's icon letters; "#" is white.
        var unknown: [Character: Int] = [:]
        var total = 0
        var colored: [[RGBA]] = rows.map { row in
            row.map { ch -> RGBA in
                if ch == "." || ch == " " || ch == "_" || ch == "0" && palette["0"] == nil { return .clear }
                total += 1
                if let c = palette[ch] { return c }
                if let c = palette[Character(ch.lowercased())] ?? palette[Character(ch.uppercased())] { return c }
                if ch == "#" { return .white }
                if let c = IconLibrary.letters[ch] { return c }
                unknown[ch, default: 0] += 1
                return .clear
            }
        }
        let unknownCount = unknown.values.reduce(0, +)
        if total > 0, unknownCount * 10 > total {
            let list = unknown.keys.sorted().map { "\"\($0)\"" }.joined(separator: ", ")
            throw PixelParseError(problems: ["These characters are used in rows but have no color in \"palette\": \(list)."])
        }
        if unknownCount > 0 { notes.append(String(localized: "Точки без цвета в палитре (\(unknownCount)) оставлены пустыми.")) }

        // Rows of slightly different lengths: pad on the right.
        let longest = colored.map(\.count).max() ?? 0
        if colored.contains(where: { $0.count != longest }) || longest != width {
            notes.append(L("Строки были разной длины — выровнено."))
        }
        for i in colored.indices where colored[i].count < longest {
            colored[i] += Array(repeating: RGBA.clear, count: longest - colored[i].count)
        }
        if colored.count != height { notes.append(String(localized: "Строк было \(colored.count) вместо \(height) — подогнано.")) }
        rows = []

        // Fit the grid into the target: a smaller one is centered, a bigger one is cropped around what is drawn.
        var out = PixelBuffer(width: width, height: height)
        let gw = longest, gh = colored.count
        func origin(_ grid: Int, _ canvas: Int, _ lo: Int, _ hi: Int) -> Int {
            if grid <= canvas { return -((canvas - grid) / 2) }   // negative: the grid starts inside the canvas
            let center = (lo + hi) / 2
            return max(0, min(grid - canvas, center - canvas / 2))
        }
        var minX = gw, maxX = -1, minY = gh, maxY = -1
        for y in 0..<gh { for x in 0..<gw where colored[y][x].a > 0 { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) } }
        guard maxX >= 0 else {
            if allowBlank { return PixelAnswer(buffer: out, notes: notes) }
            throw PixelParseError(problems: ["The picture is empty: every pixel is \".\"."])
        }
        let ox = origin(gw, width, minX, maxX), oy = origin(gh, height, minY, maxY)
        for y in 0..<height {
            for x in 0..<width {
                let sx = x + ox, sy = y + oy
                if sx >= 0, sy >= 0, sy < gh, sx < gw { out[x, y] = colored[sy][sx] }
            }
        }
        if out.isBlank, !allowBlank {
            throw PixelParseError(problems: ["The picture is empty or too dark to see: use bright colors for the lit pixels."])
        }
        return PixelAnswer(buffer: out, notes: notes)
    }
}

/// Helpers for reading what a language model wrote.
nonisolated enum AnswerText {
    /// Drops reasoning blocks (`<think>…</think>`, as local Qwen models write) and code fence markers.
    static func clean(_ text: String) -> String {
        var s = text
        for tag in ["think", "thinking", "reasoning"] {
            while let open = s.range(of: "<\(tag)>", options: .caseInsensitive) {
                if let close = s.range(of: "</\(tag)>", options: .caseInsensitive, range: open.upperBound..<s.endIndex) {
                    s.removeSubrange(open.lowerBound..<close.upperBound)
                } else {
                    // an unclosed block: the model ran out of room while thinking
                    s.removeSubrange(open.lowerBound..<s.endIndex)
                }
            }
            // a closing tag with no opening one: everything before it was reasoning
            if let close = s.range(of: "</\(tag)>", options: .caseInsensitive) { s.removeSubrange(s.startIndex..<close.upperBound) }
        }
        let lines = s.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every top-level `{…}` in the text, biggest first (or in the order they are written). Braces inside strings are skipped.
    static func jsonObjects(in text: String, ordered: Bool = false) -> [String] {
        var out: [String] = []
        let chars = Array(text)
        var depth = 0, start = -1
        var inString = false, escaped = false
        for (i, ch) in chars.enumerated() {
            if inString {
                if escaped { escaped = false } else if ch == "\\" { escaped = true } else if ch == "\"" { inString = false }
                continue
            }
            switch ch {
            case "\"": if depth > 0 { inString = true }
            case "{":
                if depth == 0 { start = i }
                depth += 1
            case "}":
                guard depth > 0 else { continue }
                depth -= 1
                if depth == 0, start >= 0 { out.append(String(chars[start...i])); start = -1 }
            default: break
            }
        }
        return ordered ? out : out.sorted { $0.count > $1.count }
    }
}
