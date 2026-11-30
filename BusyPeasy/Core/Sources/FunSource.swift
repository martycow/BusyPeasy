import Foundation

/// Random things that change on a timer: dice, a coin, a magic 8 ball, a number, a card, a color.
///
/// Settings: `every` — seconds between throws (default 10); `max` — the top of `fun.number` (default 100).
/// A value stays the same for the whole time slot, so every size of a widget shows the same throw.
final class FunSource: DataSource {
    let prefix = "fun"
    let title = "Случайности"
    let paramKeys = ["every", "max"]

    let tokens: [TokenInfo] = [
        TokenInfo("fun.dice", "Кубик, 1–6", "5"),
        TokenInfo("fun.dice2", "Второй кубик, 1–6", "3"),
        TokenInfo("fun.diceSum", "Сумма двух кубиков", "8"),
        TokenInfo("fun.diceIcon", "Значок первого кубика", "dice-5"),
        TokenInfo("fun.dice2Icon", "Значок второго кубика", "dice-3"),
        TokenInfo("fun.coin", "Монетка: Орёл или Решка", "Орёл"),
        TokenInfo("fun.coinIcon", "Значок монетки", "coin-heads"),
        TokenInfo("fun.ball", "Ответ шара предсказаний", "Без сомнений"),
        TokenInfo("fun.ballColor", "Цвет ответа: зелёный, жёлтый или красный", "#34C759"),
        TokenInfo("fun.yesno", "ДА или НЕТ", "ДА"),
        TokenInfo("fun.yesnoColor", "Зелёный для ДА, красный для НЕТ", "#34C759"),
        TokenInfo("fun.number", "Случайное число от 1 до max", "42"),
        TokenInfo("fun.card", "Игральная карта", "Д♥"),
        TokenInfo("fun.cardColor", "Цвет масти", "#FF3B30"),
        TokenInfo("fun.rps", "Камень, Ножницы или Бумага", "Камень"),
        TokenInfo("fun.rpsIcon", "Значок: rock, scissors или paper", "rock"),
        TokenInfo("fun.lotto", "Шесть чисел лотереи", "07 19 23 31 42 45"),
        TokenInfo("fun.color", "Случайный яркий цвет", "#FF2D95"),
        TokenInfo("fun.icon", "Случайный значок", "star"),
        TokenInfo("fun.left", "Секунд до следующего броска", "7"),
        TokenInfo("fun.progress", "Сколько процентов времени до броска прошло", "30"),
    ]

    nonisolated static let answers: [(text: String, tone: Int)] = [
        ("Без сомнений", 1), ("Точно да", 1), ("Да", 1), ("Скорее да", 1), ("Знаки говорят да", 1), ("Можешь быть уверен", 1),
        ("Похоже на то", 1), ("Шансы хорошие", 1),
        ("Спроси позже", 0), ("Пока неясно", 0), ("Сосредоточься", 0), ("Не могу сказать", 0),
        ("Нет", -1), ("Вряд ли", -1), ("Не думаю", -1), ("Точно нет", -1), ("Даже не думай", -1), ("Шансы малы", -1),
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
        ctx.set("fun.coin", heads ? "Орёл" : "Решка")
        ctx.set("fun.coinIcon", heads ? "coin-heads" : "coin-tails")

        let answer = answers[roll(4, answers.count)]
        ctx.set("fun.ball", answer.text)
        ctx.set("fun.ballColor", answer.tone > 0 ? "#34C759" : (answer.tone < 0 ? "#FF3B30" : "#FFD60A"))

        let yes = roll(5, 2) == 0
        ctx.set("fun.yesno", yes ? "ДА" : "НЕТ")
        ctx.set("fun.yesnoColor", yes ? "#34C759" : "#FF3B30")

        ctx.set("fun.number", Double(roll(6, Swift.max(1, top ?? 100)) + 1))

        let ranks = ["2", "3", "4", "5", "6", "7", "8", "9", "10", "В", "Д", "К", "Т"]
        let suit = roll(8, 4)
        ctx.set("fun.card", ranks[roll(7, ranks.count)] + ["♠", "♥", "♦", "♣"][suit])
        ctx.set("fun.cardColor", suit == 1 || suit == 2 ? "#FF3B30" : "#FFFFFF")

        let hand = roll(9, 3)
        ctx.set("fun.rps", ["Камень", "Ножницы", "Бумага"][hand])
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
