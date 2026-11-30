import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

/// One picture being worked on: its LED pixels (one frame, or several for an animation), the big pictures they came
/// from (when there are any), and the conversion settings between the two.
@Observable
final class PictureDraft {
    /// Size of the result. Changing it converts the big picture again.
    var target: PixelTarget = .full { didSet { if target != oldValue { reconvert() } } }
    var options = ConversionOptions() { didSet { if options != oldValue { reconvert() } } }
    /// Name used when saving.
    var name = ""

    /// The LED pictures: one for a still picture, two or more for an animation.
    private(set) var frames: [PixelBuffer] = []
    /// The big pictures the frames were converted from: empty, or one per frame.
    private(set) var sources: [SourceBitmap] = []
    /// The frame shown in the editor.
    var frameIndex = 0
    /// Seconds each frame of an animation stays on screen.
    var frameSeconds = 0.25 { didSet { if frameSeconds != oldValue, !loading { dirty = true } } }
    /// The user changed single pixels after the last conversion.
    private(set) var edited = false
    private(set) var prompt = ""
    private(set) var notes: [String] = []
    private(set) var historyID: String?
    private(set) var canUndo = false

    private struct Snapshot: Equatable {
        var frames: [PixelBuffer]
        var sources: [SourceBitmap]
        var index: Int
    }

    @ObservationIgnored private var undoStack: [Snapshot] = []
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var dirty = false

    /// The frame being looked at (the picture itself for a still one).
    var buffer: PixelBuffer? {
        frames.isEmpty ? nil : frames[max(0, min(frames.count - 1, frameIndex))]
    }

    /// The big picture of the current frame.
    var source: SourceBitmap? {
        sources.isEmpty ? nil : sources[max(0, min(sources.count - 1, frameIndex))]
    }

    var isAnimated: Bool { frames.count > 1 }

    /// The frames as a loop; nil for a still picture.
    var animation: PixelAnimation? {
        isAnimated ? PixelAnimation(frames: frames, delays: Array(repeating: frameSeconds, count: frames.count)) : nil
    }

    private func begin(target: PixelTarget?, options: ConversionOptions?, prompt: String, name: String, notes: [String]) {
        loading = true
        if let target { self.target = target }
        if let options { self.options = options }
        self.prompt = prompt
        self.name = name
        self.notes = notes
        historyID = nil
        frameIndex = 0
        clearUndo()
        edited = false
        dirty = false
    }

    /// A big picture (from an image model or a file): convert it with the usual settings for the size.
    func show(source: SourceBitmap, target: PixelTarget, prompt: String, name: String, options: ConversionOptions? = nil) {
        begin(target: target, options: options ?? .preferred(for: target), prompt: prompt, name: name, notes: [])
        sources = [source]
        frames = [ImageConversion.convert(source, to: target, options: self.options)]
        loading = false
    }

    /// Big pictures of an animation (cut from a sprite sheet, or the frames of a GIF).
    func show(sources: [SourceBitmap], seconds: Double, target: PixelTarget, prompt: String, name: String, options: ConversionOptions? = nil) {
        begin(target: target, options: options ?? .preferred(for: target), prompt: prompt, name: name, notes: [])
        self.sources = sources
        frameSeconds = seconds
        frames = ImageConversion.convertFrames(sources, to: target, options: self.options)
        loading = false
    }

    /// Ready pixels (drawn by a text model).
    func show(pixels: PixelBuffer, prompt: String, name: String, notes: [String] = []) {
        show(frames: [pixels], seconds: frameSeconds, prompt: prompt, name: name, notes: notes)
    }

    /// Ready frames of an animation (drawn by a text model).
    func show(frames: [PixelBuffer], seconds: Double, prompt: String, name: String, notes: [String] = []) {
        guard let first = frames.first else { return }
        begin(target: PixelTarget.allCases.first { $0.width == first.width && $0.height == first.height }, options: nil,
              prompt: prompt, name: name, notes: notes)
        sources = []
        self.frames = frames
        if frames.count > 1 { frameSeconds = seconds }
        loading = false
    }

