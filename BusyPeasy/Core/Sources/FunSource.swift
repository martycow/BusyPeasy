import Foundation

/// Random things that change on a timer: dice, a coin, a magic 8 ball, a number, a card, a color.
///
/// Settings: `every` — seconds between throws (default 10); `max` — the top of `fun.number` (default 100).
/// A value stays the same for the whole time slot, so every size of a widget shows the same throw.
final class FunSource: DataSource {
    let prefix = "fun"
    let title = L("Случайности")
    let paramKeys = ["every", "max"]

    let tokens: [TokenInfo] = [
        TokenInfo("fun.dice", L("Кубик, 1–6"), "5"),
        TokenInfo("fun.dice2", L("Второй кубик, 1–6"), "3"),
        TokenInfo("fun.diceSum", L("Сумма двух кубиков"), "8"),
        TokenInfo("fun.diceIcon", L("Значок первого кубика"), "dice-5"),
        TokenInfo("fun.dice2Icon", L("Значок второго кубика"), "dice-3"),
        TokenInfo("fun.coin", L("Монетка: Орёл или Решка"), L("Орёл")),
        TokenInfo("fun.coinIcon", L("Значок монетки"), "coin-heads"),
        TokenInfo("fun.ball", L("Ответ шара предсказаний"), L("Без сомнений")),
        TokenInfo("fun.ballColor", L("Цвет ответа: зелёный, жёлтый или красный"), "#34C759"),
        TokenInfo("fun.yesno", L("ДА или НЕТ"), L("ДА")),
        TokenInfo("fun.yesnoColor", L("Зелёный для ДА, красный для НЕТ"), "#34C759"),
        TokenInfo("fun.number", L("Случайное число от 1 до max"), "42"),
        TokenInfo("fun.card", L("Игральная карта"), L("Д♥")),
        TokenInfo("fun.cardColor", L("Цвет масти"), "#FF3B30"),
        TokenInfo("fun.rps", L("Камень, Ножницы или Бумага"), L("Камень")),
        TokenInfo("fun.rpsIcon", L("Значок: rock, scissors или paper"), "rock"),
        TokenInfo("fun.lotto", L("Шесть чисел лотереи"), "07 19 23 31 42 45"),
        TokenInfo("fun.color", L("Случайный яркий цвет"), "#FF2D95"),
        TokenInfo("fun.icon", L("Случайный значок"), "star"),
        TokenInfo("fun.left", L("Секунд до следующего броска"), "7"),
        TokenInfo("fun.progress", L("Сколько процентов времени до броска прошло"), "30"),
    ]

    nonisolated static let answers: [(text: String, tone: Int)] = [
        (L("Без сомнений"), 1), (L("Точно да"), 1), (L("Да"), 1), (L("Скорее да"), 1), (L("Знаки говорят да"), 1), (L("Можешь быть уверен"), 1),
        (L("Похоже на то"), 1), (L("Шансы хорошие"), 1),
        (L("Спроси позже"), 0), (L("Пока неясно"), 0), (L("Сосредоточься"), 0), (L("Не могу сказать"), 0),
        (L("Нет"), -1), (L("Вряд ли"), -1), (L("Не думаю"), -1), (L("Точно нет"), -1), (L("Даже не думай"), -1), (L("Шансы малы"), -1),
    ]
    nonisolated static let icons = ["star", "heart", "fire", "cow", "coffee", "tomato", "bolt", "sun", "moon", "bell", "drop", "note", "ghost", "alien", "smile"]

    func now(params: [String: String]) -> DataContext? {
        Self.context(at: Date(), every: Double(params["every"] ?? ""), max: Int(params["max"] ?? ""))
    }

    nonisolated static func context(at date: Date, every: Double?, max top: Int?) -> DataContext {
        let period = Swift.max(1, every ?? 10)
        let t = date.timeIntervalSince1970
        let slot = Int(t / period)
        func roll(_ salt: UInt64, _ count: Int) -> Int { QuoteSource.pick(slot, salt &+ 100, count) }
        var ctx = DataContext()

        let d1 = roll(1, 6) + 1, d2 = roll(2, 6) + 1
        ctx.set("fun.dice", Double(d1))
        ctx.set("fun.dice2", Double(d2))
        ctx.set("fun.diceSum", Double(d1 + d2))
        ctx.set("fun.diceIcon", "dice-\(d1)")
        ctx.set("fun.dice2Icon", "dice-\(d2)")

        let heads = roll(3, 2) == 0
        ctx.set("fun.coin", heads ? L("Орёл") : L("Решка"))
        ctx.set("fun.coinIcon", heads ? "coin-heads" : "coin-tails")

        let answer = answers[roll(4, answers.count)]
        ctx.set("fun.ball", answer.text)
        ctx.set("fun.ballColor", answer.tone > 0 ? "#34C759" : (answer.tone < 0 ? "#FF3B30" : "#FFD60A"))

        let yes = roll(5, 2) == 0
        ctx.set("fun.yesno", yes ? L("ДА") : L("НЕТ"))
        ctx.set("fun.yesnoColor", yes ? "#34C759" : "#FF3B30")

        ctx.set("fun.number", Double(roll(6, Swift.max(1, top ?? 100)) + 1))

        let ranks = ["2", "3", "4", "5", "6", "7", "8", "9", "10", L("В"), L("Д"), L("К"), L("Т")]
        let suit = roll(8, 4)
        ctx.set("fun.card", ranks[roll(7, ranks.count)] + ["♠", "♥", "♦", "♣"][suit])
        ctx.set("fun.cardColor", suit == 1 || suit == 2 ? "#FF3B30" : "#FFFFFF")

        let hand = roll(9, 3)
        ctx.set("fun.rps", [L("Камень"), L("Ножницы"), L("Бумага")][hand])
        ctx.set("fun.rpsIcon", ["rock", "scissors", "paper"][hand])

        // six different numbers out of 45, sorted
        var drawn = Set<Int>()
        var salt: UInt64 = 20
        while drawn.count < 6 {
            drawn.insert(roll(salt, 45) + 1)
            salt += 1
        }
        ctx.set("fun.lotto", drawn.sorted().map { String(format: "%02d", $0) }.joined(separator: " "))

        ctx.set("fun.color", RGBA.hsv(Double(roll(10, 24)) / 24, 0.9, 1).hex)
        ctx.set("fun.icon", icons[roll(11, icons.count)])
        let phase = t / period - Double(slot)
        ctx.set("fun.left", ((1 - phase) * period).rounded(.up))
        ctx.set("fun.progress", phase * 100)
        return ctx
    }
}
