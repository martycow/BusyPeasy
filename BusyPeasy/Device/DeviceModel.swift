import Foundation
import Network
import Observation
import Security

/// State of the BUSY timer as the bar reports it.
nonisolated struct BusyState: Equatable, Sendable {
    enum Kind: String, Sendable { case off = "NOT_STARTED", infinite = "INFINITE", simple = "SIMPLE", interval = "INTERVAL" }

    var kind: Kind = .off
    var paused = false
    /// Milliseconds left in the timer or in the current interval. Nil for a timer without an end.
    var leftMs: Int?
    var totalMs: Int?
    /// Number of the current interval, from 0. Even numbers are work, odd are rest.
    var interval = 0
    var theme = ""

    var isRunning: Bool { kind != .off }
    var isRest: Bool { kind == .interval && interval % 2 == 1 }
    /// "Busy" in the sense the smart home uses: a session is on, not paused and not resting.
    var isBusy: Bool { isRunning && !paused && !isRest }

    /// Short Russian name of the phase.
    var phase: String {
        if !isRunning { return L("свободен") }
        if paused { return L("пауза") }
        return isRest ? L("отдых") : L("занят")
    }

    init() {}

    init(snapshot json: [String: Any]) {
        let s = json["snapshot"] as? [String: Any] ?? [:]
        kind = Kind(rawValue: s["type"] as? String ?? "") ?? .off
        paused = s["is_paused"] as? Bool ?? false
        theme = (s["busy_bar_settings"] as? [String: Any])?["theme"] as? String ?? ""
        switch kind {
        case .simple:
            leftMs = s["time_left_ms"] as? Int
        case .interval:
            leftMs = s["current_interval_time_left_ms"] as? Int
            totalMs = s["current_interval_time_total_ms"] as? Int
            interval = s["current_interval"] as? Int ?? 0
        default: break
        }
    }
}

/// The connection to one BUSY Bar: address, status, timer state, basic settings.
@Observable
final class DeviceModel {
    static let shared = DeviceModel()

    /// Name this app uses for its drawings and files on the bar.
    nonisolated static let appName = "busypeasy"

    var host: String = UserDefaults.standard.string(forKey: "bar.host") ?? "" {
        didSet { UserDefaults.standard.set(host, forKey: "bar.host") }
    }
    /// Draw priority, 1…100. The bar's own apps use about 50, a BUSY session 90.
    var priority: Int = UserDefaults.standard.object(forKey: "bar.priority") as? Int ?? 60 {
        didSet { UserDefaults.standard.set(priority, forKey: "bar.priority") }
    }

    private(set) var reachable: Bool?
    private(set) var status = BusyBarClient.Status()
    private(set) var name = "BUSY Bar"
    private(set) var busy = BusyState()
    private(set) var accessMode = ""
    private(set) var lastError: String?
    private(set) var searching = false
    var brightness = "auto"
    var volume = 50

    /// Called on the main actor when the timer state changes: (old, new).
    @ObservationIgnored var onBusyChange: ((BusyState, BusyState) -> Void)?

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var busyAt = Date()

    var token: String? {
        get { Keychain.get("bar.token") }
        set { Keychain.set("bar.token", newValue) }
    }

    var client: BusyBarClient { BusyBarClient(host: host, token: token) }

