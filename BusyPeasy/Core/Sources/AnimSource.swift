import Foundation

/// Moving values for decorative widgets: colors that drift, numbers that pulse, frame counters for animated icons
/// (an icon named `pac-{{anim.frame2}}` flips between `pac-0` and `pac-1`), and wave series for `spark` and `spectrum` layers.
/// Setting: `speed` — 1 is normal, 2 is twice as fast, 0.5 is half.
final class AnimSource: DataSource {
    let prefix = "anim"
    let title = L("Анимация")
    let paramKeys = ["speed"]

    let tokens: [TokenInfo] = [
        TokenInfo("anim.rainbow", L("Цвет, плавно идущий по радуге"), "#FF2D95"),
        TokenInfo("anim.rainbow2", L("Тот же цвет со сдвигом на полкруга"), "#2DFF97"),
        TokenInfo("anim.rainbow3", L("Тот же цвет со сдвигом на треть круга"), "#972DFF"),
        TokenInfo("anim.pulse", L("Число 0…100, качается раз в секунду"), "70"),
        TokenInfo("anim.breath", L("Число 0…100, медленное дыхание (4 с)"), "55"),
        TokenInfo("anim.saw", L("Число 0…100, растёт за 2 секунды и начинает заново"), "35"),
        TokenInfo("anim.scan", L("Число 0…100, бегает туда и обратно"), "62"),
        TokenInfo("anim.glow", L("Белый цвет, который дышит"), "#B4B4B4"),
        TokenInfo("anim.frame2", L("Кадр 0–1, два раза в секунду"), "0"),
        TokenInfo("anim.frame4", L("Кадр 0–3, четыре раза в секунду"), "1"),
        TokenInfo("anim.frame8", L("Кадр 0–7, восемь раз в секунду"), "3"),
        TokenInfo("anim.blink", L("1 и 0 по очереди, раз в секунду"), "1"),
        TokenInfo("anim.spin", L("Вертушка: | / - \\"), "/"),
        TokenInfo("anim.dots", L("Точки ожидания: от одной до трёх"), ".."),
        TokenInfo("anim.wave", L("Бегущая волна (для графика)"), ""),
        TokenInfo("anim.wave2", L("Вторая волна, медленнее (для графика)"), ""),
        TokenInfo("anim.pulseLine", L("Линия пульса, как на кардиомониторе (для графика)"), ""),
        TokenInfo("anim.bars", L("Пляшущие столбики (для слоя «Спектр звука»)"), ""),
        TokenInfo("anim.fire", L("Языки пламени (для графика)"), ""),
        TokenInfo("anim.rain", L("Падающие капли (для графика)"), ""),
    ]

    var sample: DataContext { Self.context(time: 3.7, speed: 1) }

    func now(params: [String: String]) -> DataContext? {
        Self.context(time: Date().timeIntervalSince1970, speed: Double(params["speed"] ?? "") ?? 1)
    }

    /// Smooth repeatable noise in 0…1 from two numbers.
    private nonisolated static func noise(_ a: Double, _ b: Double) -> Double {
        let v = sin(a * 12.9898 + b * 78.233) * 43758.5453
        return v - floor(v)
    }

    nonisolated static func context(time: Double, speed: Double) -> DataContext {
        let t = time * max(0.05, min(20, speed))
        var ctx = DataContext()
        ctx.set("anim.rainbow", RGBA.hsv(t / 6, 1, 1).hex)
        ctx.set("anim.rainbow2", RGBA.hsv(t / 6 + 0.5, 1, 1).hex)
        ctx.set("anim.rainbow3", RGBA.hsv(t / 6 + 1.0 / 3, 1, 1).hex)
        ctx.set("anim.pulse", (sin(t * 2 * .pi) + 1) * 50)
        let breath = (sin(t * .pi / 2) + 1) / 2
        ctx.set("anim.breath", breath * 100)
        ctx.set("anim.saw", (t / 2 - floor(t / 2)) * 100)
        let scan = t / 1.6 - floor(t / 1.6)
        ctx.set("anim.scan", (scan < 0.5 ? scan * 2 : 2 - scan * 2) * 100)
        let glow = UInt8(70 + breath * 185)
        ctx.set("anim.glow", RGBA(glow, glow, glow).hex)
        ctx.set("anim.frame2", Double(Int(t * 2) % 2))
        ctx.set("anim.frame4", Double(Int(t * 4) % 4))
        ctx.set("anim.frame8", Double(Int(t * 8) % 8))
        ctx.set("anim.blink", Int(t) % 2 == 0 ? "1" : "0")
        ctx.set("anim.spin", ["|", "/", "-", "\\"][Int(t * 4) % 4])
        ctx.set("anim.dots", String(repeating: ".", count: Int(t * 2) % 3 + 1))

        ctx.series["anim.wave"] = (0..<72).map { 0.5 + 0.45 * sin(Double($0) / 5 - t * 3) }
        ctx.series["anim.wave2"] = (0..<72).map { 0.5 + 0.3 * sin(Double($0) / 9 + t * 1.3) + 0.15 * sin(Double($0) / 3 - t * 2) }
        // a heartbeat that travels to the left: flat line with a spike every 24 columns
        let shift = Int(t * 16)
        ctx.series["anim.pulseLine"] = (0..<72).map { column -> Double in
            switch (column + shift) % 24 {
            case 8: 0.62
            case 9: 0.25
            case 10: 1.0
            case 11: 0.05
            case 12: 0.6
            case 15, 16: 0.58
            default: 0.45
            }
        }
        // bars that jump between two noise frames, eight frames a second
        let frame = floor(t * 8), mix = t * 8 - frame
        ctx.series["anim.bars"] = (0..<24).map { band -> Double in
            let a = noise(Double(band), frame), b = noise(Double(band), frame + 1)
            let level = a + (b - a) * mix
            // lower bands are louder, like real music
            return max(0.06, min(1, level * (1.05 - Double(band) / 40)))
        }
        ctx.series["anim.fire"] = (0..<72).map { column -> Double in
            let slow = noise(Double(column / 3), floor(t * 5)), fast = noise(Double(column), floor(t * 10))
            return 0.25 + 0.5 * slow + 0.25 * fast
        }
        ctx.series["anim.rain"] = (0..<72).map { column -> Double in
            let offset = noise(Double(column), 7)
            let fall = t * (0.6 + 0.8 * noise(Double(column), 3)) + offset
            return 1 - (fall - floor(fall))
        }
        return ctx
    }
}
