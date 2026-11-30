import AppKit
import Foundation

/// A pixel icon written as rows of characters.
/// "." or space = empty, "#" = the layer color, letters = fixed colors (see `IconLibrary.letters`).
nonisolated struct PixelIcon: Codable, Hashable, Sendable {
    var rows: [String]
    /// Extra or replaced letter colors for this icon: "a": "#FF8800".
    var colors: [String: String]?

    var width: Int { rows.map(\.count).max() ?? 0 }
    var height: Int { rows.count }

    /// True when the icon has only "#" pixels, so the layer color paints all of it.
    var isMono: Bool { !rows.contains { $0.contains { $0 != "#" && $0 != "." && $0 != " " } } }

    func buffer(tint: RGBA) -> PixelBuffer {
        var out = PixelBuffer(width: width, height: height)
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() {
                if ch == "." || ch == " " { continue }
                if ch == "#" { out[x, y] = tint; continue }
                if let hex = colors?[String(ch)], let c = RGBA(hex: hex) { out[x, y] = c; continue }
                if let c = IconLibrary.letters[ch] { out[x, y] = c } else { out[x, y] = tint }
            }
        }
        return out
    }

    init(rows: [String], colors: [String: String]? = nil) {
        self.rows = rows; self.colors = colors
    }

    /// Makes an icon from a bitmap, using letters for up to 20 colors.
    init(buffer: PixelBuffer) {
        let (palette, indices) = buffer.flattened().quantized(limit: 20)
        let chars = Array("ABCDEFGHIJKLMNOPQRST")
        var colors: [String: String] = [:]
        var rows: [String] = []
        for y in 0..<buffer.height {
            var row = ""
            for x in 0..<buffer.width {
                let src = buffer.pixels[y * buffer.width + x]
                if src.a < 40 || (src.r < 10 && src.g < 10 && src.b < 10) { row.append("."); continue }
                let i = indices[y * buffer.width + x]
                let ch = chars[i]
                colors[String(ch)] = palette[i].hex
                row.append(ch)
            }
            rows.append(row)
        }
        self.rows = rows
        self.colors = colors
    }
}

/// Icons by name: built-in pixel icons, the user's own, SF Symbols ("sf:cloud.fill") and saved pictures ("asset:<id>").
final class IconLibrary {
    static let shared = IconLibrary()

    nonisolated static let letters: [Character: RGBA] = [
        "w": RGBA(255, 255, 255), "k": RGBA(1, 1, 1), "r": RGBA(255, 59, 48), "g": RGBA(52, 199, 89), "b": RGBA(10, 132, 255),
        "y": RGBA(255, 214, 10), "o": RGBA(255, 149, 0), "c": RGBA(50, 200, 255), "p": RGBA(255, 55, 95), "v": RGBA(191, 90, 242),
        "e": RGBA(142, 142, 147), "d": RGBA(70, 70, 75), "n": RGBA(160, 100, 50), "m": RGBA(0, 220, 190), "l": RGBA(200, 230, 255),
        "s": RGBA(255, 200, 150), "t": RGBA(30, 90, 40), "u": RGBA(20, 60, 160), "a": RGBA(255, 176, 0),
    ]

    private(set) var builtin: [String: PixelIcon] = [:]
    private(set) var custom: [String: PixelIcon] = [:]
    private var symbolCache: [String: PixelBuffer] = [:]

    private init() {
        builtin = Self.loadBuiltin()
        custom = Self.loadCustom()
    }

    var names: [String] { (Array(builtin.keys) + Array(custom.keys)).sorted() }

    func icon(named name: String) -> PixelIcon? { custom[name] ?? builtin[name] }

    /// The bitmap for an icon name. `size` is the height for SF Symbols.
    func buffer(_ name: String, tint: RGBA, size: Int = 8) -> PixelBuffer? {
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { return nil }
        if n.hasPrefix("sf:") {
            return symbol(String(n.dropFirst(3)), size: size)?.tinted(tint)
        }
        if n.hasPrefix("asset:") {
            return AssetStore.shared.buffer(String(n.dropFirst(6)))
        }
        if let icon = icon(named: n) { return icon.buffer(tint: tint) }
        return nil
    }

    func saveCustom(_ icon: PixelIcon, name: String) {
        custom[name] = icon
        if let data = try? JSONEncoder.pretty.encode(custom) {
            try? data.write(to: Self.customURL, options: .atomic)
        }
    }

    func deleteCustom(_ name: String) {
        custom[name] = nil
        if let data = try? JSONEncoder.pretty.encode(custom) {
            try? data.write(to: Self.customURL, options: .atomic)
        }
    }

    /// An SF Symbol as a one-color bitmap `size` pixels high.
    private func symbol(_ name: String, size: Int) -> PixelBuffer? {
        let key = "\(name)@\(size)"
        if let hit = symbolCache[key] { return hit }
        let config = NSImage.SymbolConfiguration(pointSize: CGFloat(size) * 4, weight: .bold)
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return nil }
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        let w = max(3, min(72, Int((CGFloat(size) * aspect).rounded())))
        var rect = CGRect(origin: .zero, size: image.size)
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let soft = PixelBuffer.from(cgImage: cg, width: w, height: size, fit: true)
        var out = PixelBuffer(width: w, height: size)
        for i in soft.pixels.indices where soft.pixels[i].a > 96 { out.pixels[i] = .white }
        symbolCache[key] = out
        return out
    }

    private static var customURL: URL { Storage.folder.appendingPathComponent("icons.json") }

    private static func loadCustom() -> [String: PixelIcon] {
        guard let data = try? Data(contentsOf: customURL) else { return [:] }
        return (try? JSONDecoder().decode([String: PixelIcon].self, from: data)) ?? [:]
    }

    private static func loadBuiltin() -> [String: PixelIcon] {
        guard let url = Storage.presetURL("icons.json"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: PixelIcon].self, from: data)) ?? [:]
    }
}

