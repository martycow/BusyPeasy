import Darwin
import Foundation

/// What a lamp shows.
nonisolated struct LightState: Equatable, Hashable, Sendable, Codable {
    var on = true
    /// 1…100.
    var brightness = 100
    var color = RGBA(255, 255, 255)
    /// Color temperature in kelvin; 0 when the lamp shows `color`.
    var kelvin = 0
}

/// A lamp the app knows.
nonisolated struct Light: Identifiable, Hashable, Sendable, Codable {
    /// Stable id from the maker (for Govee: the device id that looks like a long MAC address).
    var id: String
    /// Which driver talks to it: "govee".
    var driver: String
    /// Product model, for example "H6008".
    var model: String
    /// IP address in the local network.
    var address: String
    var name: String
    var room: String = ""
    /// Shown in lists and used by "all lights" actions.
    var enabled = true
}

nonisolated enum LightChange: Sendable {
    case power(Bool)
    case brightness(Int)
    case color(RGBA)
    case kelvin(Int)
}

/// A family of lamps. Add another maker by writing one more driver and registering it in `LightsModel`.
protocol LightDriver: AnyObject, Sendable {
    nonisolated var id: String { get }
    nonisolated var title: String { get }
    /// Lamps that answer right now.
    func discover() async throws -> [Light]
    /// Nil when the lamp does not answer.
    func state(of light: Light) async -> LightState?
    func apply(_ change: LightChange, to light: Light) async throws
    /// Fast color update for effects: no waiting, no answer, may be dropped. `level` 0…1 dims the color.
    nonisolated func stream(color: RGBA, level: Double, to light: Light)
}

