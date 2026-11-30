import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

/// One picture being worked on: its LED pixels, the big picture they came from (when there is one),
/// and the conversion settings between the two.
@Observable
final class PictureDraft {
    /// Size of the result. Changing it converts the big picture again.
    var target: PixelTarget = .full { didSet { if target != oldValue { reconvert() } } }
    var options = ConversionOptions() { didSet { if options != oldValue { reconvert() } } }
    /// Name used when saving.
    var name = ""

    private(set) var source: SourceBitmap?
    private(set) var buffer: PixelBuffer?
    /// The user changed single pixels after the last conversion.
    private(set) var edited = false
    private(set) var prompt = ""
    private(set) var notes: [String] = []
    private(set) var historyID: String?
    private(set) var canUndo = false

    @ObservationIgnored private var undoStack: [PixelBuffer] = []
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var dirty = false

    /// A big picture (from an image model or a file): convert it with the usual settings for the size.
    func show(source: SourceBitmap, target: PixelTarget, prompt: String, name: String, options: ConversionOptions? = nil) {
        loading = true
        self.source = source
        self.target = target
        self.options = options ?? .preferred(for: target)
        self.prompt = prompt
        self.name = name
        notes = []
        historyID = nil
        loading = false
        clearUndo()
        buffer = ImageConversion.convert(source, to: target, options: self.options)
        edited = false
        dirty = false
    }

    /// Ready pixels (drawn by a text model).
    func show(pixels: PixelBuffer, prompt: String, name: String, notes: [String] = []) {
        loading = true
        source = nil
        if let match = PixelTarget.allCases.first(where: { $0.width == pixels.width && $0.height == pixels.height }) { target = match }
        loading = false
        buffer = pixels
        self.prompt = prompt
        self.name = name
        self.notes = notes
        historyID = nil
        clearUndo()
        edited = false
        dirty = false
    }

    /// A result from the history, exactly as it was left.
    func show(item: AIHistoryItem, store: AIHistoryStore) {
        guard let pixels = store.buffer(item.id) else { return }
        loading = true
        source = item.hasSource ? store.source(item.id) : nil
        target = item.target
        if let saved = item.options { options = saved }
        loading = false
        buffer = pixels
        prompt = item.prompt
        name = Self.suggestedName(item.prompt)
        notes = []
        historyID = item.id
        clearUndo()
        edited = false
        dirty = false
    }

    func remember(in store: AIHistoryStore, origin: String, model: String = "", method: PictureMethod? = nil) {
        guard let buffer else { return }
        historyID = store.add(buffer, source: source, prompt: prompt, target: target, origin: origin, model: model, method: method,
                              options: source == nil ? nil : options).id
        dirty = false
    }

    /// Writes hand edits and changed settings to the history entry, so they are not lost with the next picture.
    func flush(to store: AIHistoryStore) {
        guard dirty, let historyID, let buffer else { return }
        store.update(historyID, buffer: buffer, options: source == nil ? nil : options)
        dirty = false
    }

    private func reconvert() {
        guard !loading, let source else { return }
        if edited, let buffer { push(buffer) }
        buffer = ImageConversion.convert(source, to: target, options: options)
        edited = false
        dirty = true
    }

    // MARK: Editing single pixels

    /// Call once before a stroke, so undo brings back the picture as it was before it.
    func beginStroke() {
        if let buffer { push(buffer) }
    }

    func paint(x: Int, y: Int, _ color: RGBA) {
        guard var b = buffer, x >= 0, y >= 0, x < b.width, y < b.height, b[x, y] != color else { return }
        b[x, y] = color
        buffer = b
        edited = true
        dirty = true
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        buffer = last
        canUndo = !undoStack.isEmpty
        dirty = true
    }

    private func push(_ buffer: PixelBuffer) {
        if undoStack.last == buffer { return }
        undoStack.append(buffer)
        if undoStack.count > 30 { undoStack.removeFirst() }
        canUndo = true
    }

    private func clearUndo() {
        undoStack = []
        canUndo = false
    }