    /// A result from the history, exactly as it was left.
    func show(item: AIHistoryItem, store: AIHistoryStore) {
        let stored = store.frames(item.id)
        guard !stored.isEmpty else { return }
        begin(target: item.target, options: item.options, prompt: item.prompt, name: Self.suggestedName(item.prompt), notes: [])
        let big = item.hasSource ? store.sources(item.id) : []
        sources = big.count == stored.count ? big : []
        frames = stored
        if let seconds = item.frameSeconds { frameSeconds = seconds }
        historyID = item.id
        loading = false
    }

    func remember(in store: AIHistoryStore, origin: String, model: String = "", method: PictureMethod? = nil) {
        guard !frames.isEmpty else { return }
        historyID = store.add(frames: frames, seconds: frameSeconds, sources: sources, prompt: prompt, target: target, origin: origin,
                              model: model, method: method, options: sources.isEmpty ? nil : options).id
        dirty = false
    }

    /// Writes hand edits and changed settings to the history entry, so they are not lost with the next picture.
    func flush(to store: AIHistoryStore) {
        guard dirty, let historyID, !frames.isEmpty else { return }
        store.update(historyID, frames: frames, seconds: frameSeconds, sources: sources, options: sources.isEmpty ? nil : options)
        dirty = false
    }

    private func reconvert() {
        guard !loading, !sources.isEmpty else { return }
        if edited { push() }
        frames = sources.count > 1 ? ImageConversion.convertFrames(sources, to: target, options: options)
                                   : [ImageConversion.convert(sources[0], to: target, options: options)]
        edited = false
        dirty = true
    }

    // MARK: Editing single pixels

    /// Call once before a stroke, so undo brings back the picture as it was before it.
    func beginStroke() { push() }

    func paint(x: Int, y: Int, _ color: RGBA) {
        guard frames.indices.contains(frameIndex) else { return }
        let b = frames[frameIndex]
        guard x >= 0, y >= 0, x < b.width, y < b.height, b[x, y] != color else { return }
        frames[frameIndex][x, y] = color
        edited = true
        dirty = true
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        frames = last.frames
        sources = last.sources
        frameIndex = min(last.index, max(0, frames.count - 1))
        canUndo = !undoStack.isEmpty
        dirty = true
    }

    private func push() {
        guard !frames.isEmpty else { return }
        let snapshot = Snapshot(frames: frames, sources: sources, index: frameIndex)
        if undoStack.last == snapshot { return }
        undoStack.append(snapshot)
        if undoStack.count > 30 { undoStack.removeFirst() }
        canUndo = true
    }

    private func clearUndo() {
        undoStack = []
        canUndo = false
    }

    // MARK: Frames

    /// A copy of the current frame right after it.
    func duplicateFrame() {
        guard frames.indices.contains(frameIndex), frames.count < 24 else { return }
        push()
        frames.insert(frames[frameIndex], at: frameIndex + 1)
        if sources.indices.contains(frameIndex) { sources.insert(sources[frameIndex], at: frameIndex + 1) }
        frameIndex += 1
        dirty = true
    }

    /// Removes the current frame. The last frame cannot be removed.
    func deleteFrame() {
        guard frames.count > 1, frames.indices.contains(frameIndex) else { return }
        push()
        let hadSources = sources.count == frames.count
        frames.remove(at: frameIndex)
        if hadSources { sources.remove(at: frameIndex) }
        frameIndex = min(frameIndex, frames.count - 1)
        dirty = true
    }

    /// Moves the current frame one place earlier (-1) or later (+1).
    func moveFrame(by offset: Int) {
        let to = frameIndex + offset
        guard frames.indices.contains(frameIndex), frames.indices.contains(to) else { return }
        push()
        frames.swapAt(frameIndex, to)
        if sources.count == frames.count { sources.swapAt(frameIndex, to) }
        frameIndex = to
        dirty = true
    }

    /// The colors in the picture (all frames), most used first.
    var palette: [RGBA] {
        var counts: [RGBA: Int] = [:]
        for frame in frames {
            for p in frame.pixels where p.a > 0 && (p.r > 8 || p.g > 8 || p.b > 8) { counts[RGBA(p.r, p.g, p.b), default: 0] += 1 }
        }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.hex < $1.key.hex }.prefix(14).map(\.key)
    }

    /// A short file-friendly name from a description: "рыжий кот спит" → "рыжий-кот-спит".
    nonisolated static func suggestedName(_ text: String) -> String {
        let words = text.lowercased().split { !($0.isLetter || $0.isNumber) }.prefix(3)
        let name = words.joined(separator: "-")
        return name.isEmpty ? "picture" : String(name.prefix(28))
    }
}

