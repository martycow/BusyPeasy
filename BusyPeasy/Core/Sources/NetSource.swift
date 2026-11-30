import Foundation
import Network

/// The internet connection: is it up, how long a round trip takes, and the public IP address.
///
/// "Ping" here is the time to open a TCP connection to a public host (setting `host`, default `1.1.1.1`, port 443):
/// it needs no special rights, unlike ICMP. One attempt every 5 seconds while a widget shows it.
/// The public address comes from api.ipify.org (free, no key), asked every 15 minutes and when the network changes.
final class NetSource: DataSource {
    let prefix = "net"
    let title = L("Интернет")
    let interval: TimeInterval = 5
    let paramKeys = ["host"]

    let tokens: [TokenInfo] = [
        TokenInfo("net.online", L("1, если интернет есть"), "1"),
        TokenInfo("net.ping", L("Отклик, мс"), "23"),
        TokenInfo("net.pingText", L("Отклик с единицей, или «нет»"), L("23мс")),
        TokenInfo("net.quality", L("Оценка связи словом"), L("Отлично")),
        TokenInfo("net.level", L("Оценка связи: 4 — отлично … 0 — нет сети"), "4"),
        TokenInfo("net.color", L("Цвет оценки связи"), "#34C759"),
        TokenInfo("net.loss", L("Сколько проверок не прошло, %"), "0"),
        TokenInfo("net.type", L("Wi-Fi, Кабель, Сотовая или Нет"), "Wi-Fi"),
        TokenInfo("net.icon", L("Значок: wifi или wifi-off"), "wifi"),
        TokenInfo("net.ip", L("Внешний IP-адрес"), "203.0.113.42"),
        TokenInfo("net.host", L("Какой адрес проверяется"), "1.1.1.1"),
        TokenInfo("net.ping.history", L("История отклика (для графика)"), ""),
    ]

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens where !t.sample.isEmpty { ctx.set(t.key, t.sample) }
        ctx.series["net.ping.history"] = (0..<72).map { i -> Double in
            let spike: Double = i % 17 == 0 ? 40 : 0
            let jitter = Double((i * 13) % 5)
            return 22 + 6 * sin(Double(i) / 3) + spike + jitter
        }
        return ctx
    }

    private var histories: [String: History] = [:]
    private var misses: [String: [Bool]] = [:]
    private var publicIP = ""
    private var ipAsked = Date.distantPast
    private var ipGeneration = -1
    private let watcher = PathWatcher()

    func fetch(params: [String: String]) async -> DataContext? {
        guard !Net.isTesting else { return nil }
        watcher.start()
        let (host, port) = Self.target(params["host"])
        let path = watcher.snapshot()
        let ms = path.online ? await Self.tcpPing(host: host, port: port) : nil

        let key = "\(host):\(port)"
        var history = histories[key] ?? History()
        if let ms { history.push(ms) }
        histories[key] = history
        var lost = misses[key] ?? []
        lost.append(ms == nil)
        if lost.count > 20 { lost.removeFirst(lost.count - 20) }
        misses[key] = lost

        // The public address changes rarely: ask again after 15 minutes or when the network changed.
        if ms != nil, Date().timeIntervalSince(ipAsked) > 900 || ipGeneration != path.generation {
            ipAsked = Date()
            ipGeneration = path.generation
            if let data = await Net.get("https://api.ipify.org?format=json"), let ip = Self.parseIP(data) { publicIP = ip }
        }
        if !path.online { publicIP = "" }

        var ctx = Self.context(ping: ms, online: path.online && (ms != nil || lost.suffix(3).contains(false)), type: path.type,
                               loss: Double(lost.filter { $0 }.count) / Double(lost.count) * 100, ip: publicIP, host: host)
        ctx.series["net.ping.history"] = history.values
        return ctx
    }

    /// "example.com", "example.com:8443", "https://example.com/x" → host and port.
    nonisolated static func target(_ text: String?) -> (String, UInt16) {
        var t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return ("1.1.1.1", 443) }
        var port: UInt16 = 443
        if let range = t.range(of: "://") {
            if t[..<range.lowerBound].lowercased() == "http" { port = 80 }
            t = String(t[range.upperBound...])
        }
        t = String(t.split(separator: "/").first ?? "")
        let parts = t.split(separator: ":")
        if parts.count == 2, let p = UInt16(parts[1]) { return (String(parts[0]), p) }
        return (t.isEmpty ? "1.1.1.1" : t, port)
    }

    /// `{"ip":"203.0.113.42"}` → the address. Also takes a bare address as text.
    nonisolated static func parseIP(_ data: Data) -> String? {
        if let ip = JSONPath.string(JSONPath.parse(data), "ip"), !ip.isEmpty { return ip }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikeAddress = !text.isEmpty && text.count <= 45 && text.allSatisfy { $0.isHexDigit || $0 == "." || $0 == ":" }
        return looksLikeAddress ? text : nil
    }

    nonisolated static func quality(_ ms: Double?) -> (text: String, level: Int, color: String) {
        guard let ms else { return (L("Нет сети"), 0, "#FF3B30") }
        switch ms {
        case ..<40: return (L("Отлично"), 4, "#34C759")
        case ..<90: return (L("Хорошо"), 3, "#A0DC3C")
        case ..<200: return (L("Средне"), 2, "#FFD60A")
        default: return (L("Плохо"), 1, "#FF9500")
        }
    }

    nonisolated static func context(ping: Double?, online: Bool, type: String, loss: Double, ip: String, host: String) -> DataContext {
        var ctx = DataContext()
        let grade = quality(online ? ping : nil)
        ctx.set("net.online", online ? "1" : "0")
        if let ping {
            ctx.set("net.ping", ping)
            ctx.set("net.pingText", String(localized: "\(Int(ping.rounded()))мс"))
        } else {
            ctx.set("net.ping", "")
            ctx.set("net.pingText", L("нет"))
        }
        // a missed check while the link is up is "slow", not "no network"
        ctx.set("net.quality", online && ping == nil ? L("Плохо") : grade.text)
        ctx.set("net.level", Double(online && ping == nil ? 1 : grade.level))
        ctx.set("net.color", online && ping == nil ? "#FF9500" : grade.color)
        ctx.set("net.loss", loss)
        ctx.set("net.type", online ? type : L("Нет"))
        ctx.set("net.icon", online ? "wifi" : "wifi-off")
        ctx.set("net.ip", ip.isEmpty ? (online ? "…" : L("нет сети")) : ip)
        ctx.set("net.host", host)
        return ctx
    }

    /// Milliseconds to open a TCP connection, or nil when it did not open in `timeout` seconds.
    nonisolated static func tcpPing(host: String, port: UInt16, timeout: TimeInterval = 3) async -> Double? {
        guard let nwPort = NWEndpoint.Port(rawValue: port), !host.isEmpty else { return nil }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let queue = DispatchQueue.global(qos: .utility)
        let once = Once()
        let started = DispatchTime.now().uptimeNanoseconds
        return await withCheckedContinuation { (continuation: CheckedContinuation<Double?, Never>) in
            let finish: @Sendable (Double?) -> Void = { value in
                guard once.claim() else { return }
                connection.stateUpdateHandler = nil
                connection.cancel()
                continuation.resume(returning: value)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
                case .failed, .waiting, .cancelled: finish(nil)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish(nil) }
        }
    }
}

/// Lets exactly one caller through.
private nonisolated final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}

/// Follows the system's network path: is there a route, and over what.
private nonisolated final class PathWatcher: @unchecked Sendable {
    struct Snapshot: Sendable {
        var online = true
        var type = "Wi-Fi"
        /// Grows on every change of the network, so the public address is asked again.
        var generation = 0
    }

    private let lock = NSLock()
    private var current = Snapshot()
    private var monitor: NWPathMonitor?

    func start() {
        lock.lock()
        defer { lock.unlock() }
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let type: String
            if path.usesInterfaceType(.wifi) { type = "Wi-Fi" }
            else if path.usesInterfaceType(.wiredEthernet) { type = L("Кабель") }
            else if path.usesInterfaceType(.cellular) { type = L("Сотовая") }
            else { type = L("Сеть") }
            self.lock.lock()
            self.current = Snapshot(online: path.status == .satisfied, type: type, generation: self.current.generation + 1)
            self.lock.unlock()
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
        self.monitor = monitor
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return current
    }
}
