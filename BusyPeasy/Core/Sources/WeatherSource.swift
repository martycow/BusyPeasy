import Foundation

/// Weather from Open-Meteo (https://open-meteo.com, free, no key).
/// Settings: `city` (empty = by IP address, see `GeoLocator`), `units` ("C" or "F").
final class WeatherSource: DataSource {
    let prefix = "weather"
    let title = L("Погода")
    let interval: TimeInterval = 900
    let paramKeys = ["city", "units"]

    let tokens: [TokenInfo] = [
        TokenInfo("weather.temp", L("Температура сейчас"), "-3"),
        TokenInfo("weather.feels", L("Ощущается как"), "-8"),
        TokenInfo("weather.text", L("Погода одним словом"), L("Снег")),
        TokenInfo("weather.textFull", L("Погода подробнее"), L("небольшой снег")),
        TokenInfo("weather.icon", L("Значок погоды"), "snow"),
        TokenInfo("weather.code", L("Код погоды WMO"), "71"),
        TokenInfo("weather.color", L("Цвет температуры"), "#3EB1FF"),
        TokenInfo("weather.unit", L("Единица температуры: C или F"), "C"),
        TokenInfo("weather.wind", L("Ветер, м/с"), "4"),
        TokenInfo("weather.windDir", L("Откуда ветер: С, СВ, В…"), L("СЗ")),
        TokenInfo("weather.humidity", L("Влажность, %"), "86"),
        TokenInfo("weather.pressure", L("Давление, мм рт. ст."), "752"),
        TokenInfo("weather.clouds", L("Облачность, %"), "90"),
        TokenInfo("weather.high", L("Максимум сегодня"), "-1"),
        TokenInfo("weather.low", L("Минимум сегодня"), "-7"),
        TokenInfo("weather.rain", L("Вероятность осадков сегодня, %"), "70"),
        TokenInfo("weather.rainNow", L("Осадки сейчас, мм"), "0.4"),
        TokenInfo("weather.uv", L("УФ-индекс, максимум за день"), "1"),
        TokenInfo("weather.uvColor", L("Цвет УФ-индекса"), "#34C759"),
        TokenInfo("weather.sunrise", L("Восход"), "08:31"),
        TokenInfo("weather.sunset", L("Закат"), "16:02"),
        TokenInfo("weather.isDay", L("1 днём, 0 ночью"), "1"),
        TokenInfo("weather.city", L("Город"), L("Москва")),
        TokenInfo("weather.tomorrowHigh", L("Максимум завтра"), "0"),
        TokenInfo("weather.tomorrowLow", L("Минимум завтра"), "-5"),
        TokenInfo("weather.tomorrowIcon", L("Значок погоды на завтра"), "cloud"),
        TokenInfo("weather.tomorrowText", L("Погода завтра одним словом"), L("Облачно")),
        TokenInfo("weather.tomorrowRain", L("Вероятность осадков завтра, %"), "35"),
        TokenInfo("weather.temp.history", L("Температура за прошедшие 24 часа (для графика)"), ""),
        TokenInfo("weather.temp.forecast", L("Температура на 24 часа вперёд (для графика)"), ""),
        TokenInfo("weather.rain.forecast", L("Вероятность осадков на 24 часа вперёд (для графика)"), ""),
    ]

    var sample: DataContext {
        var ctx = DataContext()
        for t in tokens where !t.sample.isEmpty { ctx.set(t.key, t.sample) }
        ctx.series["weather.temp.history"] = (0..<24).map { -5 + 3 * sin(Double($0 - 9) / 24 * 2 * .pi) }
        ctx.series["weather.temp.forecast"] = (0..<24).map { -3 + 3.5 * sin(Double($0 - 3) / 24 * 2 * .pi) }
        ctx.series["weather.rain.forecast"] = (0..<24).map { max(0, 45 + 40 * sin(Double($0) / 4)) }
        return ctx
    }

    func fetch(params: [String: String]) async -> DataContext? {
        guard let place = await GeoLocator.shared.place(city: params["city"] ?? "") else { return nil }
        let fahrenheit = Self.isFahrenheit(params["units"])
        guard let data = await Net.get(Self.url(lat: place.lat, lon: place.lon, fahrenheit: fahrenheit)) else { return nil }
        return Self.parse(data, city: place.name, fahrenheit: fahrenheit)
    }

