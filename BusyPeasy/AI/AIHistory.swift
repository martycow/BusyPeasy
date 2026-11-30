import Foundation
import Observation

/// One picture the studio made or imported, kept so that "regenerate" never loses a good one.
nonisolated struct AIHistoryItem: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var date: Date
    /// The user's description, or the file name for imported pictures.
    var prompt: String
    var target: PixelTarget
    /// "openai", "anthropic", "lmstudio", or "import".
    var origin: String
    var model: String = ""
    var method: PictureMethod?
    /// Conversion settings used, when the picture came from a big image.
    var options: ConversionOptions?
    /// True when the big source picture is stored too, so it can be converted again.
    var hasSource = false
}

/// A small history of results on disk: `<folder>/index.json`, `<id>.png` (LED pixels) and `<id>-src.png` (the big picture).
@Observable
final class AIHistoryStore {
    static let shared = AIHistoryStore(folder: Storage.folder.appendingPathComponent("AI/History", isDirectory: true))

    static let limit = 40

    private(set) var items: [AIHistoryItem] = []
    @ObservationIgnored let folder: URL
    @ObservationIgnored private var cache: [String: PixelBuffer] = [:]

    init(folder: URL) {
        self.folder = folder
        if let data = try? Data(contentsOf: indexURL), let list = try? Self.decoder.decode([AIHistoryItem].self, from: data) {
            items = list
        }
    }

    private var indexURL: URL { folder.appendingPathComponent("index.json") }
    private func pixelsURL(_ id: String) -> URL { folder.appendingPathComponent(id + ".png") }
    private func sourceURL(_ id: String) -> URL { folder.appendingPathComponent(id + "-src.png") }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// Adds a result at the top and drops the oldest ones over the limit.
    @discardableResult
    func add(_ buffer: PixelBuffer, source: SourceBitmap?, prompt: String, target: PixelTarget, origin: String, model: String = "",
             method: PictureMethod? = nil, options: ConversionOptions? = nil) -> AIHistoryItem {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var item = AIHistoryItem(id: UUID().uuidString.lowercased(), date: Date(), prompt: prompt, target: target, origin: origin,
                                 model: model, method: method, options: options)
        try? buffer.pngData()?.write(to: pixelsURL(item.id), options: .atomic)
        if let source, let png = source.pngData() {
            try? png.write(to: sourceURL(item.id), options: .atomic)
            item.hasSource = true
        }
        cache[item.id] = buffer
        items.insert(item, at: 0)
        while items.count > Self.limit, let old = items.popLast() { removeFiles(old.id) }
        saveIndex()
        return item
    }

    /// Replaces the pixels of an entry (after the user changed the conversion or edited points).
    func update(_ id: String, buffer: PixelBuffer, options: ConversionOptions? = nil) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        try? buffer.pngData()?.write(to: pixelsURL(id), options: .atomic)
        cache[id] = buffer
        if let options { items[i].options = options }
        saveIndex()
    }

    func buffer(_ id: String) -> PixelBuffer? {
        if let hit = cache[id] { return hit }
        guard let data = try? Data(contentsOf: pixelsURL(id)), let buffer = PixelBuffer.from(imageData: data) else { return nil }
        cache[id] = buffer
        return buffer
    }

    func source(_ id: String) -> SourceBitmap? {
        guard let data = try? Data(contentsOf: sourceURL(id)) else { return nil }
        return SourceBitmap(data: data)
    }

    func delete(_ id: String) {
        items.removeAll { $0.id == id }
        removeFiles(id)
        saveIndex()
    }

    func clear() {
        for item in items { removeFiles(item.id) }
        items = []
        saveIndex()
    }

    private func removeFiles(_ id: String) {
        cache[id] = nil
        try? FileManager.default.removeItem(at: pixelsURL(id))
        try? FileManager.default.removeItem(at: sourceURL(id))
    }

    private func saveIndex() {
        let encoder = JSONEncoder.pretty
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: indexURL, options: .atomic)
    }
}
