import CoreAudio
import Foundation
import os

/// An audio input the user can pick as the sound source.
nonisolated struct AudioDeviceInfo: Identifiable, Hashable, Sendable {
    var id: String { uid }
    var uid: String
    var name: String
}

/// Small typed wrappers over the Core Audio property calls.
nonisolated enum AudioHardware {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let unknown = AudioObjectID(kAudioObjectUnknown)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// A property with a fixed size (a number, an id, a stream format).
    static func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                         scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, initial: T) -> T? {
        var address = address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        var value = initial
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
        return status == noErr ? value : nil
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    static func devices() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: unknown, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let status = ids.withUnsafeMutableBytes { AudioObjectGetPropertyData(system, &address, 0, nil, &size, $0.baseAddress!) }
        guard status == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static func inputChannels(_ device: AudioObjectID) -> Int {
        var address = address(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr,
              size >= UInt32(MemoryLayout<UInt32>.size) else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    static var defaultOutput: AudioObjectID {
        value(system, kAudioHardwarePropertyDefaultOutputDevice, initial: unknown) ?? unknown
    }

    static var defaultInput: AudioObjectID {
        value(system, kAudioHardwarePropertyDefaultInputDevice, initial: unknown) ?? unknown
    }

    static func uid(_ device: AudioObjectID) -> String? { string(device, kAudioDevicePropertyDeviceUID) }
    static func name(_ device: AudioObjectID) -> String? { string(device, kAudioObjectPropertyName) }

    static func sampleRate(_ device: AudioObjectID) -> Double {
        value(device, kAudioDevicePropertyNominalSampleRate, initial: Float64(0)) ?? 0
    }

    static func device(uid: String) -> AudioObjectID? {
        devices().first { self.uid($0) == uid }
    }

    /// Everything that can record: microphones, line inputs, loopback drivers.
    static func inputs() -> [AudioDeviceInfo] {
        devices().compactMap { device in
            guard inputChannels(device) > 0, let uid = uid(device) else { return nil }
            return AudioDeviceInfo(uid: uid, name: name(device) ?? uid)
        }
    }

    /// "'what'" for the four-letter codes Core Audio uses as errors, a number otherwise.
    static func describe(_ status: OSStatus) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8((UInt32(bitPattern: status) >> $0) & 0xFF) }
        if bytes.allSatisfy({ $0 >= 32 && $0 < 127 }) { return "«\(String(decoding: bytes, as: UTF8.self))»" }
        return String(status)
    }
}