    nonisolated static func isFahrenheit(_ units: String?) -> Bool {
        (units ?? "").trimmingCharacters(in: .whitespaces).lowercased().hasSuffix("f")
    }

    nonisolated static func url(lat: Double, lon: Double, fahrenheit: Bool) -> String {
        "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)"
            + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,wind_direction_10m,is_day,precipitation,surface_pressure,cloud_cover"
            + "&hourly=temperature_2m,precipitation_probability"
            + "&daily=temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max,weather_code"
            + "&timezone=auto&past_days=1&forecast_days=2&wind_speed_unit=ms" + (fahrenheit ? "&temperature_unit=fahrenheit" : "")
    }

    /// Reads an Open-Meteo `/v1/forecast` answer. Nil when it has no current temperature.
    nonisolated static func parse(_ data: Data, city: String, fahrenheit: Bool = false) -> DataContext? {
        let json = JSONPath.parse(data)
        guard let temp = JSONPath.double(json, "current.temperature_2m") else { return nil }
        var ctx = DataContext()
        let celsius = fahrenheit ? (temp - 32) / 1.8 : temp
        ctx.set("weather.temp", temp)
        ctx.set("weather.feels", JSONPath.double(json, "current.apparent_temperature") ?? temp)
        ctx.set("weather.color", Tint.temperature(celsius: celsius))
        ctx.set("weather.unit", fahrenheit ? "F" : "C")
        ctx.set("weather.city", city)

        let isDay = (JSONPath.double(json, "current.is_day") ?? 1) != 0
        ctx.set("weather.isDay", isDay ? "1" : "0")
        let code = Int(JSONPath.double(json, "current.weather_code") ?? 0)
        let now = condition(code, isDay: isDay)
        ctx.set("weather.code", Double(code))
        ctx.set("weather.text", now.short)
        ctx.set("weather.textFull", now.full)
        ctx.set("weather.icon", now.icon)

        ctx.set("weather.wind", JSONPath.double(json, "current.wind_speed_10m") ?? 0)
        ctx.set("weather.windDir", compass(JSONPath.double(json, "current.wind_direction_10m") ?? 0))
        ctx.set("weather.humidity", JSONPath.double(json, "current.relative_humidity_2m") ?? 0)
        ctx.set("weather.pressure", (JSONPath.double(json, "current.surface_pressure") ?? 1013.25) * 0.750062)
        ctx.set("weather.clouds", JSONPath.double(json, "current.cloud_cover") ?? 0)
        let rainNow = JSONPath.double(json, "current.precipitation") ?? 0
        ctx.set("weather.rainNow", rainNow, digits: rainNow == rainNow.rounded() ? 0 : 1)

        // Days: find today by the date of "current.time" (the answer also holds yesterday).
        let currentTime = JSONPath.string(json, "current.time") ?? ""
        let days = (JSONPath.value(json, "daily.time") as? [String]) ?? []
        let today = days.firstIndex(of: String(currentTime.prefix(10))) ?? min(1, max(0, days.count - 1))
        func daily(_ key: String, _ offset: Int = 0) -> Double? { JSONPath.double(json, "daily.\(key).\(today + offset)") }
        func clock(_ key: String) -> String {
            // "2026-11-30T08:31" → "08:31"
            let s = JSONPath.string(json, "daily.\(key).\(today)") ?? ""
            return s.count >= 16 ? String(s.dropFirst(11).prefix(5)) : "--:--"
        }
        ctx.set("weather.high", daily("temperature_2m_max") ?? temp)
        ctx.set("weather.low", daily("temperature_2m_min") ?? temp)
        ctx.set("weather.rain", daily("precipitation_probability_max") ?? 0)
        let uv = daily("uv_index_max") ?? 0
        ctx.set("weather.uv", uv)
        ctx.set("weather.uvColor", Tint.gradient(uv, [(0, RGBA(52, 199, 89)), (3, RGBA(255, 214, 10)), (6, RGBA(255, 149, 0)), (8, RGBA(255, 59, 48)), (11, RGBA(191, 90, 242))]))
        ctx.set("weather.sunrise", clock("sunrise"))
        ctx.set("weather.sunset", clock("sunset"))
        let tomorrow = condition(Int(daily("weather_code", 1) ?? Double(code)), isDay: true)
        ctx.set("weather.tomorrowHigh", daily("temperature_2m_max", 1) ?? temp)
        ctx.set("weather.tomorrowLow", daily("temperature_2m_min", 1) ?? temp)
        ctx.set("weather.tomorrowIcon", tomorrow.icon)
        ctx.set("weather.tomorrowText", tomorrow.short)
        ctx.set("weather.tomorrowRain", daily("precipitation_probability_max", 1) ?? 0)

        // Hours: the last 24 up to now, and the next 24.
        let hours = (JSONPath.value(json, "hourly.time") as? [String]) ?? []
        let temps = ((JSONPath.value(json, "hourly.temperature_2m") as? [Any]) ?? []).map { JSONPath.number($0) }
        let rains = ((JSONPath.value(json, "hourly.precipitation_probability") as? [Any]) ?? []).map { JSONPath.number($0) }
        let hourKey = String(currentTime.prefix(13))
        if let nowIndex = hours.firstIndex(where: { $0.hasPrefix(hourKey) }), !hourKey.isEmpty {
            func slice(_ values: [Double?], _ range: Range<Int>) -> [Double] {
                range.clamped(to: 0..<values.count).compactMap { values[$0] }
            }
            ctx.series["weather.temp.history"] = slice(temps, (nowIndex - 23)..<(nowIndex + 1))
            ctx.series["weather.temp.forecast"] = slice(temps, (nowIndex + 1)..<(nowIndex + 25))
            ctx.series["weather.rain.forecast"] = slice(rains, (nowIndex + 1)..<(nowIndex + 25))
        }
        return ctx
    }

