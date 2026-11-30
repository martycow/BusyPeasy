import Foundation

/// Moon phase and day length, computed on this Mac with no network.
///
/// The moon is the same everywhere. Sunrise, sunset and day length need a place; in this order:
/// the settings `lat` and `lon`; the place the weather widgets found (`GeoLocator.last`);
/// the main city of the system time zone (rough: the day length can be off by tens of minutes far from that city).
final class SkySource: DataSource {
    let prefix = "sky"
    let title = L("Луна и солнце")
    let paramKeys = ["lat", "lon"]

    let tokens: [TokenInfo] = [
        TokenInfo("sky.moon", L("Фаза луны"), L("Растущая луна")),
        TokenInfo("sky.moonShort", L("Фаза луны коротко"), L("Растёт")),
        TokenInfo("sky.moonPercent", L("Сколько процентов диска освещено"), "73"),
        TokenInfo("sky.moonIcon", L("Значок фазы: moon-0 … moon-7"), "moon-3"),
        TokenInfo("sky.moonAge", L("Возраст луны, дней"), "10"),
        TokenInfo("sky.moonCycle", L("Сколько процентов лунного месяца прошло"), "34"),
        TokenInfo("sky.toFull", L("Дней до полнолуния"), "5"),
        TokenInfo("sky.toNew", L("Дней до новолуния"), "20"),
        TokenInfo("sky.sunrise", L("Восход, чч:мм"), "08:31"),
        TokenInfo("sky.sunset", L("Закат, чч:мм"), "16:02"),
        TokenInfo("sky.dayLength", L("Долгота дня, ч:мм"), "7:31"),
        TokenInfo("sky.dayMinutes", L("Долгота дня в минутах"), "451"),
        TokenInfo("sky.dayDelta", L("На сколько минут день длиннее вчерашнего"), "-2"),
        TokenInfo("sky.sunPercent", L("Какая часть светового дня прошла, %"), "64"),
        TokenInfo("sky.isDay", L("1, пока солнце над горизонтом"), "1"),
        TokenInfo("sky.sunIcon", L("Значок: sun днём, moon ночью"), "sun"),
        TokenInfo("sky.next", L("Что ближе: восход или закат"), L("закат")),
        TokenInfo("sky.nextTime", L("Время ближайшего восхода или заката"), "16:02"),
        TokenInfo("sky.nextIn", L("Сколько до него"), L("2ч 41м")),
        TokenInfo("sky.zodiac", L("Знак зодиака по дате"), L("Стрелец")),
        TokenInfo("sky.season", L("Время года"), L("осень")),
    ]

    private var cached: [String: (at: Date, ctx: DataContext)] = [:]

    func now(params: [String: String]) -> DataContext? {
        let key = (params["lat"] ?? "") + "," + (params["lon"] ?? "")
        let date = Date()
        if let hit = cached[key], date.timeIntervalSince(hit.at) < 20 { return hit.ctx }
        var place: (lat: Double, lon: Double)?
        if let lat = Double(params["lat"] ?? ""), let lon = Double(params["lon"] ?? ""), abs(lat) <= 90, abs(lon) <= 180 {
            place = (lat, lon)
        } else if let last = GeoLocator.shared.last {
            place = (last.lat, last.lon)
        } else if let zone = GeoLocator.timeZonePlace() {
            place = (zone.lat, zone.lon)
        }
        let ctx = Self.context(at: date, lat: place?.lat, lon: place?.lon, zone: .current)
        cached[key] = (date, ctx)
        return ctx
    }

    // MARK: Moon

    nonisolated static let synodicMonth = 29.530588853

    /// Days since the latest new moon (0 … 29.53). The reference new moon is 2000-01-06 18:14 UTC.
    nonisolated static func moonAge(_ date: Date) -> Double {
        let reference = 947182440.0
        let days = (date.timeIntervalSince1970 - reference) / 86400
        let age = days.truncatingRemainder(dividingBy: synodicMonth)
        return age < 0 ? age + synodicMonth : age
    }

    /// Lit part of the disc, 0…1.
    nonisolated static func moonIllumination(age: Double) -> Double {
        (1 - cos(2 * .pi * age / synodicMonth)) / 2
    }

