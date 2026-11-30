import Foundation

/// Air quality from Open-Meteo's air-quality API (free, no key). Setting: `city` (empty = by IP address).
final class AirSource: DataSource {
    let prefix = "air"
    let title = L("Качество воздуха")
    let interval: TimeInterval = 1800
    let paramKeys = ["city"]

    let tokens: [TokenInfo] = [
        TokenInfo("air.aqi", L("Индекс качества воздуха (US AQI, 0–500)"), "53"),
        TokenInfo("air.eaqi", L("Европейский индекс качества воздуха"), "30"),
        TokenInfo("air.text", L("Оценка воздуха словом"), L("Средне")),
        TokenInfo("air.color", L("Цвет оценки"), "#FFD60A"),
        TokenInfo("air.percent", L("Индекс как шкала 0–100 (100 = AQI 300)"), "18"),
        TokenInfo("air.pm25", L("Частицы PM2.5, мкг/м³"), "9.9"),
        TokenInfo("air.pm10", L("Частицы PM10, мкг/м³"), "12.5"),
        TokenInfo("air.no2", L("Диоксид азота, мкг/м³"), "9.7"),
        TokenInfo("air.o3", L("Озон, мкг/м³"), "44"),
        TokenInfo("air.city", L("Город"), L("Москва")),
    ]

    func fetch(params: [String: String]) async -> DataContext? {
        guard let place = await GeoLocator.shared.place(city: params["city"] ?? "") else { return nil }
        let url = "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=\(place.lat)&longitude=\(place.lon)"
            + "&current=european_aqi,us_aqi,pm10,pm2_5,nitrogen_dioxide,ozone&timezone=auto"
        guard let data = await Net.get(url) else { return nil }
        return Self.parse(data, city: place.name)
    }

    /// Reads `{"current":{"us_aqi":53,"european_aqi":30,"pm2_5":9.9,"pm10":12.5,"nitrogen_dioxide":9.7,"ozone":44.0}}`.
    nonisolated static func parse(_ data: Data, city: String) -> DataContext? {
        let json = JSONPath.parse(data)
        guard let aqi = JSONPath.double(json, "current.us_aqi") ?? JSONPath.double(json, "current.european_aqi") else { return nil }
        var ctx = DataContext()
        ctx.set("air.aqi", aqi)
        ctx.set("air.eaqi", JSONPath.double(json, "current.european_aqi") ?? aqi)
        let (text, color) = grade(aqi)
        ctx.set("air.text", text)
        ctx.set("air.color", color)
        ctx.set("air.percent", min(100, aqi / 3))
        func amount(_ key: String, _ field: String) {
            let v = JSONPath.double(json, "current.\(field)") ?? 0
            ctx.set(key, v, digits: v < 100 && v != v.rounded() ? 1 : 0)
        }
        amount("air.pm25", "pm2_5")
        amount("air.pm10", "pm10")
        amount("air.no2", "nitrogen_dioxide")
        amount("air.o3", "ozone")
        ctx.set("air.city", city)
        return ctx
    }

    /// US AQI bands and their usual colors.
    nonisolated static func grade(_ aqi: Double) -> (text: String, color: String) {
        switch aqi {
        case ..<51: return (L("Чисто"), "#34C759")
        case ..<101: return (L("Средне"), "#FFD60A")
        case ..<151: return (L("Плохо"), "#FF9500")
        case ..<201: return (L("Вредно"), "#FF3B30")
        case ..<301: return (L("Опасно"), "#BF5AF2")
        default: return (L("Беда"), "#A0143C")
        }
    }
}
