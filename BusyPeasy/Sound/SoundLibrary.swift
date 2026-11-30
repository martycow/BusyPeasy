import AVFoundation
import Foundation
import Observation

/// A sound the bar can play.
nonisolated struct BarSound: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable {
        case stock      // ships with the bar; `source` is its path on the bar
        case melody     // made from notes; `source` is the note text
        case file       // converted from an audio file; `source` is the file name in Sounds/
    }

    var id: String
    var name: String
    var kind: Kind
    var source: String
    /// Wave shape for melodies: "square", "sine", "triangle", "saw".
    var wave: String = "square"
    var builtin: Bool = false

    enum CodingKeys: String, CodingKey { case id, name, kind, source, wave }
}

/// Sounds for the bar's speaker: the three that ship with the bar, melodies written as notes, and the user's audio files.
///
/// The bar plays `.snd` files: raw 16-bit little-endian mono samples at 44.1 kHz. Sounds made here are uploaded
/// to the app's folder on the bar the first time they are played.
@Observable
final class SoundLibrary {
    static let shared = SoundLibrary()

    nonisolated static let sampleRate = 44100.0

    private(set) var sounds: [BarSound] = []
    private(set) var lastError: String?
    @ObservationIgnored private var uploaded: Set<String> = []
    @ObservationIgnored private var player: AVAudioPlayer?

    private init() { reload() }

    static var folder: URL {
        let url = Storage.folder.appendingPathComponent("Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static let builtin: [BarSound] = {
        func stock(_ id: String, _ name: String, _ path: String) -> BarSound {
            BarSound(id: id, name: name, kind: .stock, source: path, builtin: true)
        }
        func melody(_ id: String, _ name: String, _ notes: String, _ wave: String = "square") -> BarSound {
            BarSound(id: id, name: name, kind: .melody, source: notes, wave: wave, builtin: true)
        }
        return [
            stock("stock.event", L("Событие (звук бара)"), "shared/sounds/calendar_event_starts.snd"),
            stock("stock.reminder", L("Напоминание (звук бара)"), "shared/sounds/calendar_reminder_ends.snd"),
            stock("stock.volume", L("Щелчок громкости (звук бара)"), "shared/sounds/volume_change.snd"),
            melody("beep", L("Бип"), "A5:120"),
            melody("beep2", L("Два бипа"), "A5:90 -:60 A5:90"),
            melody("beep3", L("Три бипа"), "B5:70 -:50 B5:70 -:50 B5:70"),
            melody("ding", L("Динь"), "E6:90 C6:260", "sine"),
            melody("dingdong", L("Динь-дон"), "E6:300 C6:500", "sine"),
            melody("success", L("Успех"), "C5:90 E5:90 G5:90 C6:220", "triangle"),
            melody("fail", L("Ошибка"), "G4:140 E4:140 C4:320", "saw"),
            melody("coin", L("Монетка"), "B5:70 E6:320"),
            melody("levelup", L("Новый уровень"), "G4:80 C5:80 E5:80 G5:80 C6:80 E6:80 G6:260"),
            melody("alarm", L("Тревога"), "A5:160 E5:160 A5:160 E5:160 A5:160 E5:160"),
            melody("chirp", L("Чирик"), "C7:40 E7:40 G7:60", "sine"),
            melody("pop", L("Поп"), "G5:35 C6:35", "sine"),
            melody("message", L("Сообщение"), "G5:100 -:30 C6:100 -:30 E6:180", "sine"),
            melody("start", L("Старт"), "C5:120 G5:120 C6:300", "triangle"),
            melody("finish", L("Финиш"), "C6:120 G5:120 E5:120 C5:400", "triangle"),
            melody("tick", L("Тик"), "C7:18"),
            melody("moo", L("Му"), "F3:120 E3:160 D3:420", "saw"),
            melody("fanfare", L("Фанфары"), "C5:120 C5:60 C5:60 G5:360 -:40 E5:120 G5:480", "triangle"),
            melody("doorbell", L("Дверной звонок"), "G5:350 E5:350 C5:600", "sine"),
            melody("sonar", L("Сонар"), "A6:60 -:400 A6:60", "sine"),
            melody("powerup", L("Усиление"), "C4:50 E4:50 G4:50 C5:50 E5:50 G5:50 C6:50 E6:50 G6:50 C7:160"),
            melody("powerdown", L("Затухание"), "C6:60 A5:60 F5:60 D5:60 B4:60 G4:60 E4:60 C4:240"),
        ]
    }()

    func reload() {
        let custom = Storage.load([BarSound].self, from: "sounds.json") ?? []
        sounds = Self.builtin + custom
    }

    func sound(_ id: String) -> BarSound? { sounds.first { $0.id == id } }

    func addMelody(name: String, notes: String, wave: String) -> BarSound {
        let sound = BarSound(id: newID(name), name: name, kind: .melody, source: notes, wave: wave)
        saveCustom(sounds.filter { !$0.builtin } + [sound])
        return sound
    }

    /// Converts any audio file macOS can read into the bar's format. At most the first 20 seconds are kept.
    func addFile(_ url: URL) throws -> BarSound {
        let pcm = try Self.convert(url)
        let name = url.deletingPathExtension().lastPathComponent
        let id = newID(name)
        try pcm.write(to: Self.folder.appendingPathComponent(id + ".snd"), options: .atomic)
        let sound = BarSound(id: id, name: name, kind: .file, source: id + ".snd")
        saveCustom(sounds.filter { !$0.builtin } + [sound])
        return sound
    }

    func update(_ sound: BarSound) {
        var custom = sounds.filter { !$0.builtin }
        guard let i = custom.firstIndex(where: { $0.id == sound.id }) else { return }
        custom[i] = sound
        uploaded.remove(sound.id)
        saveCustom(custom)
    }

    func delete(_ id: String) {
        if let s = sound(id), s.kind == .file {
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(s.source))
        }
        saveCustom(sounds.filter { !$0.builtin && $0.id != id })
    }