    /// 0 new, 1 waxing crescent, 2 first quarter, 3 waxing gibbous, 4 full, 5 waning gibbous, 6 last quarter, 7 waning crescent.
    nonisolated static func moonPhase(age: Double) -> Int {
        Int((age / synodicMonth * 8).rounded()) % 8
    }

    nonisolated static let moonNames = [L("Новолуние"), L("Молодая луна"), L("Первая четверть"), L("Растущая луна"), L("Полнолуние"), L("Убывающая луна"), L("Последняя четверть"), L("Старая луна")]
    nonisolated static let moonShort = [L("Новая"), L("Молодая"), L("Половина"), L("Растёт"), L("Полная"), L("Убывает"), L("Половина"), L("Старая")]

    // MARK: Sun

    /// Sunrise and sunset in UTC for the calendar day of `date` in `zone`, by the NOAA formulas.
    /// Nil for polar day or polar night; then `dayMinutes` tells which (1440 or 0).
    nonisolated static func sun(on date: Date, lat: Double, lon: Double, zone: TimeZone) -> (rise: Date?, set: Date?, dayMinutes: Double) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = calendar.startOfDay(for: date)
        let offsetHours = Double(zone.secondsFromGMT(for: date)) / 3600
        // Julian day of local noon
        let julianDay = start.addingTimeInterval(12 * 3600).timeIntervalSince1970 / 86400 + 2440587.5
        let t = (julianDay - 2451545) / 36525
        func rad(_ d: Double) -> Double { d * .pi / 180 }
        func deg(_ r: Double) -> Double { r * 180 / .pi }
        let meanLongitude = (280.46646 + t * (36000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        let meanAnomaly = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let eccentricity = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let center = sin(rad(meanAnomaly)) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(rad(2 * meanAnomaly)) * (0.019993 - 0.000101 * t) + sin(rad(3 * meanAnomaly)) * 0.000289
        let apparentLongitude = meanLongitude + center - 0.00569 - 0.00478 * sin(rad(125.04 - 1934.136 * t))
        let meanObliquity = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let obliquity = meanObliquity + 0.00256 * cos(rad(125.04 - 1934.136 * t))
        let declination = deg(asin(sin(rad(obliquity)) * sin(rad(apparentLongitude))))
        let y = tan(rad(obliquity / 2)) * tan(rad(obliquity / 2))
        let equationOfTime = 4 * deg(y * sin(2 * rad(meanLongitude)) - 2 * eccentricity * sin(rad(meanAnomaly))
            + 4 * eccentricity * y * sin(rad(meanAnomaly)) * cos(2 * rad(meanLongitude))
            - 0.5 * y * y * sin(4 * rad(meanLongitude)) - 1.25 * eccentricity * eccentricity * sin(2 * rad(meanAnomaly)))
        // 90.833° = the sun's upper edge on the horizon, with refraction
        let cosHour = cos(rad(90.833)) / (cos(rad(lat)) * cos(rad(declination))) - tan(rad(lat)) * tan(rad(declination))
        if cosHour > 1 { return (nil, nil, 0) }
        if cosHour < -1 { return (nil, nil, 1440) }
        let hourAngle = deg(acos(cosHour))
        let noonMinutes = 720 - 4 * lon - equationOfTime + offsetHours * 60
        let rise = start.addingTimeInterval((noonMinutes - 4 * hourAngle) * 60)
        let set = start.addingTimeInterval((noonMinutes + 4 * hourAngle) * 60)
        return (rise, set, 8 * hourAngle)
    }

    nonisolated static func zodiac(month: Int, day: Int) -> String {
        // the sign that starts on `day` of each month, and the one before it
        let starts = [20, 19, 21, 20, 21, 21, 23, 23, 23, 23, 22, 22]
        let names = [L("Козерог"), L("Водолей"), L("Рыбы"), L("Овен"), L("Телец"), L("Близнецы"), L("Рак"), L("Лев"), L("Дева"), L("Весы"), L("Скорпион"), L("Стрелец")]
        let m = max(1, min(12, month))
        return day >= starts[m - 1] ? names[m % 12] : names[m - 1]
    }

    nonisolated static func season(month: Int, north: Bool) -> String {
        let names = [L("зима"), L("весна"), L("лето"), L("осень")]
        let index = (max(1, min(12, month)) % 12) / 3
        return names[north ? index : (index + 2) % 4]
    }

    nonisolated static func context(at date: Date, lat: Double?, lon: Double?, zone: TimeZone) -> DataContext {
        var ctx = DataContext()
        let age = moonAge(date)
        let phase = moonPhase(age: age)
        ctx.set("sky.moon", moonNames[phase])
        ctx.set("sky.moonShort", moonShort[phase])
        ctx.set("sky.moonPercent", moonIllumination(age: age) * 100)
        ctx.set("sky.moonIcon", "moon-\(phase)")
        ctx.set("sky.moonAge", age)
        ctx.set("sky.moonCycle", age / synodicMonth * 100)
        let half = synodicMonth / 2
        ctx.set("sky.toFull", (age <= half ? half - age : synodicMonth + half - age).rounded())
        ctx.set("sky.toNew", (synodicMonth - age).rounded())

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.month, .day], from: date)
        ctx.set("sky.zodiac", zodiac(month: c.month ?? 1, day: c.day ?? 1))
        ctx.set("sky.season", season(month: c.month ?? 1, north: (lat ?? 1) >= 0))