/// Listens to what the Mac plays (a Core Audio process tap) or to an input device, and pushes mono samples into a ring.
///
/// Threads: every call that touches Core Audio objects runs on `queue`. The IO block runs on the device's real-time
/// thread and only touches the ring. Events are reported from `queue`.
nonisolated final class AudioCapture: @unchecked Sendable {
    enum Source: Sendable, Equatable {
        /// Everything the Mac plays.
        case system
        /// An input device by UID; nil = the default input.
        case input(uid: String?)
    }

    struct Failure: Error, Sendable, Equatable {
        enum Kind: Sendable { case tapRefused, noDevice, format, system }
        var kind: Kind
        /// Russian, for the state line.
        var message: String
    }

    enum Event: Sendable {
        /// Audio is flowing (or about to) at this sample rate.
        case running(sampleRate: Double, source: Source)
        case failed(Failure)
        /// The system stopped calling us although the device is open.
        case stalled
        /// Devices were plugged, unplugged or the default device changed.
        case devicesChanged
    }

    let ring: AudioRing
    private let onEvent: @Sendable (Event) -> Void
    private let queue = DispatchQueue(label: "dev.mooexe.busypeasy.audio.capture", qos: .userInitiated)

    // Everything below is used on `queue` only.
    private var source: Source?
    private var tapID = AudioHardware.unknown
    private var aggregateID = AudioHardware.unknown
    private var ioDevice = AudioHardware.unknown
    private var ioProc: AudioDeviceIOProcID?
    /// What we were attached to when capture started; a change means "open again".
    private var route = Route()
    /// Second way to build the tap device: with the output device inside it as the clock.
    private var withOutputDevice = false

    private typealias Listener = @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void
    private var systemListener: Listener?
    private var deviceListener: Listener?
    private var listenedDevice = AudioHardware.unknown
    private var watchdog: DispatchSourceTimer?
    private var seenCallbacks = 0
    private var idleSeconds = 0
    private var pendingCheck: DispatchWorkItem?

    private struct Route: Equatable {
        var device = AudioHardware.unknown
        var sampleRate = 0.0
    }

    private static let systemSelectors = [kAudioHardwarePropertyDefaultOutputDevice,
                                          kAudioHardwarePropertyDefaultInputDevice,
                                          kAudioHardwarePropertyDevices]
    private static let deviceSelectors = [kAudioDevicePropertyNominalSampleRate, kAudioDevicePropertyDeviceIsAlive]

    init(ring: AudioRing, onEvent: @escaping @Sendable (Event) -> Void) {
        self.ring = ring
        self.onEvent = onEvent
    }

    /// Starts (or restarts with another source). Returns at once; the result arrives as an event.
    func start(_ source: Source) {
        queue.async { [self] in
            self.source = source
            withOutputDevice = false
            listenToSystem()
            open()
        }
    }

    /// Stops and releases the tap and every Core Audio object. Returns when it is done.
    func stop() {
        queue.sync {
            source = nil
            pendingCheck?.cancel()
            pendingCheck = nil
            close()
            unlistenToSystem()
        }
    }

    // MARK: Opening

    private func open() {
        guard let source else { return }
        close()
        do {
            let rate: Double
            switch source {
            case .system:
                do {
                    rate = try openSystemTap()
                } catch let failure as Failure where failure.kind != .tapRefused && !withOutputDevice {
                    // the simple device did not work; try the one clocked by the output device
                    close()
                    withOutputDevice = true
                    rate = try openSystemTap()
                }
            case .input(let uid):
                rate = try openInput(uid: uid)
            }
            route = currentRoute(for: source)
            listen(to: route.device)
            startWatchdog()
            onEvent(.running(sampleRate: rate, source: source))
        } catch let failure as Failure {
            close()
            onEvent(.failed(failure))
        } catch {
            close()
            onEvent(.failed(Failure(kind: .system, message: String(localized: "Не удалось начать слушать: \(error.localizedDescription)"))))
        }
    }

    /// A global tap on everything the Mac plays, inside a private aggregate device we can read from.
    private func openSystemTap() throws -> Double {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.name = "BusyPeasy"
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var tap = AudioHardware.unknown
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr, tap != AudioHardware.unknown else {
            throw Failure(kind: .tapRefused, message: String(localized: "Система не дала доступ к звуку Mac (ошибка \(AudioHardware.describe(status)))."))
        }
        tapID = tap

        guard let format = AudioHardware.value(tap, kAudioTapPropertyFormat, initial: AudioStreamBasicDescription()) else {
            throw Failure(kind: .system, message: L("Система не сообщила формат звука Mac."))
        }
        guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32, format.mChannelsPerFrame > 0 else {
            throw Failure(kind: .format, message: L("Звук Mac идёт в формате, который BusyPeasy не умеет разбирать."))
        }
        let tapUID = AudioHardware.string(tap, kAudioTapPropertyUID) ?? description.uuid.uuidString

        var composition: [String: Any] = [
            kAudioAggregateDeviceNameKey: L("BusyPeasy: звук Mac"),
            kAudioAggregateDeviceUIDKey: "dev.mooexe.busypeasy.tap." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUID, kAudioSubTapDriftCompensationKey: withOutputDevice]],
        ]
        if withOutputDevice {
            guard let outputUID = AudioHardware.uid(AudioHardware.defaultOutput) else {
                throw Failure(kind: .noDevice, message: L("На Mac нет устройства вывода звука."))
            }
            composition[kAudioAggregateDeviceMainSubDeviceKey] = outputUID
            composition[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: outputUID]]
        }
        var aggregate = AudioHardware.unknown
        status = AudioHardwareCreateAggregateDevice(composition as CFDictionary, &aggregate)
        guard status == noErr, aggregate != AudioHardware.unknown else {
            throw Failure(kind: .system, message: String(localized: "Не удалось создать устройство для записи звука Mac (ошибка \(AudioHardware.describe(status)))."))
        }
        aggregateID = aggregate

        // A new aggregate device needs a moment before its streams exist.
        var channels = 0
        for _ in 0..<20 {
            channels = AudioHardware.inputChannels(aggregate)
            if channels > 0 { break }
            usleep(50_000)
        }
        guard channels > 0 else {
            throw Failure(kind: .system, message: L("Устройство записи звука Mac получилось без входа."))
        }

        // With the output device inside, its own inputs (a headset microphone) come first; the tap's buffers are last.
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        let tapBuffers = interleaved ? 1 : Int(format.mChannelsPerFrame)
        try startIO(on: aggregate, tail: withOutputDevice ? tapBuffers : 0)

        let rate = AudioHardware.sampleRate(aggregate)
        return rate > 0 ? rate : format.mSampleRate
    }

    private func openInput(uid: String?) throws -> Double {
        let device: AudioObjectID
        if let uid {
            guard let found = AudioHardware.device(uid: uid) else {
                throw Failure(kind: .noDevice, message: L("Выбранное устройство ввода отключено. Подключите его или выберите другой источник."))
            }
            device = found
        } else {
            device = AudioHardware.defaultInput
            guard device != AudioHardware.unknown else {
                throw Failure(kind: .noDevice, message: L("На Mac нет устройства ввода звука. Подключите микрофон или выберите «Звук Mac»."))
            }
        }
        guard AudioHardware.inputChannels(device) > 0 else {
            throw Failure(kind: .noDevice, message: L("У выбранного устройства нет входа звука."))
        }
        try startIO(on: device, tail: 0)
        let rate = AudioHardware.sampleRate(device)
        return rate > 0 ? rate : 48000
    }

    /// Registers the IO block and starts the device. The block runs on the real-time audio thread:
    /// it copies samples into the ring and does nothing else.
    private func startIO(on device: AudioObjectID, tail: Int) throws {
        let ring = ring
        let block: AudioDeviceIOBlock = { _, input, _, output, _ in
            ring.append(input, tail: tail)
            // We never play anything: hand back silence if the device also has outputs.
            let buffers = UnsafeMutableAudioBufferListPointer(output)
            var index = 0
            while index < buffers.count {
                if let data = buffers[index].mData { memset(data, 0, Int(buffers[index].mDataByteSize)) }
                index += 1
            }
        }
        var proc: AudioDeviceIOProcID?
        var status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil, block)
        guard status == noErr, let proc else {
            throw Failure(kind: .system, message: String(localized: "Не удалось подключиться к звуку (ошибка \(AudioHardware.describe(status)))."))
        }
        ioDevice = device
        ioProc = proc
        status = AudioDeviceStart(device, proc)
        guard status == noErr else {
            throw Failure(kind: .system, message: String(localized: "Звуковое устройство не запустилось (ошибка \(AudioHardware.describe(status)))."))
        }
    }

    /// Stops IO and destroys what `open` made, in the reverse order. Safe to call when nothing is open.
    private func close() {
        watchdog?.cancel()
        watchdog = nil
        unlistenToDevice()
        if let proc = ioProc, ioDevice != AudioHardware.unknown {
            AudioDeviceStop(ioDevice, proc)
            AudioDeviceDestroyIOProcID(ioDevice, proc)
        }
        ioProc = nil
        ioDevice = AudioHardware.unknown
        if aggregateID != AudioHardware.unknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioHardware.unknown
        }
        if tapID != AudioHardware.unknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioHardware.unknown
        }
    }

    // MARK: Following device changes

    private func currentRoute(for source: Source) -> Route {
        let device: AudioObjectID
        switch source {
        case .system: device = AudioHardware.defaultOutput
        case .input(let uid): device = uid.flatMap { AudioHardware.device(uid: $0) } ?? (uid == nil ? AudioHardware.defaultInput : AudioHardware.unknown)
        }
        return Route(device: device, sampleRate: device == AudioHardware.unknown ? 0 : AudioHardware.sampleRate(device))
    }

    private func listenToSystem() {
        guard systemListener == nil else { return }
        let listener: Listener = { [weak self] _, _ in self?.somethingChanged() }
        for selector in Self.systemSelectors {
            var address = AudioHardware.address(selector)
            AudioObjectAddPropertyListenerBlock(AudioHardware.system, &address, queue, listener)
        }
        systemListener = listener
    }

    private func unlistenToSystem() {
        guard let listener = systemListener else { return }
        for selector in Self.systemSelectors {
            var address = AudioHardware.address(selector)
            AudioObjectRemovePropertyListenerBlock(AudioHardware.system, &address, queue, listener)
        }
        systemListener = nil
    }

    /// Watches the device we depend on: its sample rate, and whether it is still there.
    private func listen(to device: AudioObjectID) {
        unlistenToDevice()
        guard device != AudioHardware.unknown else { return }
        let listener: Listener = { [weak self] _, _ in self?.somethingChanged() }
        for selector in Self.deviceSelectors {
            var address = AudioHardware.address(selector)
            AudioObjectAddPropertyListenerBlock(device, &address, queue, listener)
        }
        deviceListener = listener
        listenedDevice = device
    }

    private func unlistenToDevice() {
        guard let listener = deviceListener else { return }
        for selector in Self.deviceSelectors {
            var address = AudioHardware.address(selector)
            AudioObjectRemovePropertyListenerBlock(listenedDevice, &address, queue, listener)
        }
        deviceListener = nil
        listenedDevice = AudioHardware.unknown
    }

    /// Core Audio reports one change as a burst of notifications, so wait for it to settle before looking.
    private func somethingChanged() {
        onEvent(.devicesChanged)
        guard source != nil else { return }
        pendingCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self, let source = self.source else { return }
            // Another output device, another sample rate, or the device is gone: attach again.
            if self.currentRoute(for: source) != self.route { self.open() }
        }
        pendingCheck = check
        queue.asyncAfter(deadline: .now() + 0.6, execute: check)
    }

    /// Once a second: is the audio thread still calling us?
    private func startWatchdog() {
        seenCallbacks = ring.callbackCount
        idleSeconds = 0
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.checkAlive() }
        timer.resume()
        watchdog = timer
    }

    private func checkAlive() {
        guard let source else { return }
        let count = ring.callbackCount
        if count != seenCallbacks {
            seenCallbacks = count
            idleSeconds = 0
            return
        }
        idleSeconds += 1
        if idleSeconds == 3 {
            if source == .system, !withOutputDevice {
                withOutputDevice = true
                open()
            } else {
                onEvent(.stalled)
            }
        } else if idleSeconds % 15 == 0 {
            open()
        }
    }
}

