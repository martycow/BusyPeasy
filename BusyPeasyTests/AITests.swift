import CoreGraphics
import Foundation
import Testing
@testable import BusyPeasy

/// Answers requests from a list instead of the network, and remembers what was asked.
nonisolated final class StubTransport: AITransport, @unchecked Sendable {
    enum Reply {
        case http(Int, String)
        case fail(URLError.Code)
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private var seen: [URLRequest] = []

    init(_ replies: [Reply]) { self.replies = replies }

    var requests: [URLRequest] { lock.withLock { seen } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply: Reply? = lock.withLock {
            seen.append(request)
            return replies.isEmpty ? nil : replies.removeFirst()
        }
        switch reply {
        case .http(let status, let body):
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        case .fail(let code):
            throw URLError(code)
        case nil:
            throw URLError(.badServerResponse)
        }
    }
}

nonisolated func bodyJSON(_ request: URLRequest) -> [String: Any] {
    guard let data = request.httpBody else { return [:] }
    return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
}

nonisolated func chatAnswer(_ text: String) -> String {
    let data = try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["role": "assistant", "content": text], "finish_reason": "stop"]]])
    return String(decoding: data, as: UTF8.self)
}

nonisolated func claudeAnswer(_ text: String) -> String {
    let data = try! JSONSerialization.data(withJSONObject: ["type": "message", "content": [["type": "text", "text": text]], "stop_reason": "end_turn"])
    return String(decoding: data, as: UTF8.self)
}

/// A picture drawn with CoreGraphics. `draw` works in a top-left coordinate system.
nonisolated func makeImage(_ width: Int, _ height: Int, background: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 1), draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    ctx.setFillColor(red: background.0, green: background.1, blue: background.2, alpha: background.3)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    draw(ctx)
    return ctx.makeImage()!
}

nonisolated func isRed(_ p: RGBA) -> Bool { p.a > 0 && p.r > 150 && p.g < 110 && p.b < 110 }
nonisolated func isGreen(_ p: RGBA) -> Bool { p.a > 0 && p.g > 150 && p.r < 110 && p.b < 110 }
nonisolated func isDark(_ p: RGBA) -> Bool { p.a == 0 || (p.r < 9 && p.g < 9 && p.b < 9) }

@MainActor
struct AITests {
    // MARK: Pixel answers

    static let heartRows = [".rr..rr.", "rprrrrrr", "rprrrrrr", "rrrrrrrr", ".rrrrrr.", "..rrrr..", "...rr...", "........"]

    @Test func pixelAnswerCleanJSON() throws {
        let text = ##"{"palette": {"r": "#FF3B30", "p": "#FF8A80"}, "rows": [".rr..rr.", "rprrrrrr", "rprrrrrr", "rrrrrrrr", ".rrrrrr.", "..rrrr..", "...rr...", "........"]}"##
        let answer = try PixelAnswerParser.parse(text, target: .icon8)
        #expect(answer.buffer.width == 8 && answer.buffer.height == 8)
        #expect(answer.notes.isEmpty)
        #expect(answer.buffer[1, 0] == RGBA(hex: "#FF3B30"))
        #expect(answer.buffer[1, 1] == RGBA(hex: "#FF8A80"))
        #expect(answer.buffer[0, 0].a == 0 && answer.buffer[7, 7].a == 0)
        #expect(answer.buffer.colorCount == 2)
    }

    @Test func pixelAnswerWithFenceProseAndThinking() throws {
        let text = """
        <think>
        The user wants a heart. {"rows": ["not this one"]} Let me count the columns…
        </think>
        Вот рисунок:

        ```json
        {
          "palette": {"R": "#ff3b30", "p": "#FF8A80"},
          "rows": [".rr..rr.", "rprrrrrr", "rprrrrrr", "rrrrrrrr", ".rrrrrr", "..rrrr...", "...rr...", "........"]
        }
        ```
        Надеюсь, подойдёт!
        """
        let answer = try PixelAnswerParser.parse(text, target: .icon8)
        #expect(answer.buffer.width == 8 && answer.buffer.height == 8)
        #expect(isRed(answer.buffer[1, 0]), "an upper-case palette key must match lower-case rows")
        #expect(!answer.notes.isEmpty, "uneven rows are repaired and reported")
        #expect(!answer.buffer.isBlank)
    }

