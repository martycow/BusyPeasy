import Foundation

/// Short quotes, sayings and friendly reminders that change on a timer. All text is built in; nothing is downloaded.
///
/// Settings: `every` — seconds before the next one (default 60); `lang` — "ru", "en", or empty for both.
final class QuoteSource: DataSource {
    let prefix = "quote"
    let title = L("Цитаты и фразы")
    let paramKeys = ["every", "lang"]

    let tokens: [TokenInfo] = [
        TokenInfo("quote.text", L("Цитата"), L("Краткость — сестра таланта.")),
        TokenInfo("quote.author", L("Автор"), L("Антон Чехов")),
        TokenInfo("quote.full", L("Цитата и автор одной строкой"), L("Краткость — сестра таланта. — Антон Чехов")),
        TokenInfo("quote.ru", L("Цитата по-русски"), L("Краткость — сестра таланта.")),
        TokenInfo("quote.en", L("Цитата по-английски"), "Don't panic."),
        TokenInfo("quote.tip", L("Короткий совет: размяться, попить воды…"), L("Выпей воды")),
        TokenInfo("quote.cheer", L("Доброе слово"), L("Ты молодец!")),
        TokenInfo("quote.progress", L("Сколько процентов времени до смены прошло"), "40"),
    ]

    nonisolated struct Quote: Sendable {
        var text: String
        var author: String
    }

    // l10n:off — the Russian quotes are content: in English the app shows the English list instead
    nonisolated static let russian: [Quote] = [
        Quote(text: "Краткость — сестра таланта.", author: "Антон Чехов"),
        Quote(text: "В человеке всё должно быть прекрасно.", author: "Антон Чехов"),
        Quote(text: "Рукописи не горят.", author: "Михаил Булгаков"),
        Quote(text: "Красота спасёт мир.", author: "Фёдор Достоевский"),
        Quote(text: "Счастливые часов не наблюдают.", author: "Александр Грибоедов"),
        Quote(text: "Тяжело в учении — легко в бою.", author: "Александр Суворов"),
        Quote(text: "Человек — это звучит гордо.", author: "Максим Горький"),
        Quote(text: "Поехали!", author: "Юрий Гагарин"),
        Quote(text: "Мы в ответе за тех, кого приручили.", author: "Антуан де Сент-Экзюпери"),
        Quote(text: "Я знаю, что ничего не знаю.", author: "Сократ"),
        Quote(text: "Всё течёт, всё меняется.", author: "Гераклит"),
        Quote(text: "Жизнь коротка, искусство вечно.", author: "Гиппократ"),
        Quote(text: "Мыслю, следовательно, существую.", author: "Рене Декарт"),
        Quote(text: "Знание — сила.", author: "Фрэнсис Бэкон"),
        Quote(text: "Пришёл, увидел, победил.", author: "Юлий Цезарь"),
        Quote(text: "Лучшее — враг хорошего.", author: "Вольтер"),
        Quote(text: "Время — деньги.", author: "Бенджамин Франклин"),
        Quote(text: "Быть или не быть — вот в чём вопрос.", author: "Уильям Шекспир"),
        Quote(text: "Познай самого себя.", author: "надпись в Дельфах"),
        Quote(text: "Тише едешь — дальше будешь.", author: "пословица"),
        Quote(text: "Глаза боятся, а руки делают.", author: "пословица"),
        Quote(text: "Дорогу осилит идущий.", author: "пословица"),
        Quote(text: "Семь раз отмерь — один отрежь.", author: "пословица"),
        Quote(text: "Век живи — век учись.", author: "пословица"),
        Quote(text: "Делу время — потехе час.", author: "пословица"),
        Quote(text: "Утро вечера мудренее.", author: "пословица"),
        Quote(text: "Терпение и труд всё перетрут.", author: "пословица"),
        Quote(text: "Ученье — свет, а неученье — тьма.", author: "пословица"),
        Quote(text: "Не откладывай на завтра то, что можно сделать сегодня.", author: "пословица"),
        Quote(text: "Аппетит приходит во время еды.", author: "пословица"),
        Quote(text: "Кончил дело — гуляй смело.", author: "пословица"),
        Quote(text: "Без труда не вытащишь и рыбку из пруда.", author: "пословица"),
        Quote(text: "Лучше поздно, чем никогда.", author: "пословица"),
        Quote(text: "Не всё то золото, что блестит.", author: "пословица"),
        Quote(text: "Под лежачий камень вода не течёт.", author: "пословица"),
        Quote(text: "Повторение — мать учения.", author: "пословица"),
    ]