/// Capture plus analysis: start it, then read `features()` from any thread.
nonisolated final class AudioPipeline: @unchecked Sendable {
    private let ring = AudioRing()
    private let capture: AudioCapture
    private let queue = DispatchQueue(label: "dev.mooexe.busypeasy.audio.analysis", qos: .userInteractive)
    private let latest = OSAllocatedUnfairLock(initialState: AudioFeatures())
    private let scratch: UnsafeMutablePointer<Float>
    private static let scratchSize = 4096

    // On `queue` only.
    private var analyzer: AudioAnalyzer?
    private var timer: DispatchSourceTimer?

    init(onEvent: @escaping @Sendable (AudioCapture.Event) -> Void) {
        scratch = .allocate(capacity: Self.scratchSize)
        scratch.initialize(repeating: 0, count: Self.scratchSize)
        let relay = Relay()
        capture = AudioCapture(ring: ring) { event in
            relay.pipeline?.handle(event)
            onEvent(event)
        }
        relay.pipeline = self
    }

    deinit { scratch.deallocate() }

    /// Lets the capture callback reach the pipeline that owns it without a retain cycle.
    private final class Relay: @unchecked Sendable {
        weak var pipeline: AudioPipeline?
    }

    func start(_ source: AudioCapture.Source) {
        capture.start(source)
    }

    /// Releases the audio device and forgets the analysis. Returns when the tap is gone.
    func stop() {
        capture.stop()
        queue.sync {
            timer?.cancel()
            timer = nil
            analyzer = nil
        }
        latest.withLock { $0 = AudioFeatures() }
    }

    /// The newest analysis. When audio stopped arriving, levels read as silence instead of freezing.
    func features(at now: Double = ProcessInfo.processInfo.systemUptime) -> AudioFeatures {
        var f = latest.withLock { $0 }
        let age = now - f.stamp
        if f.stamp > 0, age > 0.5 {
            let heard = f.heardSignal
            f = AudioFeatures()
            f.heardSignal = heard
            f.silentFor = age
        }
        return f
    }

    private func handle(_ event: AudioCapture.Event) {
        guard case .running(let sampleRate, let source) = event else { return }
        queue.async { [self] in
            ring.discard()
            analyzer = AudioAnalyzer(sampleRate: sampleRate, options: source == .system ? .system : .microphone)
            latest.withLock { $0 = AudioFeatures() }
            guard timer == nil else { return }
            let pump = DispatchSource.makeTimerSource(queue: queue)
            pump.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
            pump.setEventHandler { [weak self] in self?.pump() }
            pump.resume()
            timer = pump
        }
    }

    /// Moves waiting samples from the ring through the analyser and publishes the result.
    private func pump() {
        guard let analyzer else { return }
        var total = 0
        while total < 96_000 {
            let count = ring.read(into: scratch, limit: Self.scratchSize)
            if count == 0 { break }
            analyzer.process(scratch, count: count)
            total += count
        }
        guard total > 0 else { return }
        var fresh = analyzer.features()
        fresh.stamp = ProcessInfo.processInfo.systemUptime
        let published = fresh
        latest.withLock { $0 = published }
    }
}
