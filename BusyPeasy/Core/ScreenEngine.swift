import Foundation
import Observation

/// Decides what the BUSY Bar front screen shows and keeps it up to date:
/// renders the current page about ten times a second and sends a frame only when the picture changes.
@Observable
final class ScreenEngine {
    static let shared = ScreenEngine()

    /// A full-screen message that covers the page for a short time.
    struct Overlay: Equatable {
        var text: String
        var color = RGBA.white
        var background = RGBA.black
        var until: Date
        var frame: PixelBuffer?
        var animation: PixelAnimation?
        var started = Date()
    }

    var pages: [Page] = [] { didSet { if pages != oldValue { Storage.save(pages, to: "pages.json") } } }
    var currentIndex = 0 { didSet { pageShownAt = Date() } }

    /// Send frames to the bar. When off, the app only shows the preview.
    var enabled: Bool = UserDefaults.standard.object(forKey: "screen.enabled") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "screen.enabled")
            if !enabled { release() }
        }
    }
    /// Switch pages automatically.
    var rotate: Bool = UserDefaults.standard.object(forKey: "screen.rotate") as? Bool ?? true {
        didSet { UserDefaults.standard.set(rotate, forKey: "screen.rotate") }
    }
    /// Step aside while a BUSY session runs, so the bar shows its own timer.
    var yieldToBusy: Bool = UserDefaults.standard.object(forKey: "screen.yieldToBusy") as? Bool ?? true {
        didSet { UserDefaults.standard.set(yieldToBusy, forKey: "screen.yieldToBusy") }
    }

    /// What is (or would be) on the screen now.
    private(set) var frame = PixelBuffer(width: PageRenderer.width, height: PageRenderer.height, fill: .black)
    private(set) var status = "Экран не отправляется на бар."
    private(set) var sending = false
    private(set) var overlay: Overlay?

    /// Something that draws the whole screen instead of pages while it returns a frame (the music visualizer).
    @ObservationIgnored var takeover: ((Double) -> PixelBuffer?)?

    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastSent: PixelBuffer?
    @ObservationIgnored private var pageShownAt = Date()
    @ObservationIgnored private var retryAfter = Date.distantPast
    @ObservationIgnored private var pendingLED: RGBA?
    @ObservationIgnored private var alertState: [String: (active: Bool, fired: Date)] = [:]
    @ObservationIgnored private var lastAlertCheck = Date.distantPast
    @ObservationIgnored private var holdsScreen = false
    @ObservationIgnored private let started = Date()

    private init() {
        pages = Storage.load([Page].self, from: "pages.json") ?? []
        if pages.isEmpty { pages = Self.starterPages() }
    }

    var currentPage: Page? { pages.indices.contains(currentIndex) ? pages[currentIndex] : nil }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    // MARK: Pages

    func show(pageID: String) {
        if let i = pages.firstIndex(where: { $0.id == pageID }) { currentIndex = i }
    }

    func next() { step(1) }
    func previous() { step(-1) }

    private func step(_ direction: Int) {
        let active = pages.indices.filter { pages[$0].enabled }
        guard !active.isEmpty else { return }
        let position = active.firstIndex(of: currentIndex) ?? (direction > 0 ? -1 : 0)
        currentIndex = active[(position + direction + active.count) % active.count]
    }

    /// Shows a message over everything for a few seconds, optionally with a sound and an LED blink.
    func notify(_ text: String, color: RGBA = .white, background: RGBA = .black, seconds: Double = 5, sound: String? = nil, led: RGBA? = nil) {
        overlay = Overlay(text: text, color: color, background: background, until: Date().addingTimeInterval(seconds))
        if let led { pendingLED = led }
        if let sound { SoundLibrary.shared.play(sound) }
    }

    /// Shows a picture over everything for a few seconds.
    func notify(frame: PixelBuffer, seconds: Double = 5, sound: String? = nil, led: RGBA? = nil) {
        overlay = Overlay(text: "", until: Date().addingTimeInterval(seconds), frame: frame)
        if let led { pendingLED = led }
        if let sound { SoundLibrary.shared.play(sound) }
    }

    /// Plays an animated picture over everything for a few seconds.
    func notify(animation: PixelAnimation, seconds: Double = 8, sound: String? = nil, led: RGBA? = nil) {
        overlay = Overlay(text: "", until: Date().addingTimeInterval(seconds), animation: animation)
        if let led { pendingLED = led }
        if let sound { SoundLibrary.shared.play(sound) }
    }

    func dismissOverlay() { overlay = nil }

    /// Blinks the bar's status LED with the next frame.
    func blinkLED(_ color: RGBA) {
        if enabled {
            pendingLED = color
            lastSent = nil
            return
        }
        // The bar takes an LED color only together with a drawing: show the current picture briefly, then give the screen back.
        let client = DeviceModel.shared.client
        let priority = DeviceModel.shared.priority
        let picture = frame
        Task {
            try? await client.drawFrame(picture, app: DeviceModel.appName, priority: priority, led: color)
            try? await Task.sleep(for: .seconds(3))
            if !self.enabled { try? await client.clear(app: DeviceModel.appName) }
        }
    }

    // MARK: Drawing

    func render(_ page: Page, time: Double) -> PixelBuffer {
        PageRenderer.render(page, library: { WidgetLibrary.shared.widget($0) },
                            context: { instance, widget in DataHub.shared.context(for: widget, params: instance.params) },
                            time: time)
    }

    private func tick() {
        let now = Date()
        let time = now.timeIntervalSince(started)

        if rotate, overlay == nil, let page = currentPage, now.timeIntervalSince(pageShownAt) >= max(2, page.duration) {
            if pages.filter(\.enabled).count > 1 { next() } else { pageShownAt = now }
        }
        if let page = currentPage, !page.enabled, pages.contains(where: \.enabled) { next() }

        var new: PixelBuffer
        if let o = overlay, o.until > now {
            if let animation = o.animation {
                new = Self.centered(animation.frame(at: now.timeIntervalSince(o.started)))
            } else {
                new = o.frame.map(Self.centered) ?? Self.messageFrame(o.text, color: o.color, background: o.background, time: time)
            }
        } else {
            if overlay != nil { overlay = nil }
            if let custom = takeover?(time) {
                new = custom
            } else if let page = currentPage {
                new = render(page, time: time)
            } else {
                new = PixelBuffer(width: PageRenderer.width, height: PageRenderer.height, fill: .black)
            }
        }
        new = new.flattened()
        if new != frame { frame = new }

        if now.timeIntervalSince(lastAlertCheck) >= 1 {
            lastAlertCheck = now
            checkAlerts(now)
        }

        guard enabled, ProcessInfo.processInfo.environment["BUSYPEASY_NO_SEND"] == nil else { return }
        let device = DeviceModel.shared
        if yieldToBusy, device.busy.isRunning, overlay == nil {
            if holdsScreen { release() }
            status = "Идёт сессия BUSY — экран отдан таймеру бара."
            return
        }
        guard !device.host.isEmpty else { status = "BUSY Bar не найден."; return }
        guard !sending, now >= retryAfter, new != lastSent || pendingLED != nil else { return }
        send(new)
    }

    private func send(_ buffer: PixelBuffer) {
        sending = true
        let device = DeviceModel.shared
        let client = device.client
        let priority = device.priority
        let led = pendingLED
        pendingLED = nil
        Task { [weak self] in
            do {
                try await client.drawFrame(buffer, app: DeviceModel.appName, priority: priority, led: led)
                self?.lastSent = buffer
                self?.holdsScreen = true
                self?.status = "На экране бара."
            } catch {
                self?.status = error.localizedDescription
                self?.retryAfter = Date().addingTimeInterval(3)
                self?.lastSent = nil
            }
            self?.sending = false
        }
    }

    /// Gives the screen back to the bar.
    func release() {
        lastSent = nil
        holdsScreen = false
        status = "Экран не отправляется на бар."
        let client = DeviceModel.shared.client
        Task { try? await client.clear(app: DeviceModel.appName) }
    }

    /// Runs when the app quits: waits a moment so the bar really gets the request.
    func releaseAndWait() async {
        guard holdsScreen else { return }
        holdsScreen = false
        try? await DeviceModel.shared.client.clear(app: DeviceModel.appName)
    }

    /// A picture of any size in the middle of a black 72×16 screen.
    static func centered(_ picture: PixelBuffer) -> PixelBuffer {
        if picture.width == PageRenderer.width, picture.height == PageRenderer.height { return picture }
        var out = PixelBuffer(width: PageRenderer.width, height: PageRenderer.height, fill: .black)
        out.blit(picture, x: (PageRenderer.width - picture.width) / 2, y: (PageRenderer.height - picture.height) / 2)
        return out
    }

    static func messageFrame(_ text: String, color: RGBA, background: RGBA, time: Double) -> PixelBuffer {
        var out = PixelBuffer(width: PageRenderer.width, height: PageRenderer.height, fill: background)
        // the biggest font that fits; longer text scrolls in a readable size
        for id in [FontID.huge, .large, .bold, .normal, .medium, .small] {
            let font = Fonts.font(id)
            let w = font.width(of: text)
            if w <= out.width {
                font.draw(text, into: &out, x: (out.width - w) / 2, y: (out.height - font.capHeight) / 2, color: color)
                return out
            }
        }
        var layer = Layer(kind: .text, x: 0, y: 3, w: out.width)
        layer.text = text
        layer.font = .bold
        layer.scroll = true
        layer.color = color.hex
        WidgetRenderer.draw(layer, into: &out, ctx: DataContext(), params: [:], time: time)
        return out
    }

    // MARK: Alerts

    private func checkAlerts(_ now: Date) {
        guard let page = currentPage else { return }
        for case let instance? in page.slots {
            guard let widget = WidgetLibrary.shared.widget(instance.widgetID), let alerts = widget.alerts, !alerts.isEmpty else { continue }
            let ctx = DataHub.shared.context(for: widget, params: instance.params)
            var params = widget.defaultParams
            params.merge(instance.params) { _, new in new }
            for alert in alerts {
                let key = instance.id + "/" + alert.id
                let active = Template.condition(alert.when, ctx, params: params)
                let previous = alertState[key]
                // fire on the change from false to true, not while it stays true
                if active, previous?.active != true, now.timeIntervalSince(previous?.fired ?? .distantPast) >= (alert.cooldown ?? 60) {
                    alertState[key] = (true, now)
                    if let sound = alert.sound, !sound.isEmpty { SoundLibrary.shared.play(sound) }
                    if let led = alert.led, let color = RGBA(hex: led) { blinkLED(color) }
                } else {
                    alertState[key] = (active, previous?.fired ?? .distantPast)
                }
            }
        }
    }

    // MARK: First launch

    static func starterPages() -> [Page] {
        func slot(_ id: String) -> WidgetInstance? {
            WidgetLibrary.shared.widget(id) == nil ? nil : WidgetInstance(widgetID: id)
        }
        var pages = [
            Page(name: "Часы", layout: .full, slots: [slot("clock.big")]),
            Page(name: "Время и погода", layout: .halves, slots: [slot("clock.simple"), slot("weather.now")]),
            Page(name: "Mac", layout: .thirds, slots: [slot("sys.cpu"), slot("sys.mem"), slot("sys.net")]),
        ]
        pages = pages.filter { $0.slots.contains { $0 != nil } }
        return pages.isEmpty ? [Page(name: "Страница 1", layout: .full, slots: [nil])] : pages
    }
}