/// Turns a picture into a widget: an `image` layer for each of the three sizes.
nonisolated enum PictureWidgetBuilder {
    struct Piece: Equatable, Sendable {
        var size: WidgetSize
        var buffer: PixelBuffer
        var x: Int
        var y: Int
    }

    /// The picture for each widget size: as it is where it fits, converted again from the big picture where there is one,
    /// centered when it is smaller than the size, shrunk when it is bigger.
    static func pieces(buffer: PixelBuffer, source: SourceBitmap?, options: ConversionOptions) -> [Piece] {
        let screenShaped = buffer.height == WidgetSize.height && WidgetSize.allCases.contains { $0.width == buffer.width }
        return WidgetSize.allCases.map { size in
            let w = size.width, h = WidgetSize.height
            if buffer.width == w, buffer.height == h { return Piece(size: size, buffer: buffer, x: 0, y: 0) }
            if let source, screenShaped {
                return Piece(size: size, buffer: ImageConversion.convert(source, width: w, height: h, options: options), x: 0, y: 0)
            }
            if buffer.width <= w, buffer.height <= h {
                return Piece(size: size, buffer: buffer, x: (w - buffer.width) / 2, y: (h - buffer.height) / 2)
            }
            var shrink = ConversionOptions()
            shrink.fit = .fit
            shrink.trim = true
            shrink.sharpen = 0; shrink.contrast = 0; shrink.saturation = 0
            shrink.colors = 0
            shrink.background = .transparent
            shrink.threshold = 0.05
            let small = ImageConversion.convert(SourceBitmap(buffer: buffer.flattened()), width: w, height: h, options: shrink)
            return Piece(size: size, buffer: small, x: 0, y: 0)
        }
    }

    /// The frames of an animation for one widget size, and where to put them.
    static func animatedPieces(frames: [PixelBuffer], sources: [SourceBitmap], options: ConversionOptions, size: WidgetSize) -> (frames: [PixelBuffer], x: Int, y: Int) {
        guard let first = frames.first else { return ([], 0, 0) }
        let w = size.width, h = WidgetSize.height
        if first.width == w, first.height == h { return (frames, 0, 0) }
        let screenShaped = first.height == WidgetSize.height && WidgetSize.allCases.contains { $0.width == first.width }
        if sources.count == frames.count, screenShaped {
            // from the big pictures again, with one crop and one palette for all frames
            return (ImageConversion.convertFrames(sources, width: w, height: h, options: options), 0, 0)
        }
        if first.width <= w, first.height <= h { return (frames, (w - first.width) / 2, (h - first.height) / 2) }
        // bigger than the size: shrink every frame the same way
        let small = frames.map { frame in pieces(buffer: frame, source: nil, options: options).first { $0.size == size }?.buffer ?? frame }
        return (small, 0, 0)
    }

    /// A widget that plays the animation at each of the three sizes (not yet saved to the library).
    @MainActor static func animatedWidget(name: String, frames: [PixelBuffer], sources: [SourceBitmap], options: ConversionOptions, seconds: Double) -> WidgetDefinition {
        let title = name.trimmingCharacters(in: .whitespaces).isEmpty ? L("Анимация") : name.trimmingCharacters(in: .whitespaces)
        var widget = WidgetDefinition(id: WidgetLibrary.shared.newID(for: title), name: title)
        widget.category = L("Картинки")
        widget.summary = String(localized: "Анимация «\(title)».")
        widget.symbol = "film"
        widget.refresh = 0.1
        var saved: [[PixelBuffer]: String] = [:]
        for size in WidgetSize.allCases {
            let piece = animatedPieces(frames: frames, sources: sources, options: options, size: size)
            guard !piece.frames.isEmpty else { continue }
            let animation = PixelAnimation(frames: piece.frames, delays: Array(repeating: seconds, count: piece.frames.count))
            let asset = saved[piece.frames] ?? AssetStore.shared.save(animation, name: saved.isEmpty ? title : "\(title)-\(size.rawValue)")
            saved[piece.frames] = asset
            var layer = Layer(kind: .image, x: piece.x, y: piece.y)
            layer.icon = asset
            widget.layouts[size.rawValue] = [layer]
        }
        return widget
    }

    /// Saves the pictures and returns the widget (not yet saved to the library).
    @MainActor static func widget(name: String, pieces: [Piece]) -> WidgetDefinition {
        let title = name.trimmingCharacters(in: .whitespaces).isEmpty ? L("Картинка") : name.trimmingCharacters(in: .whitespaces)
        var widget = WidgetDefinition(id: WidgetLibrary.shared.newID(for: title), name: title)
        widget.category = L("Картинки")
        widget.summary = String(localized: "Картинка «\(title)».")
        widget.symbol = "photo"
        widget.refresh = 30
        var saved: [PixelBuffer: String] = [:]
        let same = Set(pieces.map(\.buffer)).count == 1
        for piece in pieces {
            let asset = saved[piece.buffer] ?? AssetStore.shared.save(piece.buffer, name: same ? title : "\(title)-\(piece.size.rawValue)")
            saved[piece.buffer] = asset
            var layer = Layer(kind: .image, x: piece.x, y: piece.y)
            layer.icon = asset
            widget.layouts[piece.size.rawValue] = [layer]
        }
        return widget
    }
}