    private func saveCustom(_ list: [BarSound]) {
        Storage.save(list, to: "sounds.json")
        reload()
    }

    private func newID(_ name: String) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) ?? name
        var base = String(latin.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if base.isEmpty { base = "sound" }
        var id = base, n = 2
        while sound(id) != nil { id = "\(base)-\(n)"; n += 1 }
        return id
    }

    // MARK: Playing

    /// Samples of a sound, or nil for the bar's own sounds (the Mac has no copy of them).
    func pcm(for sound: BarSound) -> Data? {
        switch sound.kind {
        case .stock: return nil
        case .melody: return Self.synthesize(sound.source, wave: sound.wave)
        case .file: return try? Data(contentsOf: Self.folder.appendingPathComponent(sound.source))
        }
    }

    /// Plays a sound on the bar. Unknown ids are ignored.
    func play(_ id: String) {
        guard let sound = sound(id) else { return }
        let client = DeviceModel.shared.client
        guard !client.host.isEmpty else { lastError = L("BUSY Bar не найден."); return }
        Task {
            do {
                switch sound.kind {
                case .stock:
                    try await client.play(app: DeviceModel.appName, stock: sound.source)
                default:
                    let path = "sounds/\(sound.id).snd"
                    let key = client.host + "/" + sound.id
                    if !uploaded.contains(key) {
                        guard let data = pcm(for: sound) else { return }
                        try await client.upload(app: DeviceModel.appName, file: path, data: data)
                        uploaded.insert(key)
                    }
                    try await client.play(app: DeviceModel.appName, path: path)
                }
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    func stop() {
        let client = DeviceModel.shared.client
        Task { try? await client.stopSound() }
    }

    /// Plays a sound on the Mac's speakers, to hear it before sending.
    func preview(_ sound: BarSound) {
        guard let data = pcm(for: sound) else { return }
        player = try? AVAudioPlayer(data: Self.wav(data))
        player?.play()
    }

    // MARK: Making samples

    /// Notes separated by spaces: "C5:120 E5 -:60 G5:240". A note is a letter A–G, optional # or b, an octave 0–8;
    /// "-" is silence; the number after ":" is milliseconds (default 120). A plain number is a frequency in Hz.
    nonisolated static func synthesize(_ notes: String, wave: String = "square", volume: Double = 0.5) -> Data {
        var samples: [Int16] = []
        var phase = 0.0
        for token in notes.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" }) {
            let parts = token.split(separator: ":")
            let ms = min(4000, max(5, parts.count > 1 ? Double(parts[1]) ?? 120 : 120))
            let frequency = Self.frequency(String(parts.first ?? "-"))
            let count = Int(sampleRate * ms / 1000)
            let attack = min(count / 2, Int(sampleRate * 0.004))
            let release = min(count / 2, Int(sampleRate * 0.02))
            for i in 0..<count {
                guard let f = frequency else { samples.append(0); continue }
                phase += f / sampleRate
                phase -= floor(phase)
                var v: Double
                switch wave {
                case "sine": v = sin(2 * .pi * phase)
                case "triangle": v = 4 * abs(phase - 0.5) - 1
                case "saw": v = 2 * phase - 1
                default: v = phase < 0.5 ? 0.6 : -0.6
                }
                var envelope = 1.0
                if i < attack { envelope = Double(i) / Double(max(1, attack)) }
                if i >= count - release { envelope = Double(count - i) / Double(max(1, release)) }
                v *= envelope * volume
                samples.append(Int16(max(-1, min(1, v)) * 32767))
            }
            if samples.count > Int(sampleRate * 20) { break }
        }
        return samples.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    nonisolated static func frequency(_ note: String) -> Double? {
        let n = note.trimmingCharacters(in: .whitespaces).uppercased()
        if n.isEmpty || n == "-" || n == "R" || n == "P" { return nil }
        if let hz = Double(n) { return hz > 20 ? hz : nil }
        let names: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        var chars = Array(n)
        guard let first = chars.first, var semitone = names[first] else { return nil }
        chars.removeFirst()
        if chars.first == "#" { semitone += 1; chars.removeFirst() } else if chars.first == "B", chars.count > 1 { semitone -= 1; chars.removeFirst() }
        let octave = Int(String(chars)) ?? 5
        let midi = (octave + 1) * 12 + semitone
        return 440 * pow(2, Double(midi - 69) / 12)
    }

    /// Reads an audio file and returns 16-bit mono 44.1 kHz samples.
    nonisolated static func convert(_ url: URL, maxSeconds: Double = 20) throws -> Data {
        let file = try AVAudioFile(forReading: url)
        guard let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: file.processingFormat, to: outFormat) else {
            throw BusyBarClient.APIError(text: L("Не удалось прочитать звук из файла."))
        }
        let inCapacity = AVAudioFrameCount(min(Double(file.length), file.processingFormat.sampleRate * maxSeconds))
        guard inCapacity > 0, let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: inCapacity) else {
            throw BusyBarClient.APIError(text: L("Файл пуст."))
        }
        try file.read(into: input, frameCount: inCapacity)
        let outCapacity = AVAudioFrameCount(Double(input.frameLength) * sampleRate / file.processingFormat.sampleRate) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: outCapacity) else {
            throw BusyBarClient.APIError(text: L("Не хватило памяти для звука."))
        }
        nonisolated(unsafe) var fed = false
        var failure: NSError?
        converter.convert(to: output, error: &failure) { _, state in
            if fed { state.pointee = .endOfStream; return nil }
            fed = true
            state.pointee = .haveData
            return input
        }
        if let failure { throw failure }
        guard let channel = output.int16ChannelData else { throw BusyBarClient.APIError(text: L("Не удалось преобразовать звук.")) }
        return Data(bytes: channel[0], count: Int(output.frameLength) * 2)
    }

    /// Wraps raw samples in a WAV header so the Mac can play them.
    nonisolated static func wav(_ pcm: Data) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + pcm.count))
        d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(pcm.count))
        d.append(pcm)
        return d
    }
}
