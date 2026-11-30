import AVFoundation
import AppKit
import Observation

/// The heart of the Music module: owns the audio pipeline, turns its analysis into lamp colors and bar frames,
/// and keeps the user's settings. Everything here runs on the main actor; audio work happens inside `AudioPipeline`.
@Observable
final class MusicEngine {
    static let shared = MusicEngine()

    /// What the state line on the "Музыка" screen says.
    enum Phase: Equatable {
        /// Not listening.
        case off
        /// The audio device is being opened.
        case starting
        /// The system is asking the user about the microphone.
        case waitingPermission
        /// The device is open, but not one sample of sound has arrived yet.
        case waitingForSound
        /// Sound is arriving.
        case listening
        /// There was sound, now it is quiet.
        case silent
        /// The user (or the system) refused access. The text says what to allow and where.
        case denied(String)
        /// Something else went wrong. The text says what and what to do.
        case failed(String)
    }

    /// Which system permission the current problem is about, so the screen can offer the right settings page.
    enum PermissionHelp: Equatable {
        case none, systemAudio, microphone
    }

    /// Seconds of silence after which the lamps go back to how they were.
    static let lightsIdleAfter = 8.0
    /// Seconds of silence after which the bar's screen goes back to its pages.
    static let screenIdleAfter = 5.0

    var settings: MusicSettings = MusicEngine.loadSettings() {
        didSet { if settings != oldValue { settingsChanged(from: oldValue) } }
    }

    private(set) var phase: Phase = .off
    private(set) var permissionHelp: PermissionHelp = .none
    /// Input devices the user can pick.
    private(set) var inputs: [AudioDeviceInfo] = []
    /// The newest analysis, refreshed about twenty times a second while listening. For meters.
    private(set) var live = AudioFeatures()
    /// True for about 120 ms after every beat.
    private(set) var beatOn = false
    /// What the visualiser draws right now (shown on the bar only when the switch is on).
    private(set) var preview = PixelBuffer(width: Visualizer.width, height: Visualizer.height, fill: .black)
    /// Lamp id → the color the effect gives it right now.
    private(set) var lampLook: [String: RGBA] = [:]
    /// The lamps are being driven right now.
    private(set) var lightsRunning = false

    /// The user wants to listen (start was pressed and stop was not).
    var isOn: Bool { capturing || phase == .waitingPermission }

    // MARK: Private state

    @ObservationIgnored private lazy var pipeline = AudioPipeline { [weak self] event in
        Task { @MainActor in self?.handle(event) }
    }
    /// `pipeline.start` was called and `stop` was not.
    @ObservationIgnored private var capturing = false
    /// The audio device reported that it runs.
    @ObservationIgnored private var captureUp = false
    @ObservationIgnored private var upSince = 0.0
    @ObservationIgnored private var stalled = false
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var inputsTask: Task<Void, Never>?

    @ObservationIgnored private var current = AudioFeatures()
    @ObservationIgnored private var show = LightShow()
    @ObservationIgnored private var visualizer = Visualizer()
    @ObservationIgnored private var frame = PixelBuffer(width: Visualizer.width, height: Visualizer.height, fill: .black)
    @ObservationIgnored private var paletteColors: [RGBA] = Palette.builtin[0].rgba
    @ObservationIgnored private var lastTick = 0.0
    @ObservationIgnored private var lastPublish = 0.0

    @ObservationIgnored private var showActive = false
    /// Lamps we have switched on for the show.
    @ObservationIgnored private var prepared: Set<String> = []
    /// How the lamps looked before the show, for lamps that leave it half-way.
    @ObservationIgnored private var before: [String: LightState] = [:]
    @ObservationIgnored private var restoredAt = -1000.0

    private init() {
        configureShow()
    }

    private static func loadSettings() -> MusicSettings {
        Storage.load(MusicSettings.self, from: MusicSettings.fileName) ?? MusicSettings()
    }