        guard let lat, let lon else {
            for key in ["sky.sunrise", "sky.sunset", "sky.nextTime"] { ctx.set(key, "--:--") }
            for key in ["sky.dayLength", "sky.nextIn", "sky.next"] { ctx.set(key, "") }
            ctx.set("sky.dayMinutes", 0); ctx.set("sky.dayDelta", 0); ctx.set("sky.sunPercent", 0)
            ctx.set("sky.isDay", "1"); ctx.set("sky.sunIcon", "sun")
            return ctx
        }
        let today = sun(on: date, lat: lat, lon: lon, zone: zone)
        let yesterday = sun(on: date.addingTimeInterval(-86400), lat: lat, lon: lon, zone: zone)
        let minutes = Int(today.dayMinutes.rounded())
        ctx.set("sky.dayMinutes", Double(minutes))
        ctx.set("sky.dayLength", String(format: "%d:%02d", minutes / 60, minutes % 60))
        let delta = Int((today.dayMinutes - yesterday.dayMinutes).rounded())
        ctx.numbers["sky.dayDelta"] = Double(delta)
        ctx.values["sky.dayDelta"] = (delta > 0 ? "+" : "") + String(delta)

        if let rise = today.rise, let set = today.set {
            ctx.set("sky.sunrise", Fmt.hhmm(rise, zone: zone))
            ctx.set("sky.sunset", Fmt.hhmm(set, zone: zone))
            let isDay = date >= rise && date < set
            ctx.set("sky.isDay", isDay ? "1" : "0")
            ctx.set("sky.sunIcon", isDay ? "sun" : "moon")
            ctx.set("sky.sunPercent", isDay ? date.timeIntervalSince(rise) / set.timeIntervalSince(rise) * 100 : (date < rise ? 0 : 100))
            // the next sunrise or sunset
            var next = (name: L("закат"), at: set)
            if date < rise {
                next = (L("восход"), rise)
            } else if date >= set {
                let tomorrow = sun(on: date.addingTimeInterval(86400), lat: lat, lon: lon, zone: zone)
                next = (L("восход"), tomorrow.rise ?? rise.addingTimeInterval(86400))
            }
            ctx.set("sky.next", next.name)
            ctx.set("sky.nextTime", Fmt.hhmm(next.at, zone: zone))
            ctx.set("sky.nextIn", Fmt.duration(minutes: Int(next.at.timeIntervalSince(date) / 60)))
        } else {
            // polar day or polar night
            let polarDay = today.dayMinutes > 0
            ctx.set("sky.sunrise", "--:--"); ctx.set("sky.sunset", "--:--"); ctx.set("sky.nextTime", "--:--")
            ctx.set("sky.next", polarDay ? L("полярный день") : L("полярная ночь"))
            ctx.set("sky.nextIn", "")
            ctx.set("sky.isDay", polarDay ? "1" : "0")
            ctx.set("sky.sunIcon", polarDay ? "sun" : "moon")
            ctx.set("sky.sunPercent", polarDay ? 50 : 0)
        }
        return ctx
    }
}
