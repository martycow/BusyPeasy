import Foundation

/// Small shared pieces for the data sources: network requests, a JSON path walker, number and color helpers.

/// One quiet HTTP GET. Every failure is a nil, so a source can simply give up until its next turn.
nonisolated enum Net {
    /// True while unit tests run inside the app. Sources then do no network, no AppleScript and no permission prompts.
    static let isTesting: Bool = {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil || env["XCTestSessionIdentifier"] != nil
    }()

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) BusyPeasy/0.1", "Accept": "*/*"]
        return URLSession(configuration: config)
    }()

    struct Response: Sendable {
        var data: Data
        var status: Int
        var milliseconds: Double
    }

    /// The body of a 2xx answer, or nil.
    static func get(_ string: String, headers: [String: String] = [:]) async -> Data? {
        guard let r = await request(string, headers: headers), (200..<300).contains(r.status) else { return nil }
        return r.data
    }

    /// The answer with its status code, whatever the code is. Nil when there was no answer at all.
    static func request(_ string: String, headers: [String: String] = [:]) async -> Response? {
        guard !isTesting, let url = URL(string: string), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        var request = URLRequest(url: url)
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let started = Date()
        guard let (data, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return nil }
        return Response(data: data, status: http.statusCode, milliseconds: Date().timeIntervalSince(started) * 1000)
    }

    /// "a b&c" → "a%20b%26c", for putting a value into a query.
    static func escape(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

/// Walks parsed JSON by a dot path: `data.items.0.price`, `list[2].name`, `rows.-1` (the last element), `items.count`.
nonisolated enum JSONPath {
    static func parse(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    static func steps(_ path: String) -> [String] {
        path.replacingOccurrences(of: "[", with: ".").replacingOccurrences(of: "]", with: "")
            .split(separator: ".").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The value at `path`, or nil when a step does not exist. An empty path gives the root.
    static func value(_ root: Any?, _ path: String) -> Any? {
        var current: Any? = root
        for step in steps(path) {
            if let dict = current as? [String: Any] {
                if let hit = dict[step] { current = hit; continue }
                if step == "count" || step == "length" { current = dict.count; continue }
                return nil
            } else if let list = current as? [Any] {
                if step == "count" || step == "length" { current = list.count; continue }
                if step == "last" { current = list.last; if current == nil { return nil }; continue }
                if step == "first" { current = list.first; if current == nil { return nil }; continue }
                guard var i = Int(step) else { return nil }
                if i < 0 { i += list.count }
                guard list.indices.contains(i) else { return nil }
                current = list[i]
            } else {
                return nil
            }
        }
        if current is NSNull { return nil }
        return current
    }

    /// Text for the screen: strings as they are, whole numbers without ".0", booleans as 1/0, lists and objects as their size.
    static func text(_ value: Any?) -> String? {
        switch value {
        case nil: return nil
        case let s as String: return s
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "1" : "0" }
            return Fmt.plain(n.doubleValue)
        case let list as [Any]: return String(list.count)
        case let dict as [String: Any]: return String(dict.count)
        default: return nil
        }
    }

    static func number(_ value: Any?) -> Double? {
        switch value {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        default: return nil
        }
    }

    static func double(_ root: Any?, _ path: String) -> Double? { number(value(root, path)) }
    static func string(_ root: Any?, _ path: String) -> String? { value(root, path) as? String }
}

/// Number formatting that suits a 72×16 screen: few characters, no thousands separators.
nonisolated enum Fmt {
    /// 3 → "3", 3.5 → "3.5", 3.14159 → "3.14".
    static func plain(_ v: Double, maxDigits: Int = 2) -> String {
        guard v.isFinite else { return "" }
        if v == v.rounded(), abs(v) < 1e15 { return String(Int(v)) }
        var s = String(format: "%.\(maxDigits)f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    /// A price with as many decimals as its size needs: 59993 → "59993", 358.54 → "358.54", 0.0421 → "0.0421".
    static func price(_ v: Double) -> String {
        let a = abs(v)
        if a >= 1000 { return String(Int(v.rounded())) }
        if a >= 1 { return String(format: "%.2f", v) }
        if a >= 0.01 { return String(format: "%.4f", v) }
        return String(format: "%.6f", v)
    }

    /// At most five characters: 59993 → "60.0K", 1234567 → "1.23M", 358.54 → "358.5", 0.0421 → "0.042".
    static func compact(_ v: Double) -> String {
        let a = abs(v)
        let sign = v < 0 ? "-" : ""
        func fit(_ x: Double, _ unit: String) -> String {
            let room = 5 - unit.count - sign.count
            for digits in stride(from: 2, through: 0, by: -1) {
                let s = String(format: "%.\(digits)f", x)
                if s.count <= room { return sign + s + unit }
            }
            return sign + String(Int(x.rounded())) + unit
        }
        if a >= 1e12 { return fit(a / 1e12, "T") }
        if a >= 1e9 { return fit(a / 1e9, "B") }
        if a >= 1e6 { return fit(a / 1e6, "M") }
        if a >= 10000 { return fit(a / 1e3, "K") }
        if a >= 1000 { return sign + String(Int(a.rounded())) }
        if a >= 100 { return sign + String(format: "%.1f", a) }
        if a >= 1 { return sign + String(format: "%.2f", a) }
        return sign + String(String(format: "%.4f", a).prefix(5))
    }

    /// "+1.2%" / "-0.4%"; one decimal below 10 %, none above.
    static func percent(_ v: Double) -> String {
        let digits = abs(v) < 10 ? 1 : 0
        return (v > 0 ? "+" : "") + String(format: "%.\(digits)f", v) + "%"
    }

    /// Minutes as "45м", "2ч 05м", "3д 4ч".
    static func duration(minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return String(localized: "\(m)м") }
        if m < 1440 { return String(localized: "\(m / 60)ч \(String(format: "%02d", m % 60))м") }
        return String(localized: "\(m / 1440)д \(m % 1440 / 60)ч")
    }

    /// Russian plural: `plural(3, "день", "дня", "дней")` → "дня".
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let a = abs(n) % 100, b = a % 10
        if a > 10 && a < 20 { return many }
        if b == 1 { return one }
        if b >= 2 && b <= 4 { return few }
        return many
    }

    /// Keeps `count` points of a series, spread evenly, ending with the last one.
    static func resample(_ values: [Double], to count: Int) -> [Double] {
        guard values.count > count, count > 1 else { return values }
        return (0..<count).map { values[Int((Double($0) * Double(values.count - 1) / Double(count - 1)).rounded())] }
    }

    static func hhmm(_ date: Date, zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

/// Colors that carry meaning, as "#RRGGBB" for color tokens.
nonisolated enum Tint {
    static let up = "#34C759"
    static let down = "#FF3B30"
    static let flat = "#8E8E93"

    static func change(_ v: Double) -> String { v > 0.005 ? up : (v < -0.005 ? down : flat) }

    /// Air temperature in °C → violet (frost) … blue … green … orange … red (heat).
    static func temperature(celsius t: Double) -> String {
        let stops: [(Double, RGBA)] = [
            (-25, RGBA(160, 110, 255)), (-10, RGBA(40, 120, 255)), (0, RGBA(60, 200, 255)), (10, RGBA(0, 220, 170)),
            (18, RGBA(120, 220, 60)), (24, RGBA(255, 214, 10)), (30, RGBA(255, 140, 0)), (38, RGBA(255, 50, 40)),
        ]
        return gradient(t, stops)
    }

    static func gradient(_ v: Double, _ stops: [(Double, RGBA)]) -> String {
        guard let first = stops.first, let last = stops.last else { return "#FFFFFF" }
        if v <= first.0 { return first.1.hex }
        if v >= last.0 { return last.1.hex }
        for i in 1..<stops.count where v <= stops[i].0 {
            let (a, b) = (stops[i - 1], stops[i])
            return a.1.mixed(with: b.1, (v - a.0) / (b.0 - a.0)).hex
        }
        return last.1.hex
    }
}

/// A history of numbers that keeps the latest 72 values: one per pixel column of the screen.
nonisolated struct History: Sendable {
    private(set) var values: [Double] = []
    var limit = 72

    mutating func push(_ v: Double) {
        values.append(v)
        if values.count > limit { values.removeFirst(values.count - limit) }
    }
}