    /// Tests are hosted by the app itself; they must never open the audio tap or touch the lamps.
    static var isUnderTest: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil || env["XCTestSessionIdentifier"] != nil
    }

    // MARK: Entry points

    /// Called once when the app starts. Listening resumes only if the user left it on.
    func launch() {
        ScreenEngine.shared.takeover = { [weak self] _ in self?.takeoverFrame() }
        syncScreen()
        guard !Self.isUnderTest else { return }
        if settings.startedOnce, settings.listening, settings.resumeOnLaunch { begin() }
    }

    /// Called when the app quits: gives the lamps and the audio tap back. The saved "listening" switch is kept.
    func shutdown() {
        end()
        ScreenEngine.shared.takeover = nil
        if saveTask != nil { saveNow() }
    }

    /// Waits until the lamps really got their old look back. For the quit path, where the app would exit too soon.
    func settle() async {
        let since = ProcessInfo.processInfo.systemUptime - restoredAt
        guard since < 1 else { return }
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// The user pressed "Слушать".
    func start() {
        ScreenEngine.shared.allowGuest()
        settings.startedOnce = true
        settings.listening = true
        begin()
    }

    /// The user pressed "Остановить".
    func stop() {
        settings.listening = false
        end()
    }

    func toggle() {
        if isOn { stop() } else { start() }
    }

    func refreshInputs() {
        let found = AudioHardware.inputs()
        if found != inputs { inputs = found }
    }

    /// The newest analysis for data sources: zeros when not listening.
    func featuresNow() -> AudioFeatures {
        guard capturing, captureUp else { return AudioFeatures() }
        return pipeline.features()
    }

    var isListening: Bool { capturing && captureUp }

    /// A readable name of the chosen source.
    var sourceTitle: String {
        if settings.usesSystemSound { return L("звук Mac") }
        if let uid = settings.inputUID { return inputs.first { $0.uid == uid }?.name ?? L("выбранный вход") }
        return L("вход по умолчанию")
    }

    // MARK: Starting and stopping the capture

    private func begin() {
        guard !capturing else { return }
        refreshInputs()
        if settings.usesSystemSound {
            open()
            return
        }
        // Any input device counts as a microphone for the system.
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            open()
        case .notDetermined:
            setPhase(.waitingPermission, help: .microphone)
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor in
                    guard let self, self.phase == .waitingPermission, self.settings.listening, !self.settings.usesSystemSound else { return }
                    if granted { self.open() } else { self.microphoneDenied() }
                }
            }
        default:
            microphoneDenied()
        }
    }

    private func microphoneDenied() {
        setPhase(.denied(L("Нет доступа к микрофону. Откройте Системные настройки → Конфиденциальность и безопасность → Микрофон и включите BusyPeasy. Или выберите источник «Звук Mac».")),
                 help: .microphone)
    }

    private func open() {
        capturing = true
        captureUp = false
        stalled = false
        setPhase(.starting, help: .none)
        pipeline.start(settings.usesSystemSound ? .system : .input(uid: settings.inputUID))
        startLoop()
    }

    private func end() {
        loop?.cancel()
        loop = nil
        if showActive { endShow() }
        if capturing {
            capturing = false
            captureUp = false
            pipeline.stop()
        }
        current = AudioFeatures()
        show.reset()
        visualizer = Visualizer()
        frame = PixelBuffer(width: Visualizer.width, height: Visualizer.height, fill: .black)
        live = AudioFeatures()
        beatOn = false
        preview = frame
        lampLook = [:]
        setPhase(.off, help: .none)
    }

    private func handle(_ event: AudioCapture.Event) {
        switch event {
        case .devicesChanged:
            // one change arrives as a burst of notifications
            inputsTask?.cancel()
            inputsTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                self?.refreshInputs()
            }
        case .running:
            guard capturing else { return }
            captureUp = true
            stalled = false
            upSince = ProcessInfo.processInfo.systemUptime
        case .stalled:
            guard capturing else { return }
            stalled = true
        case .failed(let failure):
            guard capturing else { return }
            captureUp = false
            switch failure.kind {
            case .tapRefused:
                setPhase(.denied(failure.message + L(" Разрешите BusyPeasy слушать звук: Системные настройки → Конфиденциальность и безопасность → Запись экрана и системного аудио → «Только запись системного аудио». Потом нажмите «Слушать» ещё раз. Можно и выбрать другой источник — вход звука.")),
                         help: .systemAudio)
            case .noDevice:
                // the capture keeps watching the devices and starts by itself when one appears
                setPhase(.failed(failure.message), help: .none)
            case .format, .system:
                setPhase(.failed(failure.message + L(" Остановите и запустите снова; если не помогло, выберите другой источник.")), help: .none)
            }
        }
    }

    private func setPhase(_ new: Phase, help: PermissionHelp) {
        if phase != new { phase = new }
        if permissionHelp != help { permissionHelp = help }
    }

    // MARK: The loop

    private func startLoop() {
        guard loop == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private func tick() {
        guard capturing else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let dt = max(0, min(0.5, now - lastTick))
        lastTick = now
        let f = captureUp ? pipeline.features(at: now) : AudioFeatures()
        current = f

        if captureUp {
            if f.heardSignal {
                if settings.usesSystemSound, !settings.tapHeardSound { settings.tapHeardSound = true }
                setPhase(f.silentFor > 2 ? .silent : .listening, help: .none)
            } else if stalled, f.stamp == 0 {
                setPhase(.failed(L("Система перестала присылать звук. Пробую подключиться снова; если не поможет, остановите и запустите ещё раз.")), help: .none)
            } else if now - upSince > 2.5 {
                setPhase(.waitingForSound, help: settings.usesSystemSound ? .systemAudio : .microphone)
            } else {
                setPhase(.starting, help: .none)
            }
        }

        // Lamps: the show starts when there is sound and ends after a pause, so a silent Mac does not keep the room dark.
        let lamps = participants()
        let wanted = settings.lightsOn && !lamps.effect.isEmpty && captureUp && f.heardSignal
            && (showActive ? f.silentFor < Self.lightsIdleAfter : !f.isSilent)
        if wanted, !showActive { beginShow() }
        if !wanted, showActive { endShow() }
        if showActive { follow(lamps.lights) }
        let updates = show.tick(f, now: now, lamps: lamps.effect)
        if showActive {
            LightShow.deliver(updates, to: lamps.lights) { LightsModel.shared.driver(for: $0) }
        }

        frame = visualizer.render(f, style: settings.visualizerStyle, palette: paletteColors, sinceBeat: f.sinceBeat(at: now), dt: dt)

        if now - lastPublish >= 0.05 {
            lastPublish = now
            if live != f { live = f }
            let beat = f.beatCount > 0 && f.sinceBeat(at: now) < AudioSource.beatHold
            if beatOn != beat { beatOn = beat }
            if preview != frame { preview = frame }
            var look: [String: RGBA] = [:]
            for lamp in show.current { look[lamp.id] = lamp.shown }
            if lampLook != look { lampLook = look }
        }
    }

    /// What the bar should show instead of its pages, or nil to leave the pages alone.
    private func takeoverFrame() -> PixelBuffer? {
        guard settings.visualizer, capturing, captureUp else { return nil }
        guard current.heardSignal, current.silentFor < Self.screenIdleAfter else { return nil }
        return frame
    }

    // MARK: Lamps

    /// Lamps that take part right now, in the user's order.
    private func participants() -> (effect: [EffectLamp], lights: [String: Light]) {
        let model = LightsModel.shared
        var byID: [String: Light] = [:]
        for light in model.activeLights where settings.lamp(light.id).on && model.online.contains(light.id) {
            byID[light.id] = light
        }
        let ordered = settings.ordered(model.lights.map(\.id).filter { byID[$0] != nil })
        let effect = ordered.map { id -> EffectLamp in
            let s = settings.lamp(id)
            return EffectLamp(id: id, band: s.band, floor: s.floor / 100, ceiling: s.ceiling / 100)
        }
        return (effect, byID)
    }

    private func beginShow() {
        let model = LightsModel.shared
        model.remember()
        model.effectRunning = true
        before = model.states
        prepared = []
        show.reset()
        configureShow()
        showActive = true
        lightsRunning = true
    }

    private func endShow() {
        let model = LightsModel.shared
        showActive = false
        lightsRunning = false
        prepared = []
        before = [:]
        model.effectRunning = false
        model.restore()
        restoredAt = ProcessInfo.processInfo.systemUptime
    }

    /// Switches on lamps that joined the show and gives back the ones that left it.
    private func follow(_ lights: [String: Light]) {
        let model = LightsModel.shared
        for (id, light) in lights where !prepared.contains(id) {
            prepared.insert(id)
            if before[id] == nil { before[id] = model.states[id] }
            guard let driver = model.driver(for: light) else { continue }
            // `stream` only changes the color, so the lamp must be on and at full brightness; the effect dims with color.
            Task {
                try? await driver.apply(.power(true), to: light)
                try? await driver.apply(.brightness(100), to: light)
            }
        }
        for id in prepared where lights[id] == nil {
            prepared.remove(id)
            show.limiter.forget(id)
            if let state = before[id] { Task { await model.apply(state, to: id) } }
        }
    }

    private func configureShow() {
        paletteColors = settings.palette.rgba
        show.engine.effect = settings.effect
        show.engine.palette = paletteColors
        show.engine.sensitivity = settings.sensitivity
        show.engine.smoothness = settings.smoothness
        show.engine.maxBrightness = max(0.05, min(1, settings.maxBrightness / 100))
    }

    // MARK: Settings

    /// Tells the screen how the music picture shares it with the pages.
    private func syncScreen() {
        let screen = ScreenEngine.shared
        let mode: ScreenEngine.GuestMode = settings.visualizerAsPage ? .page : .instead
        if screen.guestMode != mode { screen.guestMode = mode }
        if screen.guestSeconds != settings.visualizerPageSeconds { screen.guestSeconds = settings.visualizerPageSeconds }
    }

    private func settingsChanged(from old: MusicSettings) {
        configureShow()
        syncScreen()
        // switching the picture on again brings it back even if the user sent it away
        if settings.visualizer, !old.visualizer { ScreenEngine.shared.allowGuest() }
        scheduleSave()
        if settings.source != old.source, isOn {
            // listen to the new source at once
            end()
            begin()
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        Storage.save(settings, to: MusicSettings.fileName)
    }

    // MARK: Editing helpers for the screen

    func setLamp(_ id: String, _ change: (inout LampSettings) -> Void) {
        var lamp = settings.lamp(id)
        change(&lamp)
        lamp.floor = max(0, min(100, lamp.floor))
        lamp.ceiling = max(1, min(100, lamp.ceiling))
        if lamp.ceiling < lamp.floor { lamp.ceiling = lamp.floor }
        settings.lamps[id] = lamp
    }

    /// Moves a lamp one step earlier (−1) or later (+1) in the order the effects walk.
    func moveLamp(_ id: String, by step: Int) {
        var order = settings.ordered(LightsModel.shared.lights.map(\.id))
        guard let i = order.firstIndex(of: id) else { return }
        let j = i + step
        guard order.indices.contains(j) else { return }
        order.swapAt(i, j)
        settings.lampOrder = order
    }

    /// Copies the current palette into a new one the user can edit, and selects it.
    func duplicatePalette() {
        let source = settings.palette
        let number = settings.userPalettes.count + 1
        let copy = Palette(id: "user-" + UUID().uuidString, name: String(localized: "Моя палитра \(number)"), colors: source.colors)
        settings.userPalettes.append(copy)
        settings.paletteID = copy.id
    }

    func updatePalette(_ id: String, _ change: (inout Palette) -> Void) {
        guard let i = settings.userPalettes.firstIndex(where: { $0.id == id }) else { return }
        var palette = settings.userPalettes[i]
        change(&palette)
        if palette.colors.isEmpty { palette.colors = ["#FFFFFF"] }
        settings.userPalettes[i] = palette
    }

    func deletePalette(_ id: String) {
        settings.userPalettes.removeAll { $0.id == id }
        if settings.paletteID == id { settings.paletteID = Palette.builtin[0].id }
    }

    /// Opens the page of System Settings where the missing permission lives.
    func openPermissionSettings() {
        let anchor = permissionHelp == .microphone ? "Privacy_Microphone" : "Privacy_ScreenCapture"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Sound values for widgets: `audio.*`.
final class AudioSource: DataSource {
    /// How long `audio.beat` stays 1 after a beat, seconds.
    nonisolated static let beatHold = 0.12

    let prefix = "audio"
    let title = L("Музыка и звук")

    let tokens: [TokenInfo] = [
        TokenInfo("audio.on", L("1, пока BusyPeasy слушает звук"), "1"),
        TokenInfo("audio.level", L("Громкость, 0…100"), "62"),
        TokenInfo("audio.bass", L("Бас, 0…100"), "78"),
        TokenInfo("audio.mid", L("Середина, 0…100"), "54"),
        TokenInfo("audio.treble", L("Верхние частоты, 0…100"), "31"),
        TokenInfo("audio.beat", L("1 на мгновение после каждого бита"), "1"),
        TokenInfo("audio.bpm", L("Темп, ударов в минуту"), "124"),
        TokenInfo("audio.bands", L("Спектр: 24 полосы от баса к верхам (для спектра)"), ""),
        TokenInfo("audio.level.history", L("История громкости (для графика)"), ""),
    ]

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens where !t.sample.isEmpty { ctx.set(t.key, t.sample) }
        ctx.series["audio.bands"] = Self.sampleBands
        ctx.series["audio.level.history"] = Self.sampleHistory
        return ctx
    }

    /// A spectrum that looks like music: strong bass, a bump in the middle, falling highs.
    nonisolated static let sampleBands: [Double] = (0..<AudioFeatures.bandCount).map { i in
        let x = Double(i) / Double(AudioFeatures.bandCount - 1)
        let shape = 0.85 * exp(-pow((x - 0.12) / 0.16, 2)) + 0.55 * exp(-pow((x - 0.5) / 0.2, 2)) + 0.3 * (1 - x)
        let ripple = 0.12 * sin(Double(i) * 2.1)
        return max(0.05, min(1, shape + ripple))
    }

    /// Loudness with a beat in it.
    nonisolated static let sampleHistory: [Double] = (0..<AudioFeatures.historyCount).map { i in
        let swell = 55 + 18 * sin(Double(i) / 9)
        let kick = i % 5 == 0 ? 22.0 : 0
        return max(0, min(100, swell + kick + Double((i * 37) % 11)))
    }

    func now(params: [String: String]) -> DataContext? {
        let engine = MusicEngine.shared
        return Self.context(engine.featuresNow(), on: engine.isListening, now: ProcessInfo.processInfo.systemUptime)
    }

    /// The widget values for one analysis snapshot. `now` is on the `ProcessInfo.systemUptime` clock.
    nonisolated static func context(_ f: AudioFeatures, on: Bool, now: Double) -> DataContext {
        func percent(_ value: Float) -> Double { Double(max(0, min(1, value))) * 100 }
        var ctx = DataContext()
        ctx.set("audio.on", on ? 1 : 0)
        ctx.set("audio.level", on ? percent(f.level) : 0)
        ctx.set("audio.bass", on ? percent(f.bass) : 0)
        ctx.set("audio.mid", on ? percent(f.mid) : 0)
        ctx.set("audio.treble", on ? percent(f.treble) : 0)
        let beat = on && f.beatCount > 0 && f.sinceBeat(at: now) < beatHold
        ctx.set("audio.beat", beat ? 1 : 0)
        ctx.set("audio.bpm", on ? f.bpm : 0)
        var bands = [Double](repeating: 0, count: AudioFeatures.bandCount)
        var history = [Double](repeating: 0, count: AudioFeatures.historyCount)
        if on {
            for i in 0..<min(bands.count, f.bands.count) { bands[i] = Double(max(0, min(1, f.bands[i]))) }
            for i in 0..<min(history.count, f.levelHistory.count) { history[i] = percent(f.levelHistory[i]) }
        }
        ctx.series["audio.bands"] = bands
        ctx.series["audio.level.history"] = history
        return ctx
    }
}