    // l10n:on
    nonisolated static let english: [Quote] = [
        Quote(text: "Don't panic.", author: "Douglas Adams"),
        Quote(text: "So it goes.", author: "Kurt Vonnegut"),
        Quote(text: "Talk is cheap. Show me the code.", author: "Linus Torvalds"),
        Quote(text: "Premature optimization is the root of all evil.", author: "Donald Knuth"),
        Quote(text: "Make it work, make it right, make it fast.", author: "Kent Beck"),
        Quote(text: "Simple is better than complex.", author: "The Zen of Python"),
        Quote(text: "Readability counts.", author: "The Zen of Python"),
        Quote(text: "Keep it simple, stupid.", author: "Kelly Johnson"),
        Quote(text: "Less is more.", author: "Ludwig Mies van der Rohe"),
        Quote(text: "The medium is the message.", author: "Marshall McLuhan"),
        Quote(text: "Knowledge is power.", author: "Francis Bacon"),
        Quote(text: "I think, therefore I am.", author: "René Descartes"),
        Quote(text: "Time is money.", author: "Benjamin Franklin"),
        Quote(text: "To be, or not to be, that is the question.", author: "William Shakespeare"),
        Quote(text: "The best way out is always through.", author: "Robert Frost"),
        Quote(text: "Not all those who wander are lost.", author: "J. R. R. Tolkien"),
        Quote(text: "Float like a butterfly, sting like a bee.", author: "Muhammad Ali"),
        Quote(text: "Do. Or do not. There is no try.", author: "Yoda"),
        Quote(text: "May the Force be with you.", author: "Star Wars"),
        Quote(text: "Winter is coming.", author: "George R. R. Martin"),
        Quote(text: "Veni, vidi, vici.", author: "Julius Caesar"),
        Quote(text: "Carpe diem.", author: "Horace"),
        Quote(text: "Fortune favors the bold.", author: "Latin proverb"),
        Quote(text: "This too shall pass.", author: "Persian adage"),
        Quote(text: "Well begun is half done.", author: "proverb"),
        Quote(text: "Better late than never.", author: "proverb"),
        Quote(text: "Practice makes perfect.", author: "proverb"),
        Quote(text: "Think different.", author: "Apple"),
        Quote(text: "Just do it.", author: "Nike"),
        Quote(text: "Hello, world!", author: "Brian Kernighan"),
    ]

    nonisolated static let tips = [
        L("Выпей воды"), L("Разомнись"), L("Посмотри вдаль"), L("Расправь плечи"), L("Сделай вдох"), L("Встань и пройдись"), L("Проветри комнату"),
        L("Отдохни 5 минут"), L("Сохрани работу"), L("Улыбнись"), L("Поморгай"), L("Проверь осанку"), L("Съешь фрукт"), L("Позвони близким"),
        L("Убери на столе"), L("Потянись"), L("Разомни шею"), L("Выйди на воздух"),
    ]

    nonisolated static let cheers = [
        L("Ты молодец!"), L("Отличная работа"), L("Так держать!"), L("Ты справишься"), L("Всё получится"), L("Верю в тебя"), L("Хороший день!"),
        L("Ты супер"), L("Ещё чуть-чуть"), L("Горжусь тобой"), L("Вперёд!"), L("Красота!"),
    ]

    func now(params: [String: String]) -> DataContext? {
        Self.context(at: Date(), every: Double(params["every"] ?? ""), lang: params["lang"])
    }

    /// A steady pseudo-random pick for a time slot: the same on every frame and at every widget size.
    nonisolated static func pick(_ slot: Int, _ salt: UInt64, _ count: Int) -> Int {
        guard count > 0 else { return 0 }
        var z = UInt64(bitPattern: Int64(slot)) &+ salt &* 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Int(z % UInt64(count))
    }

    nonisolated static func context(at date: Date, every: Double?, lang: String?) -> DataContext {
        let period = max(5, every ?? 60)
        let t = date.timeIntervalSince1970
        let slot = Int(t / period)
        var ctx = DataContext()
        let ru = russian[pick(slot, 1, russian.count)]
        let en = english[pick(slot, 2, english.count)]
        let chosen: Quote
        switch (lang ?? "").trimmingCharacters(in: .whitespaces).lowercased() {
        case "ru": chosen = ru
        case "en": chosen = en
        // no choice: both lists in Russian, only the English one in English
        default: chosen = Loc.isRussian && pick(slot, 3, 2) == 0 ? ru : en
        }
        ctx.set("quote.text", chosen.text)
        ctx.set("quote.author", chosen.author)
        ctx.set("quote.full", chosen.text + " — " + chosen.author)
        ctx.set("quote.ru", ru.text)
        ctx.set("quote.en", en.text)
        ctx.set("quote.tip", tips[pick(slot, 4, tips.count)])
        ctx.set("quote.cheer", cheers[pick(slot, 5, cheers.count)])
        ctx.set("quote.progress", (t / period - Double(slot)) * 100)
        return ctx
    }
}