    @Test func pixelAnswerBrokenJSONAndLooseFormats() throws {
        // a trailing comma and single quotes: not JSON, read line by line
        let broken = """
        {
          'palette': {'a': '#00FF00', 'b': '#0000FF',},
          'rows': [
            'aaaa....',
            'aaaa....',
            '....bbbb',
            '....bbbb',
            'aaaa....',
            'aaaa....',
            '....bbbb',
            '....bbbb',
          ]
        }
        """
        let a = try PixelAnswerParser.parse(broken, target: .icon8)
        #expect(isGreen(a.buffer[0, 0]) && a.buffer[7, 0].a == 0)
        #expect(a.buffer[7, 7] == RGBA(hex: "#0000FF"))

        // no JSON at all: a legend and bare rows
        let loose = "Palette:\na = #FF0000\nb = #00FF00\n\nRows:\n" + Array(repeating: "aabbaabb", count: 8).joined(separator: "\n") + "\nDone."
        let b = try PixelAnswerParser.parse(loose, target: .icon8)
        #expect(isRed(b.buffer[0, 0]) && isGreen(b.buffer[2, 5]))

        // rows as lists of palette indices
        let grid = ##"{"palette": ["#000000", "#FF0000"], "pixels": [[0,1,1,0],[1,1,1,1],[1,1,1,1],[0,1,1,0]]}"##
        let c = try PixelAnswerParser.parse(grid, width: 4, height: 4)
        #expect(isRed(c.buffer[1, 0]) && c.buffer[0, 0].a == 0)

        // the app's own icon letters work without a palette
        let letters = try PixelAnswerParser.parse(#"{"rows": ["r..g", "....", "....", "b..#"]}"#, width: 4, height: 4)
        #expect(letters.buffer[0, 0] == IconLibrary.letters["r"] && letters.buffer[3, 3] == .white)
    }

    @Test func pixelAnswerIsFittedToTheTarget() throws {
        // 6×6 answer for an 8×8 target: centered
        let small = ##"{"palette": {"a": "#FFFFFF"}, "rows": ["aaaaaa", "a....a", "a....a", "a....a", "a....a", "aaaaaa"]}"##
        // 6 rows of 8 is the least that is accepted for 8 rows
        let padded = try PixelAnswerParser.parse(##"{"palette": {"a": "#FFFFFF"}, "rows": ["aaaaaaaa", "a......a", "a......a", "a......a", "a......a", "aaaaaaaa"]}"##, target: .icon8)
        #expect(padded.buffer[0, 1] == .white && padded.buffer[0, 0].a == 0 && padded.buffer[0, 7].a == 0)
        #expect(throws: PixelParseError.self) { try PixelAnswerParser.parse(small, target: .icon16) }

        // a full-screen answer with rows one character off still comes out 72×16
        var rows = Array(repeating: String(repeating: "a", count: 72), count: 16)
        rows[3] = String(repeating: "a", count: 71)
        rows[9] = String(repeating: "a", count: 73)
        let data = try JSONSerialization.data(withJSONObject: ["palette": ["a": "#FF9500"], "rows": rows])
        let wide = try PixelAnswerParser.parse(String(decoding: data, as: UTF8.self), target: .full)
        #expect(wide.buffer.width == 72 && wide.buffer.height == 16 && !wide.notes.isEmpty)
    }

    @Test func pixelAnswerProblemsAreReported() {
        func problems(_ text: String, _ target: PixelTarget) -> [String] {
            do {
                _ = try PixelAnswerParser.parse(text, target: target)
                return []
            } catch let error as PixelParseError {
                return error.problems
            } catch {
                return ["other"]
            }
        }
        #expect(problems("Извините, я не умею рисовать.", .icon8).first?.contains("No picture") == true)
        let short = problems(##"{"palette": {"a": "#FFFFFF"}, "rows": ["aaaaaaaa", "aaaaaaaa"]}"##, .icon8)
        #expect(short.contains { $0.contains("Expected 8 rows, got 2") })
        let narrow = problems(##"{"palette": {"a": "#FFFFFF"}, "rows": ["aaa", "aaa", "aaa", "aaa", "aaa", "aaa", "aaa", "aaa"]}"##, .icon12)
        #expect(narrow.contains { $0.contains("exactly 12 characters") })
        let empty = problems(##"{"palette": {"a": "#FFFFFF"}, "rows": ["........", "........", "........", "........", "........", "........", "........", "........"]}"##, .icon8)
        #expect(empty.contains { $0.contains("empty") })
        let noColors = problems(#"{"palette": {}, "rows": ["ZZZZZZZZ", "ZZZZZZZZ", "ZZZZZZZZ", "ZZZZZZZZ", "ZZZZZZZZ", "ZZZZZZZZ", "ZZZZZZZZ", "ZZZZZZZZ"]}"#, .icon8)
        #expect(noColors.contains { $0.contains("no color") })
        let dark = problems(##"{"palette": {"a": "#050505"}, "rows": ["aaaaaaaa", "aaaaaaaa", "aaaaaaaa", "aaaaaaaa", "aaaaaaaa", "aaaaaaaa", "aaaaaaaa", "aaaaaaaa"]}"##, .icon8)
        #expect(dark.contains { $0.contains("too dark") })
    }

    @Test func pixelPromptNamesTheExactSize() {
        for target in PixelTarget.allCases {
            let prompt = PixelPrompt.pixels("кот", target: target, colors: 6, allowText: false)
            #expect(prompt.contains("exactly \(target.width) columns wide and \(target.height) rows high"))
            #expect(prompt.contains("кот") && prompt.contains("at most 6 colors") && prompt.contains("No letters"))
        }
        #expect(PixelPrompt.pixels("x", target: .full, colors: 6, allowText: true).contains("Letters and digits are allowed"))
    }

    // MARK: Image → pixels

    /// A wide scene on black: a red disc on the left, a green block on the right.
    static func scene(_ w: Int, _ h: Int) -> CGImage {
        makeImage(w, h) { ctx in
            let u = CGFloat(h)
            ctx.setFillColor(red: 1, green: 0.1, blue: 0.1, alpha: 1)
            ctx.fillEllipse(in: CGRect(x: CGFloat(w) * 0.1, y: u * 0.2, width: u * 0.6, height: u * 0.6))
            ctx.setFillColor(red: 0.1, green: 0.9, blue: 0.2, alpha: 1)
            ctx.fill(CGRect(x: CGFloat(w) * 0.6, y: u * 0.25, width: CGFloat(w) * 0.3, height: u * 0.5))
        }
    }

    @Test func imageConvertsToEveryTargetSize() throws {
        let source = try #require(SourceBitmap(cgImage: Self.scene(1536, 512)))
        #expect(max(source.width, source.height) == SourceBitmap.maxSide)
        for target in PixelTarget.allCases {
            var options = ConversionOptions.preferred(for: target)
            options.fit = .fit
            options.trim = false
            let out = ImageConversion.convert(source, to: target, options: options)
            #expect(out.width == target.width && out.height == target.height, "\(target.rawValue)")
            #expect(!out.isBlank, "\(target.rawValue) is blank")
            #expect(out.pixels.allSatisfy { $0.a == 255 }, "black background mode gives opaque pixels")
            #expect(out.pixels.contains(where: isRed) && out.pixels.contains(where: isGreen), "\(target.rawValue) lost a shape")
            #expect(out.colorCount <= options.colors, "\(target.rawValue) has \(out.colorCount) colors")
            // red stays left of green
            let redX = out.pixels.indices.filter { isRed(out.pixels[$0]) }.map { $0 % out.width }.max() ?? 0
            let greenX = out.pixels.indices.filter { isGreen(out.pixels[$0]) }.map { $0 % out.width }.min() ?? 0
            #expect(redX < greenX, "\(target.rawValue)")
        }
    }

    @Test func fillCropsTheCentralBandOfATallPicture() throws {
        // 3:2 picture as an image model without wide sizes gives it: the subject in the middle third,
        // junk above and below that must not reach a 72×16 screen.
        let image = makeImage(1536, 1024) { ctx in
            ctx.setFillColor(red: 0, green: 0.2, blue: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 40, width: 1536, height: 200))
            ctx.fill(CGRect(x: 0, y: 800, width: 1536, height: 180))
            ctx.setFillColor(red: 1, green: 0.1, blue: 0.1, alpha: 1)
            ctx.fill(CGRect(x: 100, y: 400, width: 1336, height: 224))
        }
        let source = try #require(SourceBitmap(cgImage: image))
        var options = ConversionOptions()
        options.fit = .fill
        let fill = ImageConversion.convert(source, to: .full, options: options)
        #expect(fill.pixels.contains(where: isRed))
        #expect(!fill.pixels.contains { $0.b > 150 && $0.r < 100 }, "the cropped-away bands must not show")
        #expect(abs(ImagePlan.keptHeight(.full, in: "1536x1024") - 1.0 / 3) < 0.01)

        // "fit" shows the whole picture, so the blue bands appear; moving the crop up brings the top band in
        options.fit = .fit
        #expect(ImageConversion.convert(source, to: .full, options: options).pixels.contains { $0.b > 150 && $0.r < 100 })
        options.fit = .fill
        options.offsetY = -1
        #expect(ImageConversion.convert(source, to: .full, options: options).pixels.contains { $0.b > 150 && $0.r < 100 })
    }

    @Test func backgroundAndTrimOptions() throws {
        // a small blue square on a white page
        let image = makeImage(400, 400, background: (1, 1, 1, 1)) { ctx in
            ctx.setFillColor(red: 0.1, green: 0.3, blue: 1, alpha: 1)
            ctx.fill(CGRect(x: 160, y: 160, width: 80, height: 80))
        }
        let source = try #require(SourceBitmap(cgImage: image))
        var options = ConversionOptions()
        options.fit = .fit
        options.background = .keep
        let kept = ImageConversion.convert(source, to: .icon16, options: options)
        #expect(kept[0, 0].r > 200 && kept[0, 0].g > 200, "keep leaves the white page")

        options.background = .black
        let black = ImageConversion.convert(source, to: .icon16, options: options)
        #expect(black[0, 0] == .black && black[8, 8].b > 150)
        let small = black.pixels.filter { !isDark($0) }.count

        options.background = .transparent
        let clear = ImageConversion.convert(source, to: .icon16, options: options)
        #expect(clear[0, 0].a == 0 && clear[8, 8].a == 255)

        options.trim = true
        let trimmed = ImageConversion.convert(source, to: .icon16, options: options)
        #expect(trimmed.pixels.filter { !isDark($0) }.count > small * 4, "trim makes the subject fill the icon")
        #expect(trimmed[0, 0].a == 255 && trimmed[15, 15].a == 255)
    }

    @Test func colorLimitAndTransparentSource() throws {
        // a rainbow gradient
        let image = makeImage(720, 160) { ctx in
            for x in 0..<72 {
                let c = RGBA.hsv(Double(x) / 72, 1, 1)
                ctx.setFillColor(red: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
                ctx.fill(CGRect(x: x * 10, y: 0, width: 10, height: 160))
            }
        }
        let source = try #require(SourceBitmap(cgImage: image))
        var options = ConversionOptions()
        options.background = .keep
        options.colors = 0
        #expect(ImageConversion.convert(source, to: .full, options: options).colorCount > 20)
        for limit in [2, 4, 8, 16] {
            options.colors = limit
            let out = ImageConversion.convert(source, to: .full, options: options)
            #expect(out.colorCount <= limit && out.colorCount >= 2)
        }

        // a transparent PNG: the empty part stays unlit
        let hollow = makeImage(256, 256, background: (0, 0, 0, 0)) { ctx in
            ctx.setFillColor(red: 1, green: 0.8, blue: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 256))
        }
        let png = try #require(PixelBuffer.from(cgImage: hollow, width: 256, height: 256).pngData())
        let fromFile = try #require(SourceBitmap(data: png))
        var o = ConversionOptions()
        o.background = .transparent
        let out = ImageConversion.convert(fromFile, to: .icon8, options: o)
        #expect(out[1, 4].a == 255 && out[6, 4].a == 0)
        #expect(SourceBitmap(data: Data("not a picture".utf8)) == nil)
    }

    @Test func imagePlanFitsWhatTheAPIAllows() {
        // sizes must be multiples of 16 with a ratio of at most 3:1
        for target in PixelTarget.allCases {
            for model in ["gpt-image-2.6-flare", "gpt-image-2", "gpt-image-1.5", "gpt-image-1-mini"] {
                let plan = ImagePlan.plan(for: target, model: model)
                for size in [plan.size, plan.fallback] {
                    let parts = size.split(separator: "x").compactMap { Int($0) }
                    #expect(parts.count == 2 && parts[0] % 16 == 0 && parts[1] % 16 == 0)
                    #expect(Double(parts[0]) / Double(parts[1]) <= 3.0 && Double(parts[1]) / Double(parts[0]) <= 3.0)
                }
                #expect(["1024x1024", "1536x1024", "1024x1536"].contains(plan.fallback))
                if !ImagePlan.acceptsAnySize(model) { #expect(plan.size == plan.fallback) }
            }
        }
        let wide = ImagePlan.plan(for: .full, model: "gpt-image-2.6-flare")
        #expect(wide.size == "1536x512" && wide.composition.contains("middle 67%"))
        let old = ImagePlan.plan(for: .full, model: "gpt-image-1.5")
        #expect(old.size == "1536x1024" && old.composition.contains("middle 33%"))
        #expect(wide.usingFallback(for: .full) == old)
        let prompt = PixelPrompt.image("рыжий кот", target: .full, plan: wide, colors: 6, allowText: false)
        #expect(prompt.contains("рыжий кот") && prompt.contains("72×16") && prompt.contains("black") && prompt.contains("No text"))
    }

    // MARK: Widgets

    static func setUp() -> (WidgetCatalog, DataContext) {
        AppBootstrap.registerSources()
        return (WidgetCatalog.live(), DataHub.shared.sampleOnlyContext)
    }

    static let goodWidget = """
    {
      "id": "user.week", "name": "Неделя", "category": "Время", "summary": "Сколько процентов недели прошло.", "symbol": "calendar", "refresh": 60,
      "params": [{"key": "color", "label": "Цвет", "kind": "color", "value": "#FFD60A"}],
      "layouts": {
        "third": [{"kind": "text", "x": 12, "y": 2, "align": "center", "font": "medium", "color": "{{param.color}}", "text": "{{time.weekPercent}}%"},
                  {"kind": "bar", "x": 2, "y": 12, "w": 20, "h": 2, "value": "{{time.weekPercent}}", "color": "{{param.color}}"}],
        "half": [{"kind": "icon", "x": 1, "y": 4, "icon": "calendar", "color": "white"},
                 {"kind": "text", "x": 35, "y": 3, "align": "right", "font": "large", "color": "{{param.color}}", "text": "{{time.weekPercent}}%"}],
        "full": [{"kind": "text", "x": 2, "y": 1, "font": "tiny", "color": "gray", "text": "НЕДЕЛЯ"},
                 {"kind": "text", "x": 70, "y": 1, "align": "right", "font": "tiny", "color": "{{param.color}}", "text": "{{time.weekPercent}}%"},
                 {"kind": "bar", "x": 2, "y": 9, "w": 68, "h": 5, "value": "{{time.weekPercent}}", "color": "{{param.color}}", "style": "segments", "radius": 7}]
      }
    }
    """

    @Test func goodWidgetPassesValidation() throws {
        let (catalog, ctx) = Self.setUp()
        let widget = try WidgetAnswerParser.parse("Готово:\n```json\n" + Self.goodWidget + "\n```")
        #expect(widget.name == "Неделя" && widget.supportedSizes.count == 3)
        let problems = WidgetValidator.problems(widget, catalog: catalog, context: ctx)
        #expect(problems.isEmpty, "\(problems.map(\.english))")
    }

    @Test func builtinWidgetsPassValidation() {
        // the validator must not cry wolf on the widgets that ship with the app
        let (catalog, ctx) = Self.setUp()
        for widget in WidgetLibrary.shared.widgets.filter(\.builtin) {
            let problems = WidgetValidator.problems(widget, catalog: catalog, context: ctx)
            #expect(problems.isEmpty, "\(widget.id): \(problems.map(\.english))")
        }
    }

    @Test func widgetProblemsAreEachReported() throws {
        let (catalog, ctx) = Self.setUp()
        func problems(_ edit: (inout WidgetDefinition) -> Void) throws -> [String] {
            var widget = try WidgetAnswerParser.parse(Self.goodWidget)
            edit(&widget)
            return WidgetValidator.problems(widget, catalog: catalog, context: ctx).map(\.english)
        }
        // unknown key
        let unknownKey = try problems { $0.layouts["full"]![1].text = "{{nosuch.temp}}°" }
        #expect(unknownKey.count == 1 && unknownKey[0].contains("\"nosuch.temp\" does not exist") && unknownKey[0].contains("Sources that exist"))
        let unknownKeyOfKnownSource = try problems { $0.layouts["full"]![1].text = "{{time.untilFriday}}" }
        #expect(unknownKeyOfKnownSource.contains { $0.contains("time.untilFriday") && $0.contains("time.weekPercent") })
        // missing size
        let missing = try problems { $0.layouts["half"] = nil }
        #expect(missing.count == 1 && missing[0].contains("\"half\"") && missing[0].contains("36×16"))
        // blank drawing
        let blank = try problems { w in
            for i in w.layouts["third"]!.indices { w.layouts["third"]![i].visibleIf = "{{time.year}} < 1990" }
        }
        #expect(blank.count == 1 && blank[0].contains("\"third\" draws nothing"))
        let blackOnBlack = try problems { w in
            w.layouts["half"] = [w.layouts["half"]![1]]
            w.layouts["half"]![0].color = "#000000"
        }
        #expect(blackOnBlack.contains { $0.contains("\"half\" draws nothing") })
        // unknown icon, undeclared setting, a history that is not one, text that does not fit
        let icon = try problems { $0.layouts["half"]![0].icon = "unicorn" }
        #expect(icon.count == 1 && icon[0].contains("\"unicorn\" does not exist") && icon[0].contains("calendar"))
        let symbol = try problems { $0.layouts["half"]![0].icon = "sf:no.such.symbol.ever" }
        #expect(symbol.contains { $0.contains("SF Symbol") })
        let goodSymbol = try problems { $0.layouts["half"]![0].icon = "sf:calendar" }
        #expect(goodSymbol.isEmpty)
        let param = try problems { $0.layouts["full"]![0].color = "{{param.accent}}" }
        #expect(param.contains { $0.contains("param.accent") })
        let spark = try problems { w in
            var layer = Layer(kind: .spark, x: 0, y: 8, w: 24, h: 8)
            layer.series = "time.weekPercent"
            w.layouts["third"]!.append(layer)
        }
        #expect(spark.contains { $0.contains("history key") && $0.contains("sys.cpu.history") })
        // long enough to stick out whatever the sample value is
        let wide = try problems {
            $0.layouts["third"]![0].font = .huge
            $0.layouts["third"]![0].text = "{{time.weekPercent}}% недели"
        }
        #expect(wide.contains { $0.contains("px wide") && $0.contains("24-pixel canvas") }, "\(wide)")
    }

    @Test func widgetAnswerParserRepairsAndExplains() throws {
        // numbers where strings are expected and the other way round
        let loose = """
        {"widget": {"name": "Тест", "refresh": "5", "params": [{"key": "n", "label": "N", "kind": "number", "value": 3}],
          "layouts": {"THIRD": [{"kind": "Bar", "x": "2", "y": 7.0, "w": 20, "h": 2, "value": 50, "min": "0", "max": 100, "blink": null}],
                      "half": [{"kind": "text", "x": 1, "y": 1, "text": 42}], "full": [{"kind": "text", "x": 1, "y": 1, "text": "ok", "font": "TINY"}]}}}
        """
        let widget = try WidgetAnswerParser.parse(loose)
        #expect(widget.id == "user.widget" && widget.refresh == 5 && widget.params[0].value == "3")
        let bar = try #require(widget.layouts["third"]?.first)
        #expect(bar.kind == .bar && bar.x == 2 && bar.y == 7 && bar.value == "50" && bar.min == 0)
        #expect(widget.layouts["half"]?.first?.text == "42" && widget.layouts["full"]?.first?.font == .tiny)

        func problem(_ text: String) -> String {
            do {
                _ = try WidgetAnswerParser.parse(text)
                return ""
            } catch let error as WidgetParseError {
                return error.problem.english
            } catch {
                return "other"
            }
        }
        #expect(problem("Я не могу этого сделать.").contains("No widget found"))
        #expect(problem(#"{"name": "x", "layouts": {"full": [{"kind": "text", "x": 0, "y": 0, "text": "a", "font": "giant"}]}}"#).contains("Allowed fonts: tiny"))
        #expect(problem(#"{"name": "x", "layouts": {"full": [{"kind": "label", "x": 0, "y": 0}]}}"#).contains("Allowed layer kinds: text"))
        #expect(problem(#"{"name": "x", "layouts": {"full": [{"x": 0, "y": 0}]}}"#).contains("kind"))
    }

    @Test func widgetPromptListsOnlyWhatExists() {
        let (catalog, _) = Self.setUp()
        let prompt = WidgetPrompt.build(description: "время до пятницы и процент рабочей недели", catalog: catalog)
        #expect(prompt.contains("время до пятницы"))
        for source in DataHub.shared.sources {
            for token in source.tokens { #expect(prompt.contains(token.key), "\(token.key) is not in the prompt") }
        }
        for name in IconLibrary.shared.names { #expect(prompt.contains(name)) }
        for kind in Layer.Kind.allCases { #expect(prompt.contains(kind.rawValue)) }
        for font in FontID.allCases { #expect(prompt.contains("- \(font.rawValue): cell")) }
        for size in WidgetSize.allCases { #expect(prompt.contains("\"\(size.rawValue)\" = \(size.width)×16")) }
        #expect(prompt.contains("sys.cpu.history") && prompt.contains("Histories"))
        #expect(prompt.contains("## Examples of real widgets") && !catalog.examples.isEmpty)
        #expect(prompt.range(of: "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-", options: .regularExpression) == nil, "layer ids are stripped from the examples")
        #expect(catalog.keys.contains("time.weekPercent") && catalog.seriesKeys.contains("sys.cpu.history"))
    }

    @Test func widgetGeneratorSendsProblemsBackOnce() async throws {
        let (catalog, ctx) = Self.setUp()
        let bad = Self.goodWidget.replacingOccurrences(of: "\"font\": \"tiny\", \"color\": \"{{param.color}}\", \"text\": \"{{time.weekPercent}}%\"",
                                                       with: "\"font\": \"tiny\", \"color\": \"{{param.color}}\", \"text\": \"{{work.week}}%\"")
        try #require(bad != Self.goodWidget)
        let transport = StubTransport([.http(200, claudeAnswer(bad)), .http(200, claudeAnswer(Self.goodWidget))])
        let provider = AnthropicProvider(apiKey: "test-key", transport: transport)
        var steps: [String] = []
        let result = try await WidgetGenerator.generate(description: "процент недели", provider: provider, model: "claude-test", catalog: catalog, context: ctx) { steps.append($0) }
        #expect(result.attempts == 2 && result.problems.isEmpty && result.widget.name == "Неделя")
        #expect(steps.count == 2)
        try #require(transport.requests.count == 2)
        let second = bodyJSON(transport.requests[1])
        let messages = try #require(second["messages"] as? [[String: Any]])
        #expect(messages.count == 3 && messages[1]["role"] as? String == "assistant")
        #expect((messages[2]["content"] as? String)?.contains("\"work.week\" does not exist") == true)

        // a clean first answer is not sent back
        let once = StubTransport([.http(200, claudeAnswer(Self.goodWidget))])
        let first = try await WidgetGenerator.generate(description: "процент недели", provider: AnthropicProvider(apiKey: "k", transport: once), model: "m", catalog: catalog, context: ctx)
        #expect(first.attempts == 1 && once.requests.count == 1)

        // two unreadable answers are an error, after exactly two requests
        let hopeless = StubTransport([.http(200, claudeAnswer("не знаю")), .http(200, claudeAnswer("{}"))])
        await #expect(throws: AIError.self) {
            _ = try await WidgetGenerator.generate(description: "x", provider: AnthropicProvider(apiKey: "k", transport: hopeless), model: "m", catalog: catalog, context: ctx)
        }
        #expect(hopeless.requests.count == 2)

        // still wrong after the second try: the widget is returned with what is wrong
        let stubborn = StubTransport([.http(200, claudeAnswer(bad)), .http(200, claudeAnswer(bad))])
        let flawed = try await WidgetGenerator.generate(description: "x", provider: AnthropicProvider(apiKey: "k", transport: stubborn), model: "m", catalog: catalog, context: ctx)
        #expect(flawed.attempts == 2 && flawed.problems.count == 1)
    }

    // MARK: Requests

    @Test func openAIRequests() throws {
        let provider = OpenAIProvider(apiKey: "sk-test-123")
        let models = try provider.modelsRequest()
        #expect(models.url?.absoluteString == "https://api.openai.com/v1/models")
        #expect(models.httpMethod == "GET" && models.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-123")

        let text = try provider.textRequest(AITextRequest(model: "gpt-test", system: "be brief", messages: [.user("hi"), .assistant("yo"), .user("again")]))
        #expect(text.url?.absoluteString == "https://api.openai.com/v1/chat/completions" && text.httpMethod == "POST")
        #expect(text.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-123")
        #expect(text.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = bodyJSON(text)
        #expect(body["model"] as? String == "gpt-test" && body["max_completion_tokens"] as? Int == 16000)
        #expect(body["temperature"] == nil && body["max_tokens"] == nil)
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"]! } == ["developer", "user", "assistant", "user"])
        #expect(messages[0]["content"] == "be brief" && messages[3]["content"] == "again")

        let image = try provider.imageRequest(AIImageRequest(model: "gpt-image-2.6-flare", prompt: "a cat", size: "1536x512", quality: "low"))
        #expect(image.url?.absoluteString == "https://api.openai.com/v1/images/generations" && image.httpMethod == "POST")
        let imageBody = bodyJSON(image)
        #expect(imageBody["model"] as? String == "gpt-image-2.6-flare" && imageBody["prompt"] as? String == "a cat")
        #expect(imageBody["size"] as? String == "1536x512" && imageBody["n"] as? Int == 1 && imageBody["quality"] as? String == "low")
        #expect(imageBody["response_format"] == nil, "GPT image models reject response_format")
        #expect(bodyJSON(try provider.imageRequest(AIImageRequest(model: "m", prompt: "p", size: "1024x1024", quality: "auto")))["quality"] == nil)

        // answers
        #expect(try provider.parseText(Data(chatAnswer("привет").utf8)) == "привет")
        let png = Data([1, 2, 3, 4]).base64EncodedString()
        #expect(try provider.parseImage(Data(#"{"created": 1, "data": [{"b64_json": "\#(png)"}]}"#.utf8)) == .data(Data([1, 2, 3, 4])))
        #expect(try provider.parseImage(Data(#"{"data": [{"url": "https://example.com/a.png"}]}"#.utf8)) == .url(URL(string: "https://example.com/a.png")!))
        let list = try provider.parseModels(Data(#"{"object": "list", "data": [{"id": "gpt-6.2-astra", "created": 5}, {"id": "gpt-image-2.6-flare", "created": 9}, {"id": "text-embedding-3-small", "created": 1}, {"id": "gpt-audio-mini", "created": 3}, {"id": "o4-mini", "created": 2}, {"id": "whisper-1", "created": 1}]}"#.utf8))
        #expect(list.map(\.id) == ["gpt-image-2.6-flare", "gpt-6.2-astra", "o4-mini"])
        #expect(list.filter(\.makesImages).map(\.id) == ["gpt-image-2.6-flare"])

        // no key: an explanation, before anything is sent
        #expect(throws: AIError.noKey(.openai)) { try OpenAIProvider(apiKey: "").modelsRequest() }
    }

    @Test func anthropicRequests() throws {
        let provider = AnthropicProvider(apiKey: "sk-ant-test")
        let models = try provider.modelsRequest()
        #expect(models.url?.absoluteString == "https://api.anthropic.com/v1/models?limit=1000" && models.httpMethod == "GET")
        #expect(models.value(forHTTPHeaderField: "Authorization") == "Bearer sk-ant-test")
        #expect(models.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")

        let text = try provider.textRequest(AITextRequest(model: "claude-test", system: "be brief", messages: [.user("hi")], maxTokens: 500))
        #expect(text.url?.absoluteString == "https://api.anthropic.com/v1/messages" && text.httpMethod == "POST")
        #expect(text.value(forHTTPHeaderField: "Authorization") == "Bearer sk-ant-test")
        #expect(text.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(text.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = bodyJSON(text)
        #expect(body["model"] as? String == "claude-test" && body["max_tokens"] as? Int == 500 && body["system"] as? String == "be brief")
        #expect(body["temperature"] == nil && body["top_p"] == nil, "sampling parameters are a 400 in this API version")
        #expect((body["messages"] as? [[String: String]]) == [["role": "user", "content": "hi"]])
        #expect(bodyJSON(try provider.textRequest(AITextRequest(model: "m", messages: [.user("x")])))["system"] == nil)

        #expect(try provider.parseText(Data(#"{"content": [{"type": "thinking", "thinking": "hmm"}, {"type": "text", "text": "да"}], "stop_reason": "end_turn"}"#.utf8)) == "да")
        let list = try provider.parseModels(Data(#"{"data": [{"type": "model", "id": "claude-opus-5-5", "display_name": "Claude Opus 5.5"}], "has_more": false}"#.utf8))
        #expect(list == [AIModelInfo(id: "claude-opus-5-5", name: "Claude Opus 5.5")])

        // Claude has no image endpoint, and says so in words
        #expect(throws: AIError.self) { try provider.imageRequest(AIImageRequest(model: "m", prompt: "p", size: "1024x1024")) }
        #expect(throws: AIError.noKey(.anthropic)) { try AnthropicProvider(apiKey: "").textRequest(AITextRequest(model: "m", messages: [])) }
    }

    @Test func lmStudioRequests() throws {
        let provider = LMStudioProvider()
        let models = try provider.modelsRequest()
        #expect(models.url?.absoluteString == "http://127.0.0.1:1234/v1/models" && models.httpMethod == "GET")
        #expect(models.value(forHTTPHeaderField: "Authorization") == nil, "no key by default")

        // an edited address, with a trailing slash, and a token
        let custom = LMStudioProvider(baseURL: "http://192.168.1.20:8080/v1/ ", token: "lm-token")
        let text = try custom.textRequest(AITextRequest(model: "qwen/qwen3-8b", system: "be brief", messages: [.user("hi")]))
        #expect(text.url?.absoluteString == "http://192.168.1.20:8080/v1/chat/completions" && text.httpMethod == "POST")
        #expect(text.value(forHTTPHeaderField: "Authorization") == "Bearer lm-token")
        let body = bodyJSON(text)
        #expect(body["model"] as? String == "qwen/qwen3-8b" && body["stream"] as? Bool == false && body["temperature"] != nil)
        #expect(body["max_tokens"] == nil && body["max_completion_tokens"] == nil)
        #expect((body["messages"] as? [[String: String]])?.map { $0["role"]! } == ["system", "user"])
        #expect(bodyJSON(try custom.textRequest(AITextRequest(model: "m", messages: [.user("x")], maxTokens: 64)))["max_tokens"] as? Int == 64)

        let list = try provider.parseModels(Data(#"{"data": [{"id": "google/gemma-3-12b", "object": "model"}, {"id": "qwen/qwen3-8b"}, {"id": "text-embedding-nomic-embed-text-v1.5"}], "object": "list"}"#.utf8))
        #expect(list.map(\.id) == ["google/gemma-3-12b", "qwen/qwen3-8b"])
        #expect(LMStudioProvider.preferred(in: list) == "qwen/qwen3-8b" && LMStudioProvider.preferred(in: []) == nil)

        #expect(throws: AIError.self) { try LMStudioProvider(baseURL: "не адрес").modelsRequest() }
        #expect(throws: AIError.self) { try provider.imageRequest(AIImageRequest(model: "m", prompt: "p", size: "1024x1024")) }
    }

    @Test func errorsSayWhatHappened() async {
        func kind(_ provider: any AIProvider, _ call: (any AIProvider) async throws -> Void) async -> AIError.Kind? {
            do {
                try await call(provider)
                return nil
            } catch let error as AIError {
                #expect(!error.message.isEmpty && !(error.errorDescription ?? "").contains("sk-"))
                return error.kind
            } catch {
                return .other
            }
        }
        func text(_ p: any AIProvider) async throws { _ = try await p.text(AITextRequest(model: "m", messages: [.user("x")])) }

        // no key: nothing is sent
        let untouched = StubTransport([])
        #expect(await kind(OpenAIProvider(apiKey: "", transport: untouched), text) == .noKey)
        #expect(untouched.requests.isEmpty)

        func openAI(_ status: Int, _ body: String) async -> AIError.Kind? {
            await kind(OpenAIProvider(apiKey: "sk-secret", transport: StubTransport([.http(status, body)])), text)
        }
        #expect(await openAI(401, #"{"error": {"message": "Incorrect API key provided", "type": "invalid_request_error", "code": "invalid_api_key"}}"#) == .badKey)
        #expect(await openAI(429, #"{"error": {"message": "You exceeded your current quota", "type": "insufficient_quota", "code": "insufficient_quota"}}"#) == .quota)
        #expect(await openAI(429, #"{"error": {"message": "No credits", "type": "insufficient_quota", "code": "credit_balance_exhausted"}}"#) == .quota)
        #expect(await openAI(429, #"{"error": {"message": "Rate limit reached for requests", "type": "requests", "code": "rate_limit_exceeded"}}"#) == .rateLimit)
        #expect(await openAI(404, #"{"error": {"message": "The model `m` does not exist", "type": "invalid_request_error", "code": "model_not_found"}}"#) == .modelMissing)
        #expect(await openAI(503, #"{"error": {"message": "overloaded", "type": "service_unavailable_error", "code": "server_is_overloaded"}}"#) == .overloaded)
        #expect(await openAI(200, "<html>proxy login</html>") == .badAnswer)
        #expect(await kind(OpenAIProvider(apiKey: "k", transport: StubTransport([.fail(.notConnectedToInternet)])), text) == .offline)

        func claude(_ status: Int, _ body: String) async -> AIError.Kind? {
            await kind(AnthropicProvider(apiKey: "sk-secret", transport: StubTransport([.http(status, body)])), text)
        }
        #expect(await claude(401, #"{"type": "error", "error": {"type": "authentication_error", "message": "invalid x-api-key"}}"#) == .badKey)
        #expect(await claude(402, #"{"type": "error", "error": {"type": "billing_error", "message": "billing"}}"#) == .quota)
        #expect(await claude(429, #"{"type": "error", "error": {"type": "rate_limit_error", "message": "You have reached your API usage limits", "details": {"error_code": "enforced_spend_limit_reached"}}}"#) == .quota)
        #expect(await claude(429, #"{"type": "error", "error": {"type": "rate_limit_error", "message": "Too many requests"}}"#) == .rateLimit)
        #expect(await claude(529, #"{"type": "error", "error": {"type": "overloaded_error", "message": "Overloaded"}}"#) == .overloaded)
        #expect(await claude(200, #"{"content": [], "stop_reason": "max_tokens"}"#) == .badAnswer)

        // LM Studio: the server is off, no model is loaded, the model is unknown
        #expect(await kind(LMStudioProvider(transport: StubTransport([.fail(.cannotConnectToHost)])), text) == .serverDown)
        #expect(await kind(LMStudioProvider(transport: StubTransport([.fail(.timedOut)])), text) == .timeout)
        func local(_ status: Int, _ body: String) async -> AIError.Kind? {
            await kind(LMStudioProvider(transport: StubTransport([.http(status, body)])), text)
        }
        #expect(await local(400, #"{"error": {"message": "No models loaded. Please load a model in the developer page or use the 'lms load' command.", "type": "invalid_request_error"}}"#) == .modelNotLoaded)
        #expect(await local(404, #"{"error": {"message": "Model 'm' not found", "code": "model_not_found"}}"#) == .modelMissing)
        #expect(await local(400, #"{"error": "Failed to load model"}"#) == .modelNotLoaded)

        // cancelling is not an error to show
        let cancelled = Task { try await OpenAIProvider(apiKey: "k", transport: StubTransport([.fail(.cancelled)])).text(AITextRequest(model: "m", messages: [.user("x")])) }
        let outcome = await cancelled.result
        #expect(throws: CancellationError.self) { try outcome.get() }
    }

    @Test func pictureGeneratorRetriesOnce() async throws {
        let good = ##"{"palette": {"r": "#FF3B30", "p": "#FF8A80"}, "rows": [".rr..rr.", "rprrrrrr", "rprrrrrr", "rrrrrrrr", ".rrrrrr.", "..rrrr..", "...rr...", "........"]}"##
        // pixel by pixel through LM Studio: a useless first answer is sent back with what is wrong
        let transport = StubTransport([.http(200, chatAnswer("<think>hm</think>Вот сердце: ♥")), .http(200, chatAnswer(good))])
        let answer = try await PictureGenerator.pixels(prompt: "сердце", target: .icon8, colors: 4, allowText: false,
                                                       provider: LMStudioProvider(transport: transport), model: "qwen")
        #expect(isRed(answer.buffer[1, 0]) && answer.notes.first == "Получилось со второй попытки.")
        try #require(transport.requests.count == 2)
        let messages = try #require(bodyJSON(transport.requests[1])["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"]! } == ["system", "user", "assistant", "user"])
        #expect(messages[3]["content"]?.contains("No picture found") == true && messages[3]["content"]?.contains("exactly 8 rows") == true)
        #expect(messages[1]["content"]?.contains("сердце") == true)

        // twice useless: an error, after exactly two requests
        let twice = StubTransport([.http(200, chatAnswer("нет")), .http(200, chatAnswer("никак"))])
        await #expect(throws: AIError.self) {
            _ = try await PictureGenerator.pixels(prompt: "x", target: .icon8, colors: 4, allowText: false, provider: LMStudioProvider(transport: twice), model: "qwen")
        }
        #expect(twice.requests.count == 2)

        // the image model: a refused wide size is asked again as a standard one
        let png = try #require(PixelBuffer(width: 4, height: 4, fill: .white).pngData())
        let imageAnswer = #"{"data": [{"b64_json": "\#(png.base64EncodedString())"}]}"#
        let sizes = StubTransport([.http(400, #"{"error": {"message": "Invalid value: '1536x512'. Supported sizes are 1024x1024, 1536x1024.", "type": "invalid_request_error", "param": "size"}}"#), .http(200, imageAnswer)])
        let data = try await PictureGenerator.image(prompt: "кот", target: .full, colors: 6, allowText: false,
                                                    provider: OpenAIProvider(apiKey: "k", transport: sizes), model: "gpt-image-2.6-flare")
        try #require(data == png && sizes.requests.count == 2)
        #expect(bodyJSON(sizes.requests[0])["size"] as? String == "1536x512" && bodyJSON(sizes.requests[1])["size"] as? String == "1536x1024")
        #expect((bodyJSON(sizes.requests[0])["prompt"] as? String)?.contains("middle 67%") == true)
        #expect((bodyJSON(sizes.requests[1])["prompt"] as? String)?.contains("middle 33%") == true)

        // another kind of refusal is not retried
        let refused = StubTransport([.http(400, #"{"error": {"message": "Your request was rejected by the safety system.", "code": "moderation_blocked"}}"#)])
        await #expect(throws: AIError.self) {
            _ = try await PictureGenerator.image(prompt: "x", target: .full, colors: 6, allowText: false, provider: OpenAIProvider(apiKey: "k", transport: refused), model: "gpt-image-2.6-flare")
        }
        #expect(refused.requests.count == 1)
    }

    @Test func checkTextIsPlainWords() {
        let models = [AIModelInfo(id: "gpt-6.2-astra", name: "gpt-6.2-astra"), AIModelInfo(id: "gpt-image-2.6-flare", name: "gpt-image-2.6-flare", makesImages: true)]
        let ok = AISettings.checkText(.openai, models: models, textModel: "gpt-6.2-astra", imageModel: "gpt-image-2.6-flare")
        #expect(ok.contains("Ключ работает") && !ok.contains("в списке нет"))
        let stale = AISettings.checkText(.openai, models: models, textModel: "gpt-4", imageModel: "dall-e-3")
        #expect(stale.contains("«gpt-4» в списке нет") && stale.contains("«dall-e-3» в списке нет"))
        #expect(AISettings.checkText(.lmstudio, models: [], textModel: "", imageModel: "").contains("моделей в нём нет"))
        #expect(AISettings.checkText(.lmstudio, models: [AIModelInfo(id: "qwen/qwen3", name: "qwen/qwen3")], textModel: "", imageModel: "").contains("«qwen/qwen3»"))
    }

    // MARK: Studio

    @Test func pictureDraftConvertsEditsAndUndoes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("busypeasy-ai-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AIHistoryStore(folder: folder)
        let source = try #require(SourceBitmap(cgImage: Self.scene(1536, 512)))
        let draft = PictureDraft()
        draft.show(source: source, target: .full, prompt: "круг и квадрат", name: "scene")
        let first = try #require(draft.buffer)
        #expect(first.width == 72 && first.height == 16 && !first.isBlank && !draft.edited && !draft.canUndo)
        draft.remember(in: store, origin: "openai", model: "m", method: .imageModel)
        let id = try #require(draft.historyID)

        // another size converts the same big picture again
        draft.target = .half
        #expect(draft.buffer?.width == 36)
        draft.target = .full
        #expect(draft.buffer == first)

        // one stroke is one undo step; points outside the picture are ignored
        let blue = RGBA(1, 2, 250)
        draft.beginStroke()
        draft.paint(x: 0, y: 0, blue)
        draft.paint(x: 1, y: 0, blue)
        draft.paint(x: 99, y: 0, blue)
        #expect(draft.edited && draft.canUndo && draft.buffer?[1, 0] == blue)
        draft.flush(to: store)
        #expect(AIHistoryStore(folder: folder).buffer(id)?[0, 0] == blue)
        draft.undo()
        #expect(draft.buffer == first && !draft.canUndo)

        // changing a setting converts again, and undo brings the hand edits back
        draft.beginStroke()
        draft.paint(x: 5, y: 5, blue)
        let edited = draft.buffer
        draft.options.fit = .fit
        #expect(!draft.edited && draft.buffer != edited)
        draft.undo()
        #expect(draft.buffer == edited)

        // a picture comes back from the history as it was left
        draft.flush(to: store)
        let reopened = AIHistoryStore(folder: folder)
        let item = try #require(reopened.items.first)
        let again = PictureDraft()
        again.show(item: item, store: reopened)
        #expect(again.buffer == edited && again.source != nil && again.target == .full && again.options.fit == .fit && again.historyID == id)
        #expect(again.prompt == "круг и квадрат")

        #expect(PictureDraft.suggestedName("Рыжий кот спит на окне") == "рыжий-кот-спит")
        #expect(PictureDraft.suggestedName("!!!") == "picture")
    }

    @Test func pictureBecomesAWidgetAtThreeSizes() throws {
        let source = try #require(SourceBitmap(cgImage: Self.scene(1536, 512)))
        let options = ConversionOptions()
        let full = ImageConversion.convert(source, to: .full, options: options)

        // a screen-shaped picture with its big source: every size is converted from the source
        let fromSource = PictureWidgetBuilder.pieces(buffer: full, source: source, options: options)
        #expect(Set(fromSource.map(\.size)) == Set(WidgetSize.allCases) && fromSource.count == 3)
        for piece in fromSource {
            #expect(piece.buffer.width == piece.size.width && piece.buffer.height == WidgetSize.height && piece.x == 0 && piece.y == 0, "\(piece.size.rawValue)")
            #expect(!piece.buffer.isBlank, "\(piece.size.rawValue) is blank")
        }
        #expect(fromSource.first { $0.size == .full }?.buffer == full)

        // an icon is put in the middle of every size, pixel for pixel
        var icon = PixelBuffer(width: 8, height: 8)
        icon.fillRect(x: 1, y: 1, w: 6, h: 6, RGBA(255, 0, 0))
        for piece in PictureWidgetBuilder.pieces(buffer: icon, source: nil, options: options) {
            #expect(piece.buffer == icon && piece.x == (piece.size.width - 8) / 2 && piece.y == 4, "\(piece.size.rawValue)")
        }

        // pixels with no big source (drawn by a text model): the smaller sizes get a shrunk copy that still shows both shapes
        for piece in PictureWidgetBuilder.pieces(buffer: full, source: nil, options: options) {
            #expect(piece.buffer.width <= piece.size.width && piece.buffer.height <= WidgetSize.height && !piece.buffer.isBlank, "\(piece.size.rawValue)")
            #expect(piece.x + piece.buffer.width <= piece.size.width && piece.x >= 0 && piece.y >= 0, "\(piece.size.rawValue)")
            #expect(piece.buffer.pixels.contains(where: isRed) && piece.buffer.pixels.contains(where: isGreen), "\(piece.size.rawValue) lost a shape")
        }
    }

    // MARK: History

    @Test func historyKeepsResultsOnDisk() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("busypeasy-ai-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AIHistoryStore(folder: folder)
        #expect(store.items.isEmpty)
        var picture = PixelBuffer(width: 8, height: 8, fill: .black)
        picture[3, 4] = RGBA(255, 0, 0)
        let source = SourceBitmap(buffer: PixelBuffer(width: 32, height: 32, fill: RGBA(0, 255, 0)))
        let item = store.add(picture, source: source, prompt: "точка", target: .icon8, origin: "openai", model: "gpt-image", method: .imageModel, options: ConversionOptions())
        store.add(picture, source: nil, prompt: "вторая", target: .icon8, origin: "import")

        // a new store reads the same things back from disk
        let again = AIHistoryStore(folder: folder)
        #expect(again.items.map(\.prompt) == ["вторая", "точка"])
        #expect(again.buffer(item.id) == picture)
        #expect(again.items[1].hasSource && again.source(item.id)?.width == 32 && !again.items[0].hasSource)
        #expect(again.items[1].options == ConversionOptions() && again.items[1].method == .imageModel)

        var edited = picture
        edited[0, 0] = .white
        again.update(item.id, buffer: edited)
        #expect(AIHistoryStore(folder: folder).buffer(item.id) == edited)

        // old entries and their files go away over the limit
        for n in 0..<AIHistoryStore.limit { again.add(picture, source: nil, prompt: "n\(n)", target: .icon8, origin: "import") }
        #expect(again.items.count == AIHistoryStore.limit && !again.items.contains { $0.id == item.id })
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(item.id + ".png").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(item.id + "-src.png").path))
        again.clear()
        #expect(AIHistoryStore(folder: folder).items.isEmpty)
    }

    // MARK: Animation

    static let twoFrames = ##"{"palette": {"r": "#FF3B30", "y": "#FFD60A"}, "frames": [["rr......", "rr......", "........", "........", "........", "........", "........", "yyyyyyyy"], ["......rr", "......rr", "........", "........", "........", "........", "........", "yyyyyyyy"]]}"##

    @Test func framesAnswerCleanAndMessy() throws {
        let clean = try PixelAnswerParser.parseFrames(Self.twoFrames, width: 8, height: 8, count: 2)
        #expect(clean.frames.count == 2 && clean.notes.isEmpty)
        #expect(clean.frames[0][0, 0] == RGBA(hex: "#FF3B30") && clean.frames[0][7, 0].a == 0)
        #expect(clean.frames[1][7, 0] == RGBA(hex: "#FF3B30") && clean.frames[1][0, 0].a == 0)
        // what does not move is identical in both frames
        #expect(clean.frames[0][3, 7] == clean.frames[1][3, 7])

        // prose, a code fence and frames written as objects with "rows"
        let fenced = "Вот анимация:\n```json\n{\"palette\": {\"g\": \"#00FF00\"}, \"frames\": [{\"rows\": [\"g...\", \"....\", \"....\", \"....\"]}, {\"rows\": [\".g..\", \"....\", \"....\", \"....\"]}, {\"rows\": [\"..g.\", \"....\", \"....\", \"....\"]}]}\n```\nГотово!"
        let three = try PixelAnswerParser.parseFrames(fenced, width: 4, height: 4, count: 3)
        #expect(three.frames.count == 3 && three.frames[2][2, 0].g == 255)

        // one JSON object per frame
        let separate = "{\"palette\": {\"b\": \"#0000FF\"}, \"rows\": [\"b.\", \"..\"]}\n{\"rows\": [\".b\", \"..\"]}"
        #expect(try PixelAnswerParser.parseFrames(separate, width: 2, height: 2, count: 2).frames.count == 2)

        // a different number of frames than asked is accepted and noted
        let fewer = try PixelAnswerParser.parseFrames(Self.twoFrames, width: 8, height: 8, count: 4)
        #expect(fewer.frames.count == 2 && fewer.notes.count == 1)

        // a blank frame is fine in an animation (something blinks)
        let blink = "{\"palette\": {\"w\": \"#FFFFFF\"}, \"frames\": [[\"ww\", \"ww\"], [\"..\", \"..\"]]}"
        let blinking = try PixelAnswerParser.parseFrames(blink, width: 2, height: 2, count: 2)
        #expect(blinking.frames[1].isBlank && !blinking.frames[0].isBlank)
    }

    @Test func framesAnswerProblemsAreReported() {
        func problems(_ text: String, _ w: Int = 8, _ h: Int = 8, _ n: Int = 2) -> [String] {
            do { _ = try PixelAnswerParser.parseFrames(text, width: w, height: h, count: n); return [] } catch let e as PixelParseError { return e.problems } catch { return ["?"] }
        }
        #expect(problems("no picture here").first?.contains("No frames") == true)
        #expect(problems("{\"palette\": {\"r\": \"#FF0000\"}, \"frames\": [[\"rr\", \"rr\"]]}", 2, 2).first?.contains("Only one frame") == true)
        // identical frames: nothing moves
        let same = "{\"palette\": {\"r\": \"#FF0000\"}, \"frames\": [[\"r.\", \"..\"], [\"r.\", \"..\"]]}"
        #expect(problems(same, 2, 2).first?.contains("identical") == true)
        // a character that is not in the palette is named with its frame
        let unknown = "{\"palette\": {\"r\": \"#FF0000\"}, \"frames\": [[\"r.\", \"..\"], [\"q.\", \"..\"]]}"
        #expect(problems(unknown, 2, 2).contains { $0.hasPrefix("Frame 2:") })
        #expect(problems("{\"palette\": {}, \"frames\": [[\"..\", \"..\"], [\"..\", \"..\"]]}", 2, 2).first?.contains("empty") == true)
    }

    @Test func framePromptAndRetryNameTheNumbers() {
        let prompt = PixelPrompt.frames("кот машет хвостом", target: .third, frames: 5, colors: 4, allowText: false)
        #expect(prompt.contains("кот машет хвостом") && prompt.contains("exactly 5 frames") && prompt.contains("24 columns") && prompt.contains("16 rows"))
        #expect(prompt.contains("loop") && prompt.contains("identical") && prompt.contains("at most 4 colors"))
        let retry = PixelPrompt.retryFrames(problems: ["Frame 2: row 3 is too short"], target: .third, frames: 5)
        #expect(retry.contains("Frame 2") && retry.contains("exactly 5 frames") && retry.contains("16 rows") && retry.contains("24 characters"))
    }

    @Test func spriteSheetPlanAndCutting() throws {
        for target in PixelTarget.allCases {
            for frames in [2, 4, 6, 9, 12] {
                for model in ["gpt-image-1", "gpt-image-2"] {
                    let sheet = SpriteSheet.plan(for: target, frames: frames, model: model)
                    #expect(sheet.cells >= frames && sheet.cells - frames < max(sheet.columns, sheet.rows), "\(target) \(frames): \(sheet)")
                    let size = sheet.pixelSize
                    #expect(size.width / Double(sheet.columns) >= 120 && size.height / Double(sheet.rows) >= 120, "cells too small: \(sheet)")
                    if model == "gpt-image-1" { #expect(["1024x1024", "1536x1024", "1024x1536"].contains(sheet.size)) }
                    let prompt = PixelPrompt.spriteSheet("кот", target: target, sheet: sheet, frames: frames, colors: 5, allowText: false)
                    #expect(prompt.contains("\(sheet.columns) column") && prompt.contains("\(sheet.rows) row") && prompt.contains("exactly \(frames) frames"))
                }
            }
        }
        // the wide strip stacks its frames: one column, cells much wider than high
        let strip = SpriteSheet.plan(for: .full, frames: 6, model: "gpt-image-1")
        #expect(strip.columns == 1 && strip.rows == 6 && strip.cellAspect > 3)
        // icons use near-square cells
        let icons = SpriteSheet.plan(for: .icon16, frames: 4, model: "gpt-image-1")
        #expect(icons.cellAspect > 0.6 && icons.cellAspect < 1.6)

        // cutting: a 3×2 sheet where every cell is one flat color
        let sheet = SpriteSheet(size: "300x200", columns: 3, rows: 2, cellNote: "")
        let colors: [RGBA] = [RGBA(255, 0, 0), RGBA(0, 255, 0), RGBA(0, 0, 255), RGBA(255, 255, 0), RGBA(0, 255, 255), RGBA(255, 0, 255)]
        var big = PixelBuffer(width: 300, height: 200, fill: .black)
        for i in 0..<6 { big.fillRect(x: (i % 3) * 100, y: (i / 3) * 100, w: 100, h: 100, colors[i]) }
        let cells = sheet.cut(try #require(big.cgImage()), frames: 5)
        #expect(cells.count == 5)
        for (i, cell) in cells.enumerated() {
            let frame = ImageConversion.convert(cell, width: 4, height: 4, options: { var o = ConversionOptions(); o.background = .keep; o.colors = 0; o.contrast = 0; o.saturation = 0; o.sharpen = 0; return o }())
            let p = frame[2, 2]
            #expect(abs(Int(p.r) - Int(colors[i].r)) < 40 && abs(Int(p.g) - Int(colors[i].g)) < 40 && abs(Int(p.b) - Int(colors[i].b)) < 40, "cell \(i) has the wrong color: \(p)")
        }
    }

    @Test func gifImportKeepsTimeAndThinsFrames() throws {
        var frames: [PixelBuffer] = []
        for i in 0..<10 {
            var f = PixelBuffer(width: 40, height: 20, fill: .black)
            f.fillRect(x: i * 3, y: 4, w: 8, h: 8, RGBA(255, 200, 0))
            frames.append(f)
        }
        let gif = try #require(PixelAnimation(frames: frames, delays: Array(repeating: 0.1, count: 10)).gifData())
        #expect(AnimatedImport.frameCount(gif) == 10)
        let all = try #require(AnimatedImport.read(gif, maxFrames: 24))
        #expect(all.sources.count == 10 && abs(all.seconds - 0.1) < 0.02)
        let thinned = try #require(AnimatedImport.read(gif, maxFrames: 5))
        #expect(thinned.sources.count == 5 && abs(thinned.seconds - 0.2) < 0.03, "half the frames, each for twice as long")
        // a still picture is not an animation
        #expect(AnimatedImport.frameCount(try #require(frames[0].pngData())) == 1)

        let draft = PictureDraft()
        draft.show(sources: thinned.sources, seconds: thinned.seconds, target: .half, prompt: "gif", name: "gif")
        #expect(draft.isAnimated && draft.frames.count == 5 && draft.frames.allSatisfy { $0.width == 36 && $0.height == 16 })
        #expect(Set(draft.frames).count > 1, "the square moves from frame to frame")
        // one palette for all frames: the square has the same color everywhere
        let lit = Set(draft.frames.flatMap { $0.pixels.filter { $0.a > 0 && $0.r > 60 } }.map(\.hex))
        #expect(lit.count <= draft.options.colors || draft.options.colors == 0)
    }

    @Test func draftFrameOperationsAndHistoryRoundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("busypeasy-ai-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AIHistoryStore(folder: folder)
        let parsed = try PixelAnswerParser.parseFrames(Self.twoFrames, width: 8, height: 8, count: 2)
        let draft = PictureDraft()
        draft.show(frames: parsed.frames, seconds: 0.2, prompt: "мигалка", name: "blinker")
        #expect(draft.isAnimated && draft.target == .icon8 && draft.animation?.duration == 0.4)
        draft.remember(in: store, origin: "anthropic", model: "m", method: .pixels)
        let a = draft.frames[0], b = draft.frames[1]

        // editing one frame leaves the other untouched
        draft.frameIndex = 1
        draft.beginStroke()
        draft.paint(x: 0, y: 3, RGBA(0, 0, 255))
        #expect(draft.frames[0] == a && draft.frames[1] != b && draft.frames[1][0, 3] == RGBA(0, 0, 255))
        let edited = draft.frames[1]

        // duplicate, move, delete — and undo of each
        draft.duplicateFrame()
        #expect(draft.frames.count == 3 && draft.frameIndex == 2 && draft.frames[2] == edited)
        draft.moveFrame(by: 1)
        #expect(draft.frameIndex == 2, "the last frame cannot move later")
        draft.moveFrame(by: -1)
        draft.moveFrame(by: -1)
        #expect(draft.frameIndex == 0 && draft.frames[0] == edited && draft.frames[1] == a)
        draft.deleteFrame()
        #expect(draft.frames.count == 2 && draft.frames[0] == a && draft.frames[1] == edited)
        draft.undo()
        #expect(draft.frames.count == 3 && draft.frames[0] == edited)
        draft.deleteFrame(); draft.deleteFrame()
        #expect(draft.frames.count == 1 && !draft.isAnimated)
        draft.deleteFrame()
        #expect(draft.frames.count == 1, "the last frame stays")
        draft.undo(); draft.undo()
        #expect(draft.frames.count == 3)

        // history keeps every frame, the speed and transparency
        draft.frameSeconds = 0.5
        draft.flush(to: store)
        let reopened = AIHistoryStore(folder: folder)
        let item = try #require(reopened.items.first)
        #expect(item.isAnimated && item.frameCount == 3 && item.frameSeconds == 0.5)
        let again = PictureDraft()
        again.show(item: item, store: reopened)
        #expect(again.frames == draft.frames && again.frameSeconds == 0.5 && again.frames[1][7, 0].a == 0)

        // the widget made from it has an animated picture at every size
        let small = PictureWidgetBuilder.animatedPieces(frames: draft.frames, sources: [], options: draft.options, size: .third)
        #expect(small.frames.count == 3 && small.x == 8 && small.y == 4, "an 8×8 loop sits in the middle of 24×16")
        // GIF export is enlarged
        let gif = try #require(draft.animation?.gifData(scale: 8))
        #expect(PixelAnimation.from(imageData: gif)?.width == 64)
    }
}
