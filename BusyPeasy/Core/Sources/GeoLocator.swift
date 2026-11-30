import Foundation

/// Turns the `city` setting into coordinates for weather, air and sky.
///
/// - "Москва", "Berlin" → Open-Meteo geocoding (no key), remembered for the whole run.
/// - "55.75,37.62" → used as is, no request.
/// - empty → the place of this Mac's public IP address, found with a free no-key service and remembered for 12 hours
///   (and between launches). Note: this sends the IP address to that service, as any "where am I" lookup does.
final class GeoLocator {
    static let shared = GeoLocator()

    nonisolated struct Place: Sendable, Equatable, Codable {
        var name: String
        var lat: Double
        var lon: Double
        var timezone: String?
    }

    private var byCity: [String: Place] = [:]
    private var ipPlace: Place?
    private var ipFound = Date.distantPast
    private var pending: [String: Task<Place?, Never>] = [:]
    /// The latest place any source found. `SkySource` uses it so that day length matches the weather widget.
    private(set) var last: Place?

    private static let ipLifetime: TimeInterval = 12 * 3600
    private static let defaultsKey = "geo.ipPlace"
    private static let defaultsTimeKey = "geo.ipPlaceTime"

    private init() {
        guard !Net.isTesting else { return }
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.defaultsKey), let place = try? JSONDecoder().decode(Place.self, from: data) {
            ipPlace = place
            ipFound = Date(timeIntervalSince1970: defaults.double(forKey: Self.defaultsTimeKey))
            last = place
        }
    }

    func place(city: String) async -> Place? {
        let key = city.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let direct = Self.coordinates(key) { last = direct; return direct }
        if key.isEmpty {
            if let ipPlace, Date().timeIntervalSince(ipFound) < Self.ipLifetime { return ipPlace }
        } else if let hit = byCity[key] {
            return hit
        }
        // several widgets asking at once share one request
        if let running = pending[key] { return await running.value }
        let task = Task<Place?, Never> { key.isEmpty ? await Self.lookupIP() : await Self.lookupCity(key) }
        pending[key] = task
        let found = await task.value
        pending[key] = nil
        if let found {
            last = found
            if key.isEmpty {
                ipPlace = found
                ipFound = Date()
                if let data = try? JSONEncoder().encode(found) {
                    UserDefaults.standard.set(data, forKey: Self.defaultsKey)
                    UserDefaults.standard.set(ipFound.timeIntervalSince1970, forKey: Self.defaultsTimeKey)
                }
            } else {
                byCity[key] = found
            }
        } else if key.isEmpty, let ipPlace {
            // the lookup failed: an old answer is better than none
            return ipPlace
        }
        return found
    }

    /// "55.75, 37.62" → a place without a name.
    nonisolated static func coordinates(_ text: String) -> Place? {
        let parts = text.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " }).compactMap { Double($0) }
        guard parts.count == 2, text.allSatisfy({ $0.isNumber || ",;. -+".contains($0) }),
              abs(parts[0]) <= 90, abs(parts[1]) <= 180 else { return nil }
        return Place(name: "", lat: parts[0], lon: parts[1], timezone: nil)
    }

    private nonisolated static func lookupCity(_ name: String) async -> Place? {
        let language = name.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) } ? "ru" : "en"
        guard let data = await Net.get("https://geocoding-api.open-meteo.com/v1/search?name=\(Net.escape(name))&count=1&language=\(language)&format=json") else { return nil }
        return parseGeocoding(data)
    }

    private nonisolated static func lookupIP() async -> Place? {
        if let data = await Net.get("https://ipwho.is/?lang=ru&fields=success,city,latitude,longitude,timezone"), let place = parseIPWho(data) {
            return place
        }
        if let data = await Net.get("https://get.geojs.io/v1/ip/geo.json"), let place = parseGeoJS(data) {
            return place
        }
        return nil
    }

    /// Open-Meteo geocoding: `{"results":[{"name":"Москва","latitude":55.75,"longitude":37.62,"timezone":"Europe/Moscow"}]}`.
    nonisolated static func parseGeocoding(_ data: Data) -> Place? {
        let json = JSONPath.parse(data)
        guard let lat = JSONPath.double(json, "results.0.latitude"), let lon = JSONPath.double(json, "results.0.longitude") else { return nil }
        return Place(name: JSONPath.string(json, "results.0.name") ?? "", lat: lat, lon: lon, timezone: JSONPath.string(json, "results.0.timezone"))
    }

    /// ipwho.is: `{"success":true,"city":"…","latitude":…,"longitude":…,"timezone":{"id":"…"}}`.
    nonisolated static func parseIPWho(_ data: Data) -> Place? {
        let json = JSONPath.parse(data)
        guard (JSONPath.value(json, "success") as? Bool) != false,
              let lat = JSONPath.double(json, "latitude"), let lon = JSONPath.double(json, "longitude") else { return nil }
        return Place(name: JSONPath.string(json, "city") ?? "", lat: lat, lon: lon, timezone: JSONPath.string(json, "timezone.id"))
    }

    /// get.geojs.io: `{"city":"…","latitude":"45.5","longitude":"-122.6","timezone":"…"}` (coordinates are strings).
    nonisolated static func parseGeoJS(_ data: Data) -> Place? {
        let json = JSONPath.parse(data)
        guard let lat = JSONPath.double(json, "latitude"), let lon = JSONPath.double(json, "longitude") else { return nil }
        return Place(name: JSONPath.string(json, "city") ?? "", lat: lat, lon: lon, timezone: JSONPath.string(json, "timezone"))
    }

    /// A rough place for this Mac without any network: the main city of the system time zone, from `/usr/share/zoneinfo/zone.tab`.
    nonisolated static func timeZonePlace(_ zone: TimeZone = .current, table: String? = nil) -> Place? {
        guard let text = table ?? (try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) else { return nil }
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let columns = line.split(separator: "\t")
            guard columns.count >= 3, columns[2] == zone.identifier, let (lat, lon) = iso6709(String(columns[1])) else { continue }
            let city = zone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? ""
            return Place(name: city, lat: lat, lon: lon, timezone: zone.identifier)
        }
        return nil
    }

    /// "+554521+0373704" or "+3403-11814" → degrees.
    nonisolated static func iso6709(_ text: String) -> (Double, Double)? {
        guard let split = text.dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }) else { return nil }
        func degrees(_ part: Substring, degreeDigits: Int) -> Double? {
            let sign: Double = part.hasPrefix("-") ? -1 : 1
            let digits = part.dropFirst()
            guard digits.count >= degreeDigits + 2, digits.allSatisfy(\.isNumber), let d = Double(digits.prefix(degreeDigits)) else { return nil }
            let rest = digits.dropFirst(degreeDigits)
            let m = Double(rest.prefix(2)) ?? 0
            let s = rest.count >= 4 ? Double(rest.dropFirst(2).prefix(2)) ?? 0 : 0
            return sign * (d + m / 60 + s / 3600)
        }
        guard let lat = degrees(text[..<split], degreeDigits: 2), let lon = degrees(text[split...], degreeDigits: 3) else { return nil }
        return (lat, lon)
    }
}
