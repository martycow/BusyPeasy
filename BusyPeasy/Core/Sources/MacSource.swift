import AppKit
import AudioToolbox
import Carbon.HIToolbox
import CoreAudio
import CoreMediaIO
import Foundation

/// What the Mac is doing: front app, sound volume, microphone and camera in use, dark mode, keyboard layout, idle time.
///
/// Everything here is public API that asks for no permission: the microphone and camera flags only read
/// "is some app using this device" from CoreAudio and CoreMediaIO, they never open the device.
/// Not provided, because they need private API or more permissions: Focus (Do Not Disturb) state, Wi-Fi network name,
/// screen lock state.
final class MacSource: DataSource {
    let prefix = "mac"
    let title = L("Состояние Mac")

    let tokens: [TokenInfo] = [
        TokenInfo("mac.app", L("Программа на переднем плане"), "Xcode"),
        TokenInfo("mac.apps", L("Сколько программ открыто"), "9"),
        TokenInfo("mac.volume", L("Громкость, %"), "45"),
        TokenInfo("mac.muted", L("1, если звук выключен"), "0"),
        TokenInfo("mac.volumeIcon", L("Значок громкости: volume или volume-off"), "volume"),
        TokenInfo("mac.output", L("Куда идёт звук"), L("Динамики")),
        TokenInfo("mac.mic", L("1, если какая-то программа слушает микрофон"), "0"),
        TokenInfo("mac.camera", L("1, если какая-то программа снимает камерой"), "0"),
        TokenInfo("mac.onAir", L("1, если занят микрофон или камера"), "0"),
        TokenInfo("mac.dark", L("1 при тёмном оформлении"), "1"),
        TokenInfo("mac.theme", L("Оформление: тёмное или светлое"), L("тёмное")),
        TokenInfo("mac.layout", L("Раскладка клавиатуры, две буквы"), "RU"),
        TokenInfo("mac.layoutName", L("Название раскладки"), L("Русская")),
        TokenInfo("mac.layoutColor", L("Цвет раскладки (свой для каждого языка)"), "#FF3B30"),
        TokenInfo("mac.caps", L("1, если включён Caps Lock"), "0"),
        TokenInfo("mac.idle", L("Сколько секунд вы не трогали Mac"), "12"),
        TokenInfo("mac.idleText", L("То же словами"), L("0м")),
        TokenInfo("mac.away", L("1, если вы не трогали Mac 5 минут или дольше"), "0"),
        TokenInfo("mac.screens", L("Сколько экранов подключено"), "2"),
    ]

    private var lastSample = Date.distantPast
    private var current = DataContext()

    func now(params: [String: String]) -> DataContext? {
        if Date().timeIntervalSince(lastSample) >= 1 {
            lastSample = Date()
            current = measure()
        }
        return current
    }

