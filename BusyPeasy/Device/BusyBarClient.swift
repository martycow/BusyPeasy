import Foundation

/// HTTP client for the BUSY Bar local API (reference: http://<bar>/docs, https://docs.busy.app/bar/dev/http-api).
/// Over USB the bar is at 10.0.4.20 and needs no password. Over Wi-Fi it may need the `X-API-Token` password.
nonisolated struct BusyBarClient: Sendable {
    static let width = 72
    static let height = 16

    struct APIError: LocalizedError {
        let text: String
        var code = 0
        var errorDescription: String? { text }
    }

    var host: String
    var token: String?

    // MARK: Info

    struct Status: Sendable, Equatable {
        var firmware = ""
        var api = ""
        var battery = 0
        var charging = false
        var uptime = ""
    }

    func status() async throws -> Status {
        let json = try await json("GET", "status", timeout: 3)
        var s = Status()
        let firmware = json["firmware"] as? [String: Any]
        let system = json["system"] as? [String: Any]
        let power = json["power"] as? [String: Any]
        s.firmware = firmware?["version"] as? String ?? ""
        s.api = system?["api_semver"] as? String ?? ""
        s.uptime = system?["uptime"] as? String ?? ""
        s.battery = power?["battery_charge"] as? Int ?? 0
        s.charging = (power?["state"] as? String ?? "") == "charging" || (power?["state"] as? String ?? "") == "charged"
        return s
    }

    func name() async throws -> String {
        try await json("GET", "name")["name"] as? String ?? ""
    }

    func setName(_ name: String) async throws {
        _ = try await send("POST", "name", body: body(["name": name]), type: "application/json")
    }

    /// "auto" or "0"…"100".
    func brightness() async throws -> String {
        try await json("GET", "display/brightness")["value"] as? String ?? "auto"
    }

    func setBrightness(_ value: String) async throws {
        _ = try await send("POST", "display/brightness", query: [URLQueryItem(name: "value", value: value)])
    }

    func volume() async throws -> Int {
        let v = try await json("GET", "audio/volume")["volume"]
        return (v as? Int) ?? Int((v as? Double) ?? 0)
    }

    func setVolume(_ value: Int) async throws {
        _ = try await send("POST", "audio/volume", query: [URLQueryItem(name: "volume", value: String(max(0, min(100, value)))), URLQueryItem(name: "silent", value: "1")])
    }

    /// Access mode of the Wi-Fi API: "disabled", "enabled" (no password) or "key".
    func accessMode() async throws -> String {
        try await json("GET", "access")["mode"] as? String ?? ""
    }

    /// Protects the Wi-Fi API with a 4–10 digit password.
    func setAccessKey(_ key: String) async throws {
        _ = try await send("POST", "access", query: [URLQueryItem(name: "mode", value: "key"), URLQueryItem(name: "key", value: key)])
    }

    // MARK: Display

    /// Shows a whole 72×16 frame. Nothing is written to the bar's storage.
    func drawFrame(_ frame: PixelBuffer, app: String, priority: Int, led: RGBA? = nil) async throws {
        let element: [String: Any] = ["id": "frame", "type": "xpmbitmap", "x": 0, "y": 0, "display": "front", "data": frame.xpm2()]
        try await draw(app: app, priority: priority, elements: [element], led: led)
    }

    func draw(app: String, priority: Int, elements: [[String: Any]], led: RGBA? = nil) async throws {
        var payload: [String: Any] = ["application_name": app, "priority": max(1, min(100, priority)), "elements": elements]
        if let led { payload["led_notification_color"] = led.hex8 }
        _ = try await send("POST", "display/draw", body: body(payload), type: "application/json")
    }

    /// Removes what this app drew; the bar goes back to its own screen.
    func clear(app: String) async throws {
        _ = try await send("DELETE", "display/draw", query: [URLQueryItem(name: "application_name", value: app)])
    }

    /// What the front screen shows right now.
    func screen() async throws -> PixelBuffer {
        let data = try await send("GET", "screen", query: [URLQueryItem(name: "display", value: "0")], timeout: 3)
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\" \n\r"))
        guard let raw = Data(base64Encoded: text), raw.count == Self.width * Self.height * 3 else {
            throw APIError(text: String(localized: "Бар прислал кадр неожиданного размера (\(data.count) байт)."))
        }
        var out = PixelBuffer(width: Self.width, height: Self.height, fill: .black)
        let bytes = [UInt8](raw)
        for i in 0..<(Self.width * Self.height) {
            out.pixels[i] = RGBA(bytes[i * 3 + 2], bytes[i * 3 + 1], bytes[i * 3])
        }
        return out
    }

    // MARK: Sound and files

    func upload(app: String, file: String, data: Data) async throws {
        _ = try await send("POST", "assets/upload",
                           query: [URLQueryItem(name: "application_name", value: app), URLQueryItem(name: "file", value: file)],
                           body: data, type: "application/octet-stream", timeout: 20)
    }

    func deleteAssets(app: String) async throws {
        _ = try await send("DELETE", "assets/upload", query: [URLQueryItem(name: "application_name", value: app)])
    }

    /// Plays a sound this app uploaded (`path`) or one that ships with the bar (`stock`).
    func play(app: String, path: String? = nil, stock: String? = nil) async throws {
        var payload: [String: Any] = ["application_name": app]
        if let path { payload["path"] = path }
        if let stock { payload["stock_path"] = stock }
        _ = try await send("POST", "audio/play", body: body(payload), type: "application/json")
    }

    func stopSound() async throws {
        _ = try await send("DELETE", "audio/play")
    }

    // MARK: Timer and buttons

    /// Raw timer state: `type` is NOT_STARTED, INFINITE, SIMPLE or INTERVAL.
    func busySnapshot() async throws -> [String: Any] {
        try await json("GET", "busy/snapshot", timeout: 3)
    }

    func setBusySnapshot(_ snapshot: [String: Any]) async throws {
        _ = try await send("PUT", "busy/snapshot", body: body(snapshot), type: "application/json")
    }

    func busyProfile(slot: String) async throws -> [String: Any] {
        try await json("GET", "busy/profiles/\(slot)")
    }

    /// Presses a button: up, down, ok, back, start, busy, custom, off, apps, settings.
    func press(_ key: String) async throws {
        _ = try await send("POST", "input", query: [URLQueryItem(name: "key", value: key)])
    }

    func smartHomeSwitch() async throws -> Bool {
        try await json("GET", "smart_home/switch")["state"] as? Bool ?? false
    }

    // MARK: Transport

    private func body(_ object: [String: Any]) throws -> Data {
        // The bar's JSON parser rejects "\/", which Foundation writes by default.
        try JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes])
    }

    private func json(_ method: String, _ path: String, timeout: TimeInterval = 4) async throws -> [String: Any] {
        let data = try await send(method, path, timeout: timeout)
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    @discardableResult
    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
              type: String? = nil, timeout: TimeInterval = 4) async throws -> Data {
        let h = host.trimmingCharacters(in: .whitespaces)
        guard !h.isEmpty, var parts = URLComponents(string: "http://\(h)/api/\(path)") else {
            throw APIError(text: L("Укажите адрес BUSY Bar в разделе «Устройство»."))
        }
        if !query.isEmpty { parts.queryItems = query }
        guard let url = parts.url else { throw APIError(text: L("Неверный адрес BUSY Bar.")) }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        if let type { request.setValue(type, forHTTPHeaderField: "Content-Type") }
        if let token, !token.isEmpty { request.setValue(token, forHTTPHeaderField: "X-API-Token") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let text = String(data: data, encoding: .utf8)?.prefix(300) ?? ""
            if text.contains("low priority") {
                throw APIError(text: L("Бар показывает что-то более важное (например, таймер BUSY). Остановите его или поднимите приоритет в настройках."), code: code)
            }
            if code == 401 || code == 403 {
                throw APIError(text: L("Бар требует пароль API. Введите его в разделе «Устройство»."), code: code)
            }
            throw APIError(text: String(localized: "BUSY Bar ответил \(code): \(text)"), code: code)
        }
        return data
    }
}