/// State of the "ИИ-студия" screen.
@Observable
final class AIStudioModel {
    static let shared = AIStudioModel()

    enum Tab: String, CaseIterable, Identifiable {
        case picture, widget, importing
        var id: String { rawValue }
        var title: String {
            switch self {
            case .picture: L("Картинка")
            case .widget: L("Виджет")
            case .importing: L("Импорт")
            }
        }
    }

    var tab = Tab.picture

    // Picture
    var picturePrompt = ""
    var pictureTarget = PixelTarget.full { didSet { defaults.set(pictureTarget.rawValue, forKey: "ai.picture.target") } }
    var pictureColors = 6
    var allowText = false
    /// "low", "medium", "high": what the image model is asked for. Low is plenty for 72×16 and the cheapest.
    var quality = "low" { didSet { defaults.set(quality, forKey: "ai.picture.quality") } }
    /// Make a short looping animation instead of a still picture.
    var animated = false { didSet { defaults.set(animated, forKey: "ai.picture.animated") } }
    /// Frames to ask for, 2…12.
    var frameCount = 4 { didSet { defaults.set(frameCount, forKey: "ai.picture.frames") } }
    /// Frames a second for a new animation.
    var framesPerSecond = 4.0 { didSet { defaults.set(framesPerSecond, forKey: "ai.picture.fps") } }
    /// Most frames to keep from an imported GIF.
    var importMaxFrames = 24
    let picture = PictureDraft()
    private(set) var pictureStatus: String?
    private(set) var pictureStarted: Date?
    var pictureError: AIError?

    // Widget
    var widgetPrompt = ""
    private(set) var widgetResult: WidgetGeneration?
    private(set) var widgetStatus: String?
    private(set) var widgetStarted: Date?
    var widgetError: AIError?
    /// Set after "Сохранить в библиотеку".
    private(set) var savedWidgetID: String?

    // Import
    let imported = PictureDraft()
    var importError: String?

    /// What the last action button did, shown under the buttons.
    var actionNote: String?

    let history = AIHistoryStore.shared

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var pictureTask: Task<Void, Never>?
    @ObservationIgnored private var widgetTask: Task<Void, Never>?
    /// The user's pick of a method per provider (observed: the method picker shows it).
    private var methods: [AIProviderID: PictureMethod] = [:]

    private init() {
        pictureTarget = PixelTarget(rawValue: defaults.string(forKey: "ai.picture.target") ?? "") ?? .full
        quality = defaults.string(forKey: "ai.picture.quality") ?? "low"
        animated = defaults.bool(forKey: "ai.picture.animated")
        if let n = defaults.object(forKey: "ai.picture.frames") as? Int { frameCount = max(2, min(12, n)) }
        if let f = defaults.object(forKey: "ai.picture.fps") as? Double { framesPerSecond = max(1, min(15, f)) }
        for id in AIProviderID.allCases {
            if let raw = defaults.string(forKey: "ai.method.\(id.rawValue)"), let m = PictureMethod(rawValue: raw) { methods[id] = m }
        }
    }

