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
    private(set) var status = L("Экран не отправляется на бар.")
    /// A frame is on its way to the bar. Not observed: it flips on every frame.
    @ObservationIgnored private(set) var sending = false
    private(set) var overlay: Overlay?

    /// Who draws the screen right now. One owner at a time, in this order of importance:
    /// a message, the bar's own BUSY timer, the guest (music), the pages.
    enum Owner: Equatable {
        case pages, guest, message, timer
    }

    /// How the guest shares the screen with the pages.
    enum GuestMode: String, Codable, Sendable {
        /// Covers the pages while it has something to show; the pages come back when it stops.
        case instead
        /// One more page: takes its turn when pages are flipped.
        case page
    }

    private(set) var owner: Owner = .pages

    /// Something that draws the whole screen while it returns a frame: the music visualiser.
    /// The argument is seconds since start; nil means "nothing to show now".
    @ObservationIgnored var takeover: ((Double) -> PixelBuffer?)?
    var guestMode: GuestMode = .instead
    var guestName = L("Музыка")
    /// Seconds the guest stays on screen as a page.
    var guestSeconds = 20.0
    /// True while the guest has something to show (music is playing and its picture is switched on).
    private(set) var guestAvailable = false
    /// The user sent the guest away ("back to pages"); it may return the next time it starts.
    private(set) var guestDismissed = false
    /// The guest's turn in the page rotation.
    private(set) var onGuestPage = false

    /// Name of what is on screen, for status lines: a page name or the guest's name.
    var showingName: String {
        owner == .guest ? guestName : (currentPage?.name ?? "—")
    }

    /// Sends the guest away until it stops and starts again.
    func dismissGuest() {
        guestDismissed = true
        onGuestPage = false
        pageShownAt = Date()
    }

    /// Lets the guest in again after `dismissGuest()`.
    func allowGuest() { guestDismissed = false }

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
        // starter pages made while the app was in Russian keep their Russian names; translate the ones that are still the defaults
        if !Loc.isRussian {
            for i in pages.indices { pages[i].name = Loc.preset(pages[i].name) }
        }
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

    /// The user flips pages by hand. While music covers the pages, this also sends the music away.
    func next() { manualStep(1) }
    func previous() { manualStep(-1) }

    private func manualStep(_ direction: Int) {
        if owner == .guest, guestMode == .instead {
            dismissGuest()
            return
        }
        step(direction)
    }

    /// Moves through the enabled pages; in `.page` mode the guest is one more stop after the last page.
    private func step(_ direction: Int) {
        let active = pages.indices.filter { pages[$0].enabled }
        let guestStop = guestMode == .page && guestAvailable && !guestDismissed
        guard !active.isEmpty else {
            onGuestPage = guestStop
            pageShownAt = Date()
            return
        }
        if onGuestPage {
            onGuestPage = false
            currentIndex = direction > 0 ? active[0] : active[active.count - 1]
            return
        }
        let position = active.firstIndex(of: currentIndex) ?? (direction > 0 ? -1 : 0)
        let target = position + direction
        if guestStop, target < 0 || target >= active.count {
            onGuestPage = true
            pageShownAt = Date()
            return
        }
        currentIndex = active[(target + active.count) % active.count]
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

    /// One step of the engine: choose the owner, draw, send. Runs ten times a second; tests call it directly.
    func tick() {
        let now = Date()
        let time = now.timeIntervalSince(started)

        // The guest: is there something to show, and may it?
        let guestFrame = takeover?(time)
        if (guestFrame != nil) != guestAvailable { guestAvailable = guestFrame != nil }
        if guestFrame == nil {
            // it stopped by itself: forget that the user sent it away, and leave its page
            if guestDismissed { guestDismissed = false }
            if onGuestPage { onGuestPage = false; pageShownAt = now }
        }
        let guestCovers = guestFrame != nil && !guestDismissed && guestMode == .instead
        if guestMode != .page, onGuestPage { onGuestPage = false }

        if guestCovers {
            // pages wait: the current one starts its time again when the music ends
            pageShownAt = now
        } else if rotate, overlay == nil {
            let shownFor = now.timeIntervalSince(pageShownAt)
            let limit = onGuestPage ? max(3, guestSeconds) : max(2, currentPage?.duration ?? 15)
            if shownFor >= limit {
                let stops = pages.filter(\.enabled).count + (guestMode == .page && guestAvailable && !guestDismissed ? 1 : 0)
                if stops > 1 { step(1) } else { pageShownAt = now }
            }
        }
        if !onGuestPage, let page = currentPage, !page.enabled, pages.contains(where: \.enabled) { step(1) }

        var new: PixelBuffer
        if let o = overlay, o.until > now {
            if let animation = o.animation {
                new = Self.centered(animation.frame(at: now.timeIntervalSince(o.started)))
            } else {
                new = o.frame.map(Self.centered) ?? Self.messageFrame(o.text, color: o.color, background: o.background, time: time)
            }
        } else {
            if overlay != nil { overlay = nil }
            if let guestFrame, guestCovers || onGuestPage {
                new = guestFrame
            } else if let page = currentPage {
                new = render(page, time: time)
            } else {
                new = PixelBuffer(width: PageRenderer.width, height: PageRenderer.height, fill: .black)
            }
        }
        new = new.flattened()
        if new != frame { frame = new }
        let drawnBy: Owner = overlay != nil ? .message : (guestFrame != nil && (guestCovers || onGuestPage) ? .guest : .pages)

        if now.timeIntervalSince(lastAlertCheck) >= 1 {
            lastAlertCheck = now
            checkAlerts(now)
        }

        let device = DeviceModel.shared
        let timerOwns = yieldToBusy && device.busy.isRunning && overlay == nil
        let newOwner: Owner = timerOwns ? .timer : drawnBy
        if newOwner != owner { owner = newOwner }

        // Music that covers the pages is its own switch: it goes to the bar even when pages are not sent.
        let wanted = enabled || (drawnBy == .guest && guestMode == .instead)
        guard wanted, ProcessInfo.processInfo.environment["BUSYPEASY_NO_SEND"] == nil, !Self.isUnderTest else {
            if holdsScreen, !enabled { release() }
            return
        }
        if timerOwns {
            if holdsScreen { release() }
            setStatus(L("Идёт сессия BUSY — экран отдан таймеру бара."))
            return
        }
        guard !device.host.isEmpty else { setStatus(L("BUSY Bar не найден.")); return }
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
                self?.setStatus(self?.owner == .guest ? L("На экране бара — музыка.") : L("На экране бара."))
            } catch {
                self?.setStatus(error.localizedDescription)
                self?.retryAfter = Date().addingTimeInterval(3)
                self?.lastSent = nil
            }
            self?.sending = false
        }
    }

    /// Changes the status line only when the text is new, so views that show it are not redrawn for nothing.
    private func setStatus(_ text: String) {
        if status != text { status = text }
    }

    /// Gives the screen back to the bar.
    func release() {
        lastSent = nil
        guard holdsScreen || !Self.isUnderTest else { return }
        holdsScreen = false
        setStatus(L("Экран не отправляется на бар."))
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

    /// Tests are hosted by the app itself; they must never draw on the real bar.
    static let isUnderTest = NSClassFromString("XCTestCase") != nil

    static func starterPages() -> [Page] {
        func slot(_ id: String) -> WidgetInstance? {
            WidgetLibrary.shared.widget(id) == nil ? nil : WidgetInstance(widgetID: id)
        }
        var pages = [
            Page(name: L("Часы"), layout: .full, slots: [slot("clock.big")]),
            Page(name: L("Время и погода"), layout: .halves, slots: [slot("clock.simple"), slot("weather.now")]),
            Page(name: "Mac", layout: .thirds, slots: [slot("sys.cpu"), slot("sys.mem"), slot("sys.net")]),
        ]
        pages = pages.filter { $0.slots.contains { $0 != nil } }
        return pages.isEmpty ? [Page(name: L("Страница 1"), layout: .full, slots: [nil])] : pages
    }
}
