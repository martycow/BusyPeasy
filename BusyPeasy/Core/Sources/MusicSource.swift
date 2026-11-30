import AppKit
import Foundation

/// What plays now in Music or Spotify, asked with AppleScript.
///
/// Only an app that is already running is asked, so this never launches a player. The script runs in `osascript`
/// off the main thread every 3 seconds; between the answers the position moves on its own.
/// The first question makes macOS ask "BusyPeasy wants to control Music" (the text is in Info.plist).
final class MusicSource: DataSource {
    let prefix = "music"
    let title = L("Сейчас играет")

    let tokens: [TokenInfo] = [
        TokenInfo("music.title", L("Название трека"), L("Группа крови")),
        TokenInfo("music.artist", L("Исполнитель"), L("Кино")),
        TokenInfo("music.album", L("Альбом"), L("Группа крови")),
        TokenInfo("music.line", L("Исполнитель — название"), L("Кино — Группа крови")),
        TokenInfo("music.playing", L("1, пока музыка играет"), "1"),
        TokenInfo("music.active", L("1, если есть трек (играет или на паузе)"), "1"),
        TokenInfo("music.state", L("играет, пауза или тишина"), L("играет")),
        TokenInfo("music.icon", L("Значок: play или pause"), "play"),
        TokenInfo("music.percent", L("Сколько процентов трека прошло"), "42"),
        TokenInfo("music.position", L("Прошло, м:сс"), "1:59"),
        TokenInfo("music.duration", L("Длина трека, м:сс"), "4:45"),
        TokenInfo("music.left", L("Осталось, м:сс"), "2:46"),
        TokenInfo("music.app", L("Плеер: Музыка или Spotify"), L("Музыка")),
        TokenInfo("music.status", L("«ок» или почему нет данных (нет доступа)"), L("ок")),
    ]

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens { ctx.set(t.key, t.sample) }
        return ctx
    }

    nonisolated struct Track: Sendable, Equatable {
        var app = ""
        var title = ""
        var artist = ""
        var album = ""
        var playing = false
        var position = 0.0
        var duration = 0.0
    }

    private var track = Track()
    private var status = L("ок")
    private var answered = Date.distantPast
    private var asked = Date.distantPast
    private var asking = false

    private static let players: [(bundle: String, app: String, title: String)] = [
        ("com.apple.Music", "Music", L("Музыка")),
        ("com.spotify.client", "Spotify", "Spotify"),
    ]

    func now(params: [String: String]) -> DataContext? {
        let date = Date()
        if !asking, date.timeIntervalSince(asked) >= 3 { refresh() }
        return Self.context(track, status: status, elapsed: track.playing ? date.timeIntervalSince(answered) : 0)
    }

    private func refresh() {
        asked = Date()
        guard !Net.isTesting else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let open = Self.players.filter { running.contains($0.bundle) }
        guard !open.isEmpty else {
            track = Track()
            status = L("ок")
            answered = Date()
            return
        }
        asking = true
        Task { [weak self] in
            var best: Track?
            var problem = ""
            for player in open {
                let result = await Self.ask(app: player.app, title: player.title)
                if let found = result.track {
                    // a playing player wins over a paused one
                    if best == nil || (found.playing && best?.playing != true) { best = found }
                } else if !result.problem.isEmpty {
                    problem = result.problem
                }
            }
            guard let self else { return }
            self.track = best ?? Track()
            self.status = best == nil && !problem.isEmpty ? problem : L("ок")
            self.answered = Date()
            self.asking = false
        }
    }

    /// The AppleScript for one player. Fields are joined with a tab-free separator and read by `parse`.
    nonisolated static func script(app: String) -> String {
        """
        tell application "\(app)"
            if player state is stopped then return "stopped"
            set t to current track
            set d to duration of t
            if "\(app)" is "Spotify" then set d to d / 1000
            return (player state as text) & "\(separator)" & (name of t) & "\(separator)" & (artist of t) & "\(separator)" & (album of t) & "\(separator)" & (player position as text) & "\(separator)" & (d as text)
        end tell
        """
    }

    nonisolated static let separator = "<|>"

    /// Runs `osascript` away from the main thread, with a 4 second limit.
    private nonisolated static func ask(app: String, title: String) async -> (track: Track?, problem: String) {
        let source = script(app: app)
        return await Task.detached(priority: .utility) { () -> (track: Track?, problem: String) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", source]
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            do { try process.run() } catch { return (nil, "") }
            let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 4, execute: killer)
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let errors = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            killer.cancel()
            if process.terminationStatus != 0 {
                // -1743: the user said no to "BusyPeasy wants to control …"
                return (nil, errors.contains("-1743") ? L("нет доступа") : "")
            }
            return (parse(String(decoding: data, as: UTF8.self), app: title), "")
        }.value
    }

    /// Reads the script's answer: "playing<|>Title<|>Artist<|>Album<|>119.5<|>285.0". Nil for "stopped" or anything odd.
    nonisolated static func parse(_ output: String, app: String) -> Track? {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: separator)
        guard parts.count >= 6 else { return nil }
        func seconds(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        var track = Track()
        track.app = app
        track.playing = parts[0] == "playing"
        track.title = parts[1]
        track.artist = parts[2]
        track.album = parts[3]
        track.position = seconds(parts[4])
        track.duration = seconds(parts[5])
        return track.title.isEmpty && track.artist.isEmpty ? nil : track
    }

    /// `elapsed` = seconds since the player answered; a playing track moves on by that much.
    nonisolated static func context(_ track: Track, status: String, elapsed: Double) -> DataContext {
        var ctx = DataContext()
        let active = !track.title.isEmpty || !track.artist.isEmpty
        ctx.set("music.title", track.title)
        ctx.set("music.artist", track.artist)
        ctx.set("music.album", track.album)
        ctx.set("music.line", [track.artist, track.title].filter { !$0.isEmpty }.joined(separator: " — "))
        ctx.set("music.playing", track.playing ? "1" : "0")
        ctx.set("music.active", active ? "1" : "0")
        ctx.set("music.state", !active ? L("тишина") : (track.playing ? L("играет") : L("пауза")))
        ctx.set("music.icon", track.playing ? "play" : "pause")
        let position = track.duration > 0 ? min(track.duration, track.position + max(0, elapsed)) : track.position
        ctx.set("music.percent", track.duration > 0 ? position / track.duration * 100 : 0)
        func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
        ctx.set("music.position", active ? clock(position) : "")
        ctx.set("music.duration", active ? clock(track.duration) : "")
        ctx.set("music.left", active ? clock(max(0, track.duration - position)) : "")
        ctx.set("music.app", track.app)
        ctx.set("music.status", status)
        return ctx
    }
}