/// Govee LAN API: JSON over UDP, no account and no cloud. Each lamp needs "LAN Control" turned on in the Govee Home app.
/// The scan goes to a multicast group on port 4001, commands go to the lamp on port 4003, answers come back on port 4002.
/// Lamps do not confirm commands, so read the state to see what really happened.
nonisolated final class GoveeDriver: LightDriver, @unchecked Sendable {
    let id = "govee"
    let title = L("Govee (локальная сеть)")

    private static let multicast = "239.255.255.250"
    private static let scanPort: UInt16 = 4001
    private static let replyPort: UInt16 = 4002
    private static let commandPort: UInt16 = 4003

    struct NetworkError: LocalizedError {
        let text: String
        var errorDescription: String? { text }

        /// macOS answers "no route" when Local Network access is off, so say where to fix it.
        static func socket() -> NetworkError {
            if errno == EHOSTUNREACH || errno == EHOSTDOWN {
                return NetworkError(text: L("Нет пути к лампам. Разрешите BusyPeasy доступ к локальной сети: Системные настройки → Конфиденциальность и безопасность → Локальная сеть."))
            }
            return NetworkError(text: String(localized: "Ошибка сети при обращении к лампам: \(String(cString: strerror(errno)))"))
        }
    }

    // One socket and one queue: every answer arrives on port 4002, so requests must not overlap.
    private let queue = DispatchQueue(label: "dev.mooexe.busypeasy.govee")
    private var fd: Int32 = -1

    func discover() async throws -> [Light] {
        try await run { [self] in
            let fd = try open()
            let interfaces = interfaces()
            var found: [String: Light] = [:]
            for _ in 0..<3 {
                var sent = false
                var failure: Error?
                // The BUSY Bar's USB network can be the default route for multicast, so ask on every interface.
                for var interface in interfaces {
                    var request = ip_mreq(imr_multiaddr: in_addr(s_addr: inet_addr(Self.multicast)), imr_interface: interface)
                    setsockopt(fd, IPPROTO_IP, IP_ADD_MEMBERSHIP, &request, socklen_t(MemoryLayout<ip_mreq>.size))
                    setsockopt(fd, IPPROTO_IP, IP_MULTICAST_IF, &interface, socklen_t(MemoryLayout<in_addr>.size))
                    do {
                        try write(fd, "scan", ["account_topic": "reserve"], to: Self.multicast, port: Self.scanPort)
                        sent = true
                    } catch {
                        failure = error
                    }
                }
                if !sent, let failure { throw failure }
                let deadline = Date().addingTimeInterval(0.7)
                while let reply = receive(fd, until: deadline) {
                    guard reply.cmd == "scan", let id = reply.data["device"] as? String else { continue }
                    let sku = reply.data["sku"] as? String ?? "?"
                    // Some lamps leave out "ip"; the sender's address is always right.
                    found[id] = Light(id: id, driver: "govee", model: sku, address: reply.ip, name: Self.defaultName(sku))
                }
            }
            return found.values.sorted { $0.address.compare($1.address, options: .numeric) == .orderedAscending }
        }
    }

    func state(of light: Light) async -> LightState? {
        try? await run { [self] in
            let fd = try open()
            // UDP can lose a packet, so ask twice.
            for _ in 0..<2 {
                try write(fd, "devStatus", [:], to: light.address, port: Self.commandPort)
                let deadline = Date().addingTimeInterval(0.35)
                while let reply = receive(fd, until: deadline) {
                    guard reply.cmd == "devStatus", reply.ip == light.address else { continue }
                    let color = reply.data["color"] as? [String: Any]
                    func part(_ key: String) -> UInt8 { UInt8(max(0, min(255, color?[key] as? Int ?? 0))) }
                    return LightState(on: reply.data["onOff"] as? Int == 1,
                                      brightness: max(1, min(100, reply.data["brightness"] as? Int ?? 100)),
                                      color: RGBA(part("r"), part("g"), part("b")),
                                      kelvin: reply.data["colorTemInKelvin"] as? Int ?? 0)
                }
            }
            return nil
        }
    }

    func apply(_ change: LightChange, to light: Light) async throws {
        let address = light.address
        try await run { [self] in
            let (cmd, data) = Self.command(change)
            try write(open(), cmd, data, to: address, port: Self.commandPort)
        }
    }

    func stream(color: RGBA, level: Double, to light: Light) {
        let c = color.scaled(level)
        let address = light.address
        queue.async { [self] in
            guard let fd = try? open() else { return }
            try? write(fd, "colorwc", ["color": ["r": Int(c.r), "g": Int(c.g), "b": Int(c.b)], "colorTemInKelvin": 0], to: address, port: Self.commandPort)
        }
    }

    private static func command(_ change: LightChange) -> (String, [String: Any]) {
        switch change {
        case .power(let on): return ("turn", ["value": on ? 1 : 0])
        case .brightness(let v): return ("brightness", ["value": max(1, min(100, v))])
        case .color(let c): return ("colorwc", ["color": ["r": Int(c.r), "g": Int(c.g), "b": Int(c.b)], "colorTemInKelvin": 0])
        case .kelvin(let k): return ("colorwc", ["color": ["r": 0, "g": 0, "b": 0], "colorTemInKelvin": max(2000, min(9000, k))])
        }
    }

    /// A readable name for a model until the user gives the lamp its own.
    static func defaultName(_ sku: String) -> String {
        let known: [String: String] = [
            "H6008": L("Лампочка"), "H6009": L("Лампочка"), "H6001": L("Лампочка"), "H6006": L("Лампочка"), "H600D": L("Лампочка"),
            "H610A": L("Настенные линии Glide"), "H610B": L("Настенные линии Glide"), "H6061": L("Шестиугольники Glide Hexa"),
            "H6072": L("Торшер"), "H6076": L("Торшер"), "H6078": L("Торшер"), "H607C": L("Торшер"),
            "H6046": L("Подсветка монитора"), "H6047": L("Подсветка монитора"), "H6056": L("Световые панели Flow"),
            "H60B2": L("Потолочный светильник"), "H60A1": L("Потолочный светильник"), "H6022": L("Настольная лампа"),
            "H619A": L("Лента"), "H619C": L("Лента"), "H61A2": L("Неоновая лента"), "H61E1": L("Лента"),
        ]
        if let name = known[sku] { return name }
        // Govee model families: H60xx bulbs and lamps, H61xx strips, H70xx outdoor.
        if sku.hasPrefix("H61") { return String(localized: "Лента \(sku)") }
        if sku.hasPrefix("H70") { return String(localized: "Уличный свет \(sku)") }
        return "Govee \(sku)"
    }

    private func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    // MARK: Socket (on `queue` only)

    private func open() throws -> Int32 {
        if fd >= 0 { return fd }
        let new = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard new >= 0 else { throw NetworkError.socket() }
        var yes: Int32 = 1
        setsockopt(new, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(new, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        var ttl: UInt8 = 2
        setsockopt(new, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, 1)
        var local = Self.address("0.0.0.0", Self.replyPort)
        let bound = withUnsafePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(new, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0 else {
            let error = NetworkError.socket()
            close(new)
            throw error
        }
        fd = new
        return new
    }

    private func write(_ fd: Int32, _ cmd: String, _ data: [String: Any], to ip: String, port: UInt16) throws {
        let json = try JSONSerialization.data(withJSONObject: ["msg": ["cmd": cmd, "data": data]])
        var target = Self.address(ip, port)
        let sent = json.withUnsafeBytes { bytes in
            withUnsafePointer(to: &target) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent >= 0 else { throw NetworkError.socket() }
    }

    private func receive(_ fd: Int32, until deadline: Date) -> (ip: String, cmd: String, data: [String: Any])? {
        while true {
            let wait = Int32(deadline.timeIntervalSinceNow * 1000)
            guard wait > 0 else { return nil }
            var ready = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, wait) > 0 else { return nil }
            var buffer = [UInt8](repeating: 0, count: 2048)
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
            }
            guard count > 0 else { return nil }
            guard let json = try? JSONSerialization.jsonObject(with: Data(buffer[..<count])) as? [String: Any],
                  let msg = json["msg"] as? [String: Any], let cmd = msg["cmd"] as? String,
                  let data = msg["data"] as? [String: Any] else { continue }
            return (String(cString: inet_ntoa(from.sin_addr)), cmd, data)
        }
    }

    private static func address(_ ip: String, _ port: UInt16) -> sockaddr_in {
        var out = sockaddr_in()
        out.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        out.sin_family = sa_family_t(AF_INET)
        out.sin_port = port.bigEndian
        out.sin_addr.s_addr = inet_addr(ip)
        return out
    }

    /// IPv4 addresses of the network interfaces that can carry multicast.
    private func interfaces() -> [in_addr] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var out: [in_addr] = []
        var next = head
        while let item = next {
            next = item.pointee.ifa_next
            let flags = Int32(item.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, flags & IFF_MULTICAST != 0,
                  let address = item.pointee.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            out.append(address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr })
        }
        return out
    }
}