    /// WMO weather code → one short Russian word for the screen, a longer phrase, and an icon from `icons.json`.
    nonisolated static func condition(_ code: Int, isDay: Bool) -> (short: String, full: String, icon: String) {
        switch code {
        case 0: return (L("Ясно"), L("ясно"), isDay ? "sun" : "moon")
        case 1: return (L("Ясно"), L("в основном ясно"), isDay ? "sun" : "moon")
        case 2: return (L("Облачно"), L("переменная облачность"), isDay ? "cloud-sun" : "cloud-moon")
        case 3: return (L("Пасмурно"), L("пасмурно"), "cloud")
        case 45, 48: return (L("Туман"), code == 48 ? L("туман с изморозью") : L("туман"), "fog")
        case 51, 53, 55: return (L("Морось"), code == 55 ? L("сильная морось") : L("морось"), "drizzle")
        case 56, 57: return (L("Морось"), L("ледяная морось"), "drizzle")
        case 61: return (L("Дождь"), L("небольшой дождь"), "rain")
        case 63: return (L("Дождь"), L("дождь"), "rain")
        case 65: return (L("Ливень"), L("сильный дождь"), "rain-heavy")
        case 66, 67: return (L("Дождь"), L("ледяной дождь"), "rain")
        case 71: return (L("Снег"), L("небольшой снег"), "snow")
        case 73: return (L("Снег"), L("снег"), "snow")
        case 75: return (L("Снегопад"), L("сильный снег"), "snow-heavy")
        case 77: return (L("Снег"), L("снежная крупа"), "snow")
        case 80, 81: return (L("Дождь"), code == 80 ? L("небольшой ливень") : L("ливень"), "rain")
        case 82: return (L("Ливень"), L("сильный ливень"), "rain-heavy")
        case 85: return (L("Снег"), L("снежный заряд"), "snow")
        case 86: return (L("Снегопад"), L("сильный снегопад"), "snow-heavy")
        case 95: return (L("Гроза"), L("гроза"), "storm")
        case 96, 99: return (L("Град"), L("гроза с градом"), "hail")
        default: return (L("Облачно"), L("облачно"), "cloud")
        }
    }

    /// Degrees → the side the wind blows from.
    nonisolated static func compass(_ degrees: Double) -> String {
        let names = [L("С"), L("СВ"), L("В"), L("ЮВ"), L("Ю"), L("ЮЗ"), L("З"), L("СЗ")]
        let d = degrees.truncatingRemainder(dividingBy: 360)
        return names[Int(((d < 0 ? d + 360 : d) / 45).rounded()) % 8]
    }
}