nonisolated extension PixelBuffer {
    func tinted(_ c: RGBA) -> PixelBuffer {
        var out = self
        for i in out.pixels.indices where out.pixels[i].a > 0 { out.pixels[i] = RGBA(c.r, c.g, c.b, out.pixels[i].a) }
        return out
    }
}

/// Pictures saved by the user or made by AI, stored as PNG files and addressed by id.
final class AssetStore {
    static let shared = AssetStore()

    private var cache: [String: PixelBuffer] = [:]
    private var animations: [String: PixelAnimation] = [:]
    private(set) var ids: [String] = []

    private init() { reload() }

    static var folder: URL {
        let url = Storage.folder.appendingPathComponent("Assets", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        ids = files.filter { $0.pathExtension == "png" || $0.pathExtension == "gif" }
            .sorted { (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                > (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
            .map { $0.deletingPathExtension().lastPathComponent }
    }

    /// The picture, or the first frame of an animated one.
    func buffer(_ id: String) -> PixelBuffer? {
        if let hit = cache[id] { return hit }
        if let animation = animation(id) { return animation.frames.first }
        let url = Self.folder.appendingPathComponent(id + ".png")
        guard let data = try? Data(contentsOf: url), let buffer = PixelBuffer.from(imageData: data) else { return nil }
        cache[id] = buffer
        return buffer
    }

    /// The picture as it looks `time` seconds in: the right frame of an animated one, the picture itself otherwise.
    func buffer(_ id: String, time: Double) -> PixelBuffer? {
        if let animation = animation(id) { return animation.frame(at: time) }
        return buffer(id)
    }

    /// Nil for still pictures.
    func animation(_ id: String) -> PixelAnimation? {
        if let hit = animations[id] { return hit }
        let url = Self.folder.appendingPathComponent(id + ".gif")
        guard let data = try? Data(contentsOf: url), let animation = PixelAnimation.from(imageData: data) else { return nil }
        animations[id] = animation
        return animation
    }

    func isAnimated(_ id: String) -> Bool { animation(id)?.isAnimated == true }

    /// Saves an animated picture as a GIF and returns its id. One frame is saved as a still picture.
    @discardableResult
    func save(_ animation: PixelAnimation, name: String) -> String {
        guard animation.frames.count > 1 else { return save(animation.frames.first ?? PixelBuffer(width: 1, height: 1), name: name) }
        let id = Self.cleanID(name)
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(id + ".png"))
        if let data = animation.gifData() {
            try? data.write(to: Self.folder.appendingPathComponent(id + ".gif"), options: .atomic)
        }
        cache[id] = nil
        animations[id] = animation
        reload()
        return id
    }

    private static func cleanID(_ name: String) -> String {
        let cleaned = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let id = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return id.isEmpty ? "image-\(Int(Date().timeIntervalSince1970))" : id
    }

    /// Saves a picture and returns its id. The id is the cleaned name; an existing picture with that name is replaced.
    @discardableResult
    func save(_ buffer: PixelBuffer, name: String) -> String {
        let id = Self.cleanID(name)
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(id + ".gif"))
        animations[id] = nil
        if let data = buffer.pngData() {
            try? data.write(to: Self.folder.appendingPathComponent(id + ".png"), options: .atomic)
        }
        cache[id] = buffer
        reload()
        return id
    }

    func delete(_ id: String) {
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(id + ".png"))
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(id + ".gif"))
        cache[id] = nil
        animations[id] = nil
        reload()
    }
}

/// Where the app keeps its files.
nonisolated enum Storage {
    static var folder: URL {
        let base: URL
        if let custom = ProcessInfo.processInfo.environment["BUSYPEASY_HOME"] {
            base = URL(fileURLWithPath: custom, isDirectory: true)
        } else {
            base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("BusyPeasy", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// A file shipped in the app's `Presets` folder.
    static func presetURL(_ name: String) -> URL? {
        if let dir = ProcessInfo.processInfo.environment["BUSYPEASY_PRESETS"] {
            let url = URL(fileURLWithPath: dir).appendingPathComponent(name)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        let ns = name as NSString
        return Bundle.main.url(forResource: ns.deletingPathExtension, withExtension: ns.pathExtension, subdirectory: "Presets")
    }

    static func presetFiles(in sub: String) -> [URL] {
        var dir: URL?
        if let custom = ProcessInfo.processInfo.environment["BUSYPEASY_PRESETS"] {
            dir = URL(fileURLWithPath: custom).appendingPathComponent(sub)
        } else {
            dir = Bundle.main.resourceURL?.appendingPathComponent("Presets").appendingPathComponent(sub)
        }
        guard let dir else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        guard let data = try? JSONEncoder.pretty.encode(value) else { return }
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }
}

nonisolated extension JSONEncoder {
    static var pretty: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }
}