    // MARK: Picture

    /// The method for a provider: the user's pick, else the usual one for the chosen size (icons come out better by pixels).
    /// Providers without an image endpoint always draw by pixels.
    func method(for provider: AIProviderID) -> PictureMethod {
        guard provider.makesImages else { return .pixels }
        return methods[provider] ?? PictureMethod.preferred(for: provider, target: pictureTarget)
    }

    func setMethod(_ method: PictureMethod, for provider: AIProviderID) {
        methods[provider] = method
        defaults.set(method.rawValue, forKey: "ai.method.\(provider.rawValue)")
    }

    var pictureBusy: Bool { pictureStatus != nil }
    var widgetBusy: Bool { widgetStatus != nil }

    func generatePicture() {
        let settings = AISettings.shared
        let id = settings.pictureProvider
        let prompt = picturePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !pictureBusy else { return }
        pictureError = nil
        actionNote = nil
        guard settings.isConfigured(id) else {
            pictureError = .noKey(id)
            return
        }
        picture.flush(to: history)
        let method = method(for: id), target = pictureTarget, colors = pictureColors, allowText = allowText, quality = quality
        let animated = animated, frameCount = max(2, min(12, frameCount)), seconds = 1 / max(1, framesPerSecond)
        let provider = settings.provider(id)
        pictureStatus = L("Отправляем запрос…")
        pictureStarted = Date()
        pictureTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.pictureStatus = nil
                self.pictureStarted = nil
            }
            do {
                switch method {
                case .pixels where animated:
                    let model = try await settings.resolvedTextModel(id)
                    let answer = try await PictureGenerator.frames(prompt: prompt, target: target, frames: frameCount, colors: colors, allowText: allowText,
                                                                   provider: provider, model: model) { self.pictureStatus = $0 }
                    self.picture.show(frames: answer.frames, seconds: seconds, prompt: prompt, name: PictureDraft.suggestedName(prompt), notes: answer.notes)
                    self.picture.remember(in: self.history, origin: id.rawValue, model: model, method: .pixels)
                case .imageModel where animated:
                    let model = settings.resolvedImageModel
                    let cells = try await PictureGenerator.spriteSheet(prompt: prompt, target: target, frames: frameCount, colors: colors, allowText: allowText,
                                                                       provider: provider, model: model, quality: quality) { self.pictureStatus = $0 }
                    var options = ConversionOptions.preferred(for: target)
                    options.colors = max(options.colors, colors)
                    self.picture.show(sources: cells, seconds: seconds, target: target, prompt: prompt, name: PictureDraft.suggestedName(prompt), options: options)
                    self.picture.remember(in: self.history, origin: id.rawValue, model: model, method: .imageModel)
                case .pixels:
                    let model = try await settings.resolvedTextModel(id)
                    let answer = try await PictureGenerator.pixels(prompt: prompt, target: target, colors: colors, allowText: allowText,
                                                                   provider: provider, model: model) { self.pictureStatus = $0 }
                    self.picture.show(pixels: answer.buffer, prompt: prompt, name: PictureDraft.suggestedName(prompt), notes: answer.notes)
                    self.picture.remember(in: self.history, origin: id.rawValue, model: model, method: .pixels)
                case .imageModel:
                    let model = settings.resolvedImageModel
                    let data = try await PictureGenerator.image(prompt: prompt, target: target, colors: colors, allowText: allowText,
                                                                provider: provider, model: model, quality: quality) { self.pictureStatus = $0 }
                    guard let source = SourceBitmap(data: data) else {
                        throw AIError(kind: .badAnswer, message: L("Модель прислала файл, который не открывается как картинка."), hint: L("Попробуйте ещё раз."))
                    }
                    var options = ConversionOptions.preferred(for: target)
                    options.colors = max(options.colors, colors)
                    self.picture.show(source: source, target: target, prompt: prompt, name: PictureDraft.suggestedName(prompt), options: options)
                    self.picture.remember(in: self.history, origin: id.rawValue, model: model, method: .imageModel)
                }
            } catch is CancellationError {
                // the user pressed "Отменить"
            } catch {
                self.pictureError = AIError.wrap(error, provider: id, baseURL: settings.lmStudioURL)
            }
        }
    }

    func cancelPicture() { pictureTask?.cancel() }

    // MARK: Widget

    func generateWidget() {
        let settings = AISettings.shared
        let id = settings.widgetProvider
        let description = widgetPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty, !widgetBusy else { return }
        widgetError = nil
        guard settings.isConfigured(id) else {
            widgetError = .noKey(id)
            return
        }
        let provider = settings.provider(id)
        let catalog = WidgetCatalog.live()
        let context = DataHub.shared.sampleContext
        widgetStatus = L("Отправляем запрос…")
        widgetStarted = Date()
        widgetTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.widgetStatus = nil
                self.widgetStarted = nil
            }
            do {
                let model = try await settings.resolvedTextModel(id)
                let result = try await WidgetGenerator.generate(description: description, provider: provider, model: model,
                                                                catalog: catalog, context: context) { self.widgetStatus = $0 }
                self.widgetResult = result
                self.savedWidgetID = nil
            } catch is CancellationError {
            } catch {
                self.widgetError = AIError.wrap(error, provider: id, baseURL: settings.lmStudioURL)
            }
        }
    }

    func cancelWidget() { widgetTask?.cancel() }

    /// The generated widget with an id that is free in the library (or the id it was saved under).
    private func widgetForLibrary() -> WidgetDefinition? {
        guard var widget = widgetResult?.widget else { return nil }
        widget.id = savedWidgetID ?? WidgetLibrary.shared.newID(for: widget.name)
        return widget
    }

    func saveWidget() {
        guard let widget = widgetForLibrary() else { return }
        WidgetLibrary.shared.save(widget)
        savedWidgetID = widget.id
    }

    func openWidgetInEditor() {
        guard let widget = widgetForLibrary() else { return }
        AIModule.openInEditor?(widget)
    }

    // MARK: Import

    /// Any picture file. Returns false when it could not be read.
    @discardableResult
    func importFile(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            importError = String(localized: "Не удалось прочитать файл «\(url.lastPathComponent)».")
            return false
        }
        return importData(data, name: url.deletingPathExtension().lastPathComponent)
    }

    @discardableResult
    func importData(_ data: Data, name: String) -> Bool {
        guard let source = SourceBitmap(data: data) else {
            importError = String(localized: "«\(name)» не открывается как картинка. Подойдут PNG, JPEG, GIF, HEIC, WebP, TIFF.")
            return false
        }
        imported.flush(to: history)
        importError = nil
        actionNote = nil
        if AnimatedImport.frameCount(data) > 1, let (sources, seconds) = AnimatedImport.read(data, maxFrames: max(2, importMaxFrames)), sources.count > 1 {
            imported.show(sources: sources, seconds: seconds, target: imported.target, prompt: name, name: PictureDraft.suggestedName(name))
        } else {
            imported.show(source: source, target: imported.target, prompt: name, name: PictureDraft.suggestedName(name))
        }
        imported.remember(in: history, origin: "import")
        tab = .importing
        return true
    }

    /// A picture or a picture file from the clipboard.
    func paste() {
        let board = NSPasteboard.general
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], let url = urls.first {
            importFile(url)
            return
        }
        if let gif = board.data(forType: NSPasteboard.PasteboardType("com.compuserve.gif")), importData(gif, name: L("из буфера")) { return }
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = board.data(forType: type), importData(data, name: L("из буфера")) { return }
        }
        if let image = NSImage(pasteboard: board), let data = image.tiffRepresentation, importData(data, name: L("из буфера")) { return }
        importError = L("В буфере обмена нет картинки. Скопируйте картинку или файл с картинкой и нажмите ещё раз.")
    }

    /// Files or pictures dropped on the window.
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
            ?? providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in AIStudioModel.shared.importFile(url) }
            }
        } else {
            let name = provider.suggestedName ?? L("картинка")
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data else { return }
                Task { @MainActor in AIStudioModel.shared.importData(data, name: name) }
            }
        }
        return true
    }

    // MARK: History

    func open(_ item: AIHistoryItem) {
        actionNote = nil
        if item.origin == "import" {
            imported.flush(to: history)
            imported.show(item: item, store: history)
            tab = .importing
        } else {
            picture.flush(to: history)
            picture.show(item: item, store: history)
            picturePrompt = item.prompt
            tab = .picture
        }
    }

    // MARK: What to do with a picture

    func showOnBar(_ draft: PictureDraft) {
        guard let buffer = draft.buffer else { return }
        draft.flush(to: history)
        let off = L("Отправка экрана на бар выключена, поэтому картинка видна только в предпросмотре экрана. Включите отправку в разделе экрана.")
        if let animation = draft.animation {
            let frames = animation.frames.map { $0.flattened().centered(width: PageRenderer.width, height: PageRenderer.height, fill: .black) }
            ScreenEngine.shared.notify(animation: PixelAnimation(frames: frames, delays: animation.delays), seconds: max(8, animation.duration * 3))
            actionNote = ScreenEngine.shared.enabled ? L("Анимация играет на баре несколько секунд.") : off
            return
        }
        let frame = buffer.flattened().centered(width: PageRenderer.width, height: PageRenderer.height, fill: .black)
        ScreenEngine.shared.notify(frame: frame, seconds: 10)
        actionNote = ScreenEngine.shared.enabled ? L("Картинка на баре на 10 секунд.") : off
    }

    func saveAsPicture(_ draft: PictureDraft) {
        guard let buffer = draft.buffer else { return }
        draft.flush(to: history)
        if let animation = draft.animation {
            let id = AssetStore.shared.save(animation, name: draft.name)
            actionNote = String(localized: "Сохранено как анимированная картинка «\(id)». В редакторе виджетов выберите её в слое «Картинка» — она будет двигаться сама.")
            return
        }
        let id = AssetStore.shared.save(buffer, name: draft.name)
        actionNote = String(localized: "Сохранено как картинка «\(id)». В редакторе виджетов выберите её в слое «Картинка».")
    }

    /// An animation saves its first frame: icons do not move.
    func saveAsIcon(_ draft: PictureDraft) {
        guard let buffer = draft.frames.first else { return }
        draft.flush(to: history)
        let name = draft.name.trimmingCharacters(in: .whitespaces).isEmpty ? "icon" : draft.name.trimmingCharacters(in: .whitespaces)
        IconLibrary.shared.saveCustom(PixelIcon(buffer: buffer), name: name)
        actionNote = draft.isAnimated ? String(localized: "Первый кадр сохранён как значок «\(name)».") : String(localized: "Сохранено как значок «\(name)». Он появился в списке значков.")
    }

    func makeWidget(_ draft: PictureDraft) {
        guard let buffer = draft.buffer else { return }
        draft.flush(to: history)
        if draft.isAnimated {
            let widget = PictureWidgetBuilder.animatedWidget(name: draft.name, frames: draft.frames, sources: draft.sources,
                                                             options: draft.options, seconds: draft.frameSeconds)
            WidgetLibrary.shared.save(widget)
            actionNote = String(localized: "Виджет «\(widget.name)» с анимацией сохранён в библиотеку, раздел «Картинки».")
            return
        }
        let pieces = PictureWidgetBuilder.pieces(buffer: buffer, source: draft.source, options: draft.options)
        let widget = PictureWidgetBuilder.widget(name: draft.name, pieces: pieces)
        WidgetLibrary.shared.save(widget)
        actionNote = String(localized: "Виджет «\(widget.name)» сохранён в библиотеку, раздел «Картинки».")
    }

    /// Writes the animation as a GIF file, enlarged so it can be looked at outside the app.
    func exportGIF(_ draft: PictureDraft) {
        guard let animation = draft.animation, let data = animation.gifData(scale: 8) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = (draft.name.isEmpty ? "animation" : draft.name) + ".gif"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            actionNote = String(localized: "GIF сохранён: \(url.lastPathComponent).")
        } catch {
            actionNote = String(localized: "Не получилось сохранить файл: \(error.localizedDescription)")
        }
    }
}