    private func measure() -> DataContext {
        var ctx = DataContext()
        let workspace = NSWorkspace.shared
        ctx.set("mac.app", workspace.frontmostApplication?.localizedName ?? "")
        ctx.set("mac.apps", Double(workspace.runningApplications.filter { $0.activationPolicy == .regular }.count))

        let output = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        let volume = output.flatMap(Self.volume)
        let muted = output.flatMap(Self.isMuted) ?? false
        // a device without a volume control (HDMI, some interfaces) plays at full level
        ctx.set("mac.volume", (volume ?? 1) * 100)
        ctx.set("mac.muted", muted ? "1" : "0")
        ctx.set("mac.volumeIcon", muted || (volume ?? 1) < 0.005 ? "volume-off" : "volume")
        ctx.set("mac.output", output.flatMap(Self.name) ?? "")

        let mic = Self.microphoneInUse()
        let camera = Self.cameraInUse()
        ctx.set("mac.mic", mic ? "1" : "0")
        ctx.set("mac.camera", camera ? "1" : "0")
        ctx.set("mac.onAir", mic || camera ? "1" : "0")

        let dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        ctx.set("mac.dark", dark ? "1" : "0")
        ctx.set("mac.theme", dark ? L("тёмное") : L("светлое"))

        let layout = Self.keyboardLayout()
        ctx.set("mac.layout", layout.code)
        ctx.set("mac.layoutName", layout.name)
        ctx.set("mac.layoutColor", Self.layoutColor(layout.code))
        ctx.set("mac.caps", NSEvent.modifierFlags.contains(.capsLock) ? "1" : "0")

        let anyInput = CGEventType(rawValue: ~0) ?? .mouseMoved
        let idle = max(0, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput))
        ctx.set("mac.idle", idle)
        ctx.set("mac.idleText", Fmt.duration(minutes: Int(idle) / 60))
        ctx.set("mac.away", idle >= 300 ? "1" : "0")
        ctx.set("mac.screens", Double(NSScreen.screens.count))
        return ctx
    }

    /// A steady color per language, so the layout is readable at a glance.
    nonisolated static func layoutColor(_ code: String) -> String {
        switch code.uppercased() {
        case "RU": return "#FF3B30"
        case "EN", "US", "GB": return "#0A84FF"
        case "UK", "UA": return "#FFD60A"
        case "DE": return "#FF9500"
        case "FR": return "#5E5CE6"
        case "ES": return "#FF375F"
        default:
            var hash = 0
            for scalar in code.unicodeScalars { hash = (hash &* 31 &+ Int(scalar.value)) & 0xFFFF }
            return RGBA.hsv(Double(hash % 360) / 360, 0.8, 1).hex
        }
    }

    // MARK: Keyboard

    private static func keyboardLayout() -> (code: String, name: String) {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return ("", "") }
        func property(_ key: CFString) -> AnyObject? {
            guard let raw = TISGetInputSourceProperty(source, key) else { return nil }
            return Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue()
        }
        let name = property(kTISPropertyLocalizedName) as? String ?? ""
        let languages = property(kTISPropertyInputSourceLanguages) as? [String] ?? []
        var code = (languages.first ?? "").split(separator: "-").first.map(String.init) ?? ""
        if code.isEmpty { code = String(name.prefix(2)) }
        return (code.uppercased(), name)
    }

    // MARK: Sound

    private nonisolated static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                            _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private nonisolated static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var a = address(selector)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    /// The system volume slider, 0…1. Nil when the device has no volume control.
    private nonisolated static func volume(_ device: AudioDeviceID) -> Double? {
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var main = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        if AudioObjectHasProperty(device, &main), AudioObjectGetPropertyData(device, &main, 0, nil, &size, &value) == noErr {
            return Double(max(0, min(1, value)))
        }
        // no master control: the first channel that answers
        for channel in [UInt32(1), 2] {
            var a = address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, channel)
            if AudioObjectHasProperty(device, &a), AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr {
                return Double(max(0, min(1, value)))
            }
        }
        return nil
    }

    private nonisolated static func isMuted(_ device: AudioDeviceID) -> Bool? {
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(device, &a), AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value != 0
    }

    private nonisolated static func name(_ device: AudioDeviceID) -> String? {
        var a = address(kAudioObjectPropertyName)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private nonisolated static func uint32(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var a = address(selector, scope)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    /// True when some app records from a real input device. Aggregate devices are skipped: BusyPeasy's own
    /// "listen to the Mac's sound" tap is one, and it is not a microphone.
    private nonisolated static func microphoneInUse() -> Bool {
        var a = address(kAudioHardwarePropertyDevices)
        var size = UInt32(0)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return false }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &devices) == noErr else { return false }
        for device in devices {
            var streams = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput)
            var streamSize = UInt32(0)
            guard AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { continue }
            let transport = uint32(device, kAudioDevicePropertyTransportType) ?? 0
            if transport == kAudioDeviceTransportTypeAggregate || transport == kAudioDeviceTransportTypeVirtual { continue }
            if uint32(device, kAudioDevicePropertyDeviceIsRunningSomewhere) ?? 0 != 0 { return true }
        }
        return false
    }

    // MARK: Camera

    /// True when some app has a camera running.
    private nonisolated static func cameraInUse() -> Bool {
        var a = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                          mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                          mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size = UInt32(0)
        guard CMIOObjectGetPropertyDataSize(system, &a, 0, nil, &size) == 0, size > 0 else { return false }
        var devices = [CMIODeviceID](repeating: 0, count: Int(size) / MemoryLayout<CMIODeviceID>.size)
        var used = UInt32(0)
        guard CMIOObjectGetPropertyData(system, &a, 0, nil, size, &used, &devices) == 0 else { return false }
        for device in devices.prefix(Int(used) / MemoryLayout<CMIODeviceID>.size) {
            var running = UInt32(0)
            var b = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                              mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                              mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            if CMIOObjectGetPropertyData(device, &b, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running) == 0, running != 0 { return true }
        }
        return false
    }
}