    /// The colors in the picture, most used first.
    var palette: [RGBA] {
        guard let buffer else { return [] }
        var counts: [RGBA: Int] = [:]
        for p in buffer.pixels where p.a > 0 && (p.r > 8 || p.g > 8 || p.b > 8) { counts[RGBA(p.r, p.g, p.b), default: 0] += 1 }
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

    /// Saves the pictures and returns the widget (not yet saved to the library).
    @MainActor static func widget(name: String, pieces: [Piece]) -> WidgetDefinition {
        let title = name.trimmingCharacters(in: .whitespaces).isEmpty ? "Картинка" : name.trimmingCharacters(in: .whitespaces)
        var widget = WidgetDefinition(id: WidgetLibrary.shared.newID(for: title), name: title)
        widget.category = "Картинки"
        widget.summary = "Картинка «\(title)»."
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
            case .picture: "Картинка"
            case .widget: "Виджет"
            case .importing: "Импорт"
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
        let provider = settings.provider(id)
        pictureStatus = "Отправляем запрос…"
        pictureStarted = Date()
        pictureTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.pictureStatus = nil
                self.pictureStarted = nil
            }
            do {
                switch method {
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
                        throw AIError(kind: .badAnswer, message: "Модель прислала файл, который не открывается как картинка.", hint: "Попробуйте ещё раз.")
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
        widgetStatus = "Отправляем запрос…"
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
            importError = "Не удалось прочитать файл «\(url.lastPathComponent)»."
            return false
        }
        return importData(data, name: url.deletingPathExtension().lastPathComponent)
    }

    @discardableResult
    func importData(_ data: Data, name: String) -> Bool {
        guard let source = SourceBitmap(data: data) else {
            importError = "«\(name)» не открывается как картинка. Подойдут PNG, JPEG, GIF, HEIC, WebP, TIFF."
            return false
        }
        imported.flush(to: history)
        importError = nil
        actionNote = nil
        imported.show(source: source, target: imported.target, prompt: name, name: PictureDraft.suggestedName(name))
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
        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = board.data(forType: type), importData(data, name: "из буфера") { return }
        }
        if let image = NSImage(pasteboard: board), let data = image.tiffRepresentation, importData(data, name: "из буфера") { return }
        importError = "В буфере обмена нет картинки. Скопируйте картинку или файл с картинкой и нажмите ещё раз."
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
            let name = provider.suggestedName ?? "картинка"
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
        let frame = buffer.flattened().centered(width: PageRenderer.width, height: PageRenderer.height, fill: .black)
        ScreenEngine.shared.notify(frame: frame, seconds: 10)
        actionNote = ScreenEngine.shared.enabled ? "Картинка на баре на 10 секунд."
                                                  : "Отправка экрана на бар выключена, поэтому картинка видна только в предпросмотре экрана. Включите отправку в разделе экрана."
    }

    func saveAsPicture(_ draft: PictureDraft) {
        guard let buffer = draft.buffer else { return }
        draft.flush(to: history)
        let id = AssetStore.shared.save(buffer, name: draft.name)
        actionNote = "Сохранено как картинка «\(id)». В редакторе виджетов выберите её в слое «Картинка»."
    }

    func saveAsIcon(_ draft: PictureDraft) {
        guard let buffer = draft.buffer else { return }
        draft.flush(to: history)
        let name = draft.name.trimmingCharacters(in: .whitespaces).isEmpty ? "icon" : draft.name.trimmingCharacters(in: .whitespaces)
        IconLibrary.shared.saveCustom(PixelIcon(buffer: buffer), name: name)
        actionNote = "Сохранено как значок «\(name)». Он появился в списке значков."
    }

    func makeWidget(_ draft: PictureDraft) {
        guard let buffer = draft.buffer else { return }
        draft.flush(to: history)
        let pieces = PictureWidgetBuilder.pieces(buffer: buffer, source: draft.source, options: draft.options)
        let widget = PictureWidgetBuilder.widget(name: draft.name, pieces: pieces)
        WidgetLibrary.shared.save(widget)
        actionNote = "Виджет «\(widget.name)» сохранён в библиотеку, раздел «Картинки»."
    }
}
