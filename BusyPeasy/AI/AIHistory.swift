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
    /// Number of frames for an animation; nil or 1 for a still picture.
    var frameCount: Int?
    /// Seconds per frame of an animation.
    var frameSeconds: Double?

    var isAnimated: Bool { (frameCount ?? 1) > 1 }
}

/// A small history of results on disk: `<folder>/index.json`, `<id>.png` (LED pixels; the frames of an animation side by
/// side in one strip) and `<id>-src.png`, `<id>-src-1.png`… (the big pictures).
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
    private func sourceURL(_ id: String, _ frame: Int = 0) -> URL { folder.appendingPathComponent(frame == 0 ? id + "-src.png" : "\(id)-src-\(frame).png") }
    @ObservationIgnored private var strips: [String: [PixelBuffer]] = [:]

    /// Frames side by side in one picture, so transparency survives (a GIF would lose it).
    nonisolated static func strip(_ frames: [PixelBuffer]) -> PixelBuffer {
        guard let first = frames.first else { return PixelBuffer(width: 0, height: 0) }
        var out = PixelBuffer(width: first.width * frames.count, height: first.height)
        for (i, frame) in frames.enumerated() { out.blit(frame, x: i * first.width, y: 0) }
        return out
    }

    nonisolated static func unstrip(_ strip: PixelBuffer, count: Int) -> [PixelBuffer] {
        guard count > 1, strip.width % count == 0 else { return [strip] }
        let w = strip.width / count
        return (0..<count).map { n in
            var frame = PixelBuffer(width: w, height: strip.height)
            for y in 0..<strip.height { for x in 0..<w { frame[x, y] = strip[n * w + x, y] } }
            return frame
        }
    }

    /// Adds a still picture or an animation at the top and drops the oldest entries over the limit.
    @discardableResult
    func add(frames: [PixelBuffer], seconds: Double, sources: [SourceBitmap], prompt: String, target: PixelTarget, origin: String,
             model: String = "", method: PictureMethod? = nil, options: ConversionOptions? = nil) -> AIHistoryItem {
        guard let first = frames.first else { return AIHistoryItem(id: "", date: Date(), prompt: prompt, target: target, origin: origin) }
        var item = add(frames.count > 1 ? Self.strip(frames) : first, source: sources.first, prompt: prompt, target: target, origin: origin,
                       model: model, method: method, options: options)
        guard frames.count > 1, let i = items.firstIndex(where: { $0.id == item.id }) else { return item }
        item.frameCount = frames.count
        item.frameSeconds = seconds
        writeSources(item.id, sources, expecting: frames.count)
        item.hasSource = sources.count == frames.count
        items[i] = item
        cache[item.id] = first
        strips[item.id] = frames
        saveIndex()
        return item
    }

    private func writeSources(_ id: String, _ sources: [SourceBitmap], expecting count: Int) {
        guard sources.count == count else { return }
        for (n, source) in sources.enumerated() {
            if let png = source.pngData() { try? png.write(to: sourceURL(id, n), options: .atomic) }
        }
    }

    /// Replaces the frames of an entry (after the user edited points, frames or the conversion).
    func update(_ id: String, frames: [PixelBuffer], seconds: Double, sources: [SourceBitmap], options: ConversionOptions? = nil) {
        guard let i = items.firstIndex(where: { $0.id == id }), let first = frames.first else { return }
        if frames.count == 1, !items[i].isAnimated {
            update(id, buffer: first, options: options)
            return
        }
        try? Self.strip(frames).pngData()?.write(to: pixelsURL(id), options: .atomic)
        cache[id] = first
        strips[id] = frames
        items[i].frameCount = frames.count
        items[i].frameSeconds = seconds
        if let options { items[i].options = options }
        for n in 0..<32 { try? FileManager.default.removeItem(at: sourceURL(id, n)) }
        writeSources(id, sources, expecting: frames.count)
        items[i].hasSource = sources.count == frames.count && !sources.isEmpty
        saveIndex()
    }

    /// Every frame of an entry: one for a still picture.
    func frames(_ id: String) -> [PixelBuffer] {
        if let hit = strips[id] { return hit }
        guard let item = items.first(where: { $0.id == id }) else { return [] }
        guard item.isAnimated else { return buffer(id).map { [$0] } ?? [] }
        guard let data = try? Data(contentsOf: pixelsURL(id)), let strip = PixelBuffer.from(imageData: data) else { return [] }
        let frames = Self.unstrip(strip, count: item.frameCount ?? 1)
        strips[id] = frames
        return frames
    }

    /// The big pictures of an entry, one per frame; empty when they were not kept.
    func sources(_ id: String) -> [SourceBitmap] {
        guard let item = items.first(where: { $0.id == id }), item.hasSource else { return [] }
        var out: [SourceBitmap] = []
        for n in 0..<max(1, item.frameCount ?? 1) {
            guard let data = try? Data(contentsOf: sourceURL(id, n)), let bitmap = SourceBitmap(data: data) else { return [] }
            out.append(bitmap)
        }
        return out
    }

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

    /// The picture, or the first frame of an animation.
    func buffer(_ id: String) -> PixelBuffer? {
        if let hit = cache[id] { return hit }
        if let item = items.first(where: { $0.id == id }), item.isAnimated { return frames(id).first }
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
        strips[id] = nil
        try? FileManager.default.removeItem(at: pixelsURL(id))
        for n in 0..<32 { try? FileManager.default.removeItem(at: sourceURL(id, n)) }
    }

    private func saveIndex() {
        let encoder = JSONEncoder.pretty
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: indexURL, options: .atomic)
    }
}