    /// Milliseconds left right now, counted down locally between polls.
    var busyLeftMs: Int? {
        guard let left = busy.leftMs else { return nil }
        if busy.paused { return left }
        return max(0, left - Int(Date().timeIntervalSince(busyAt) * 1000))
    }

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                if self.host.isEmpty { await self.discover() }
                if !self.host.isEmpty {
                    await self.pollBusy()
                    if tick % 10 == 0 { await self.refreshStatus() }
                }
                tick += 1
                try? await Task.sleep(for: .seconds(self.reachable == true ? 2 : 5))
            }
        }
    }

    func refreshStatus() async {
        let c = client
        do {
            // write only what really changed: every write redraws the views that show it
            let fresh = try await c.status()
            if status != fresh { status = fresh }
            if reachable != true { reachable = true }
            if lastError != nil { lastError = nil }
            if let n = try? await c.name(), !n.isEmpty, n != name { name = n }
            if let b = try? await c.brightness(), b != brightness { brightness = b }
            if let v = try? await c.volume(), v != volume { volume = v }
            if let m = try? await c.accessMode(), m != accessMode { accessMode = m }
        } catch {
            if reachable != false { reachable = false }
            let text = error.localizedDescription
            if lastError != text { lastError = text }
        }
    }

    private func pollBusy() async {
        guard let json = try? await client.busySnapshot() else {
            if reachable == true { reachable = false }
            return
        }
        if reachable != true { reachable = true; lastError = nil }
        let new = BusyState(snapshot: json)
        let old = busy
        busyAt = Date()
        if new != old {
            busy = new
            // The time left changes on every poll; tell listeners only about real phase changes.
            if new.kind != old.kind || new.paused != old.paused || new.isRest != old.isRest {
                onBusyChange?(old, new)
            }
        }
    }

    /// Looks for a BUSY Bar: USB first, then the usual Wi-Fi name.
    func discover() async {
        guard !searching else { return }
        searching = true
        defer { searching = false }
        for candidate in ["10.0.4.20", "busybar.local"] {
            var address = candidate
            if candidate.hasSuffix(".local"), let ip = await Self.resolve(candidate) { address = ip }
            if (try? await BusyBarClient(host: address, token: token).status()) != nil {
                host = address
                await refreshStatus()
                return
            }
        }
        reachable = false
    }

    /// IPv4 address for a host name, resolved off the main thread (mDNS can take seconds).
    nonisolated static func resolve(_ name: String) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                var hints = addrinfo(ai_flags: 0, ai_family: AF_INET, ai_socktype: SOCK_STREAM, ai_protocol: 0, ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
                var result: UnsafeMutablePointer<addrinfo>?
                guard getaddrinfo(name, nil, &hints, &result) == 0, let first = result else {
                    continuation.resume(returning: nil)
                    return
                }
                defer { freeaddrinfo(result) }
                let sin = first.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                continuation.resume(returning: String(cString: inet_ntoa(sin.sin_addr)))
            }
        }
    }

    // MARK: Actions

    func setBrightness(_ value: String) {
        brightness = value
        Task { try? await client.setBrightness(value) }
    }

    func setVolume(_ value: Int) {
        volume = value
        Task { try? await client.setVolume(value) }
    }

    func rename(_ text: String) {
        name = text
        Task { try? await client.setName(text) }
    }

    func press(_ key: String) {
        Task { try? await client.press(key) }
    }

    /// Starts the session saved in the bar's BUSY or CUSTOM slot, as the hardware button does.
    func startBusy(slot: String = "busy") {
        Task {
            do {
                let profile = try await client.busyProfile(slot: slot)
                guard let snapshot = Self.snapshot(from: profile) else {
                    lastError = L("Бар прислал профиль таймера, который приложение не понимает.")
                    return
                }
                try await client.setBusySnapshot(snapshot)
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
            await pollBusy()
        }
    }

    /// A "just started" timer state built from a saved profile.
    nonisolated static func snapshot(from profile: [String: Any]) -> [String: Any]? {
        guard let timer = profile["timer_settings"] as? [String: Any], let type = timer["type"] as? String else { return nil }
        var s: [String: Any] = ["type": type, "card_id": profile["id"] as? String ?? "00000000-0000-0000-0000-000000000000", "is_paused": false]
        s["busy_bar_settings"] = profile["busy_bar_settings"] as? [String: Any] ?? ["theme": "busy", "show_work_phase_only": false, "trigger_smart_home": true]
        switch type {
        case "INFINITE": break
        case "SIMPLE":
            s["time_left_ms"] = timer["total_time_ms"] as? Int ?? 1_500_000
        case "INTERVAL":
            let work = timer["interval_work_ms"] as? Int ?? 1_500_000
            s["current_interval"] = 0
            s["current_interval_time_total_ms"] = work
            s["current_interval_time_left_ms"] = work
            s["interval_settings"] = timer
        default: return nil
        }
        return ["snapshot": s, "snapshot_timestamp_ms": Int(Date().timeIntervalSince1970 * 1000)]
    }

    func stopBusy() {
        Task {
            try? await client.setBusySnapshot([
                "snapshot": ["type": "NOT_STARTED", "busy_bar_settings": ["theme": busy.theme.isEmpty ? "busy" : busy.theme, "show_work_phase_only": false, "trigger_smart_home": true]],
                "snapshot_timestamp_ms": Int(Date().timeIntervalSince1970 * 1000),
            ])
            await pollBusy()
        }
    }

    /// Sets a password on the bar's Wi-Fi API and remembers it.
    func protect(with key: String) async -> String? {
        do {
            try await client.setAccessKey(key)
            token = key
            await refreshStatus()
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

/// Timer values for widgets.
final class BusySource: DataSource {
    let prefix = "busy"
    let title = L("Таймер BUSY Bar")

    let tokens: [TokenInfo] = [
        TokenInfo("busy.phase", L("Состояние: свободен, занят, отдых, пауза"), L("занят")),
        TokenInfo("busy.on", L("1, пока идёт сессия"), "1"),
        TokenInfo("busy.isBusy", L("1 во время работы (не пауза и не отдых)"), "1"),
        TokenInfo("busy.isRest", L("1 во время отдыха"), "0"),
        TokenInfo("busy.paused", L("1 на паузе"), "0"),
        TokenInfo("busy.left", L("Осталось, мм:сс"), "24:10"),
        TokenInfo("busy.leftMin", L("Осталось минут"), "24"),
        TokenInfo("busy.percent", L("Сколько процентов интервала прошло"), "36"),
        TokenInfo("busy.interval", L("Номер рабочего интервала"), "1"),
        TokenInfo("busy.theme", L("Тема сессии"), "coding"),
        TokenInfo("busy.color", L("Цвет состояния"), "#FF3B30"),
        TokenInfo("busy.battery", L("Заряд батареи бара, %"), "100"),
        TokenInfo("busy.name", L("Имя бара"), "BUSY Bar"),
    ]

    func now(params: [String: String]) -> DataContext? {
        let device = DeviceModel.shared
        let b = device.busy
        var ctx = DataContext()
        ctx.set("busy.phase", b.phase)
        ctx.set("busy.on", b.isRunning ? "1" : "0")
        ctx.set("busy.isBusy", b.isBusy ? "1" : "0")
        ctx.set("busy.isRest", b.isRest ? "1" : "0")
        ctx.set("busy.paused", b.paused ? "1" : "0")
        if let left = device.busyLeftMs {
            let s = left / 1000
            ctx.set("busy.left", s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60))
            ctx.set("busy.leftMin", Double((s + 59) / 60))
            if let total = b.totalMs, total > 0 {
                ctx.set("busy.percent", (1 - Double(left) / Double(total)) * 100)
            } else {
                ctx.set("busy.percent", 0)
            }
        } else {
            ctx.set("busy.left", b.isRunning ? "--:--" : "")
            ctx.set("busy.leftMin", 0)
            ctx.set("busy.percent", 0)
        }
        ctx.set("busy.interval", Double(b.interval / 2 + 1))
        ctx.set("busy.theme", b.theme)
        ctx.set("busy.color", !b.isRunning ? "#34C759" : (b.paused ? "#FFD60A" : (b.isRest ? "#32C8FF" : "#FF3B30")))
        ctx.set("busy.battery", Double(device.status.battery))
        ctx.set("busy.name", device.name)
        return ctx
    }
}

/// Passwords and API keys live in the login Keychain.
nonisolated enum Keychain {
    private static let service = "dev.mooexe.busypeasy"

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ key: String, _ value: String?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }
}
