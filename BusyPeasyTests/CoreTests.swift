import Foundation
import Testing
@testable import BusyPeasy

@MainActor
struct CoreTests {
    @Test func templateFiltersAndConditions() {
        var ctx = DataContext()
        ctx.set("a.n", 7)
        ctx.set("a.s", "привет")
        ctx.set("a.f", 3.14159, digits: 2)
        #expect(Template.render("{{a.n|pad:3}}-{{a.s|upper}}-{{a.f|fixed:1}}", ctx) == "007-ПРИВЕТ-3.1")
        #expect(Template.render("{{missing|default:--}}", ctx) == "--")
        #expect(Template.render("{{param.x}}!", ctx, params: ["x": "ok"]) == "ok!")
        #expect(Template.condition("{{a.n}} > 5", ctx))
        #expect(!Template.condition("{{a.n}} <= 5", ctx))
        #expect(Template.condition("{{a.n}} >= 7 && {{a.s}} == привет", ctx))
        #expect(!Template.condition("{{missing}}", ctx))
        #expect(Template.number("{{a.n}}", ctx) == 7)
        #expect(Template.keys(in: "{{a.n|pad:2}} {{param.x}} {{b.c}}") == ["a.n", "b.c"])
    }

    @Test func fontsLoadAndDrawCyrillic() {
        for id in FontID.allCases {
            let font = Fonts.font(id)
            #expect(font.width(of: "Ж") > 0)
            var buffer = PixelBuffer(width: 40, height: 16)
            font.draw("Жук 42", into: &buffer, x: 0, y: 1, color: .white)
            #expect(!buffer.isBlank, "font \(id.rawValue) draws nothing")
        }
        // Latin and Cyrillic must not fall back to the same "?" glyph
        var a = PixelBuffer(width: 10, height: 16), b = PixelBuffer(width: 10, height: 16)
        Fonts.font(.small).draw("Ж", into: &a, x: 0, y: 1, color: .white)
        Fonts.font(.small).draw("?", into: &b, x: 0, y: 1, color: .white)
        #expect(a != b)
    }

    @Test func xpmHasAtMost32Colors() {
        var buffer = PixelBuffer(width: 72, height: 16)
        for y in 0..<16 { for x in 0..<72 { buffer[x, y] = RGBA.hsv(Double(x) / 72, 1, Double(y + 1) / 16) } }
        let lines = buffer.xpm2().split(separator: "\n")
        #expect(lines[0] == "! XPM2")
        let header = lines[1].split(separator: " ").compactMap { Int($0) }
        #expect(header[0] == 72 && header[1] == 16 && header[2] <= 32 && header[3] == 1)
        #expect(lines.count == 2 + header[2] + 16)
        #expect(lines.suffix(16).allSatisfy { $0.count == 72 })
    }

    @Test func everyBuiltinWidgetDrawsAtEverySize() {
        AppBootstrap.registerSources()
        let ctx = DataHub.shared.sampleOnlyContext
        let widgets = WidgetLibrary.shared.widgets.filter(\.builtin)
        #expect(widgets.count >= 5)
        for widget in widgets {
            for prefix in widget.sources {
                #expect(DataHub.shared.source(prefix) != nil, "\(widget.id) reads unknown source \(prefix)")
            }
            for size in WidgetSize.allCases {
                let drawn = WidgetRenderer.render(widget, size: size, ctx: ctx, time: 0.2)
                #expect(!drawn.isBlank, "\(widget.id) is blank at \(size.rawValue)")
            }
        }
    }

    @Test func animationLoopsAndSurvivesGIF() throws {
        var a = PixelBuffer(width: 24, height: 16, fill: .black), b = PixelBuffer(width: 24, height: 16, fill: .black)
        a.fillRect(x: 2, y: 2, w: 6, h: 6, RGBA(255, 0, 0))
        b.fillRect(x: 12, y: 8, w: 6, h: 6, RGBA(0, 255, 0))
        let animation = PixelAnimation(frames: [a, b], delays: [0.2, 0.3])
        #expect(animation.duration == 0.5 && animation.isAnimated)
        #expect(animation.frame(at: 0.1) == a && animation.frame(at: 0.25) == b && animation.frame(at: 0.55) == a)
        #expect(animation.index(at: 0.49) == 1 && animation.index(at: 1.05) == 0)
        let data = try #require(animation.gifData())
        let back = try #require(PixelAnimation.from(imageData: data))
        #expect(back.frames.count == 2 && back.width == 24 && back.height == 16)
        #expect(back.frames[0][3, 3].r > 200 && back.frames[0][3, 3].g < 60)
        #expect(back.frames[1][13, 9].g > 200 && back.frames[1][3, 3].r < 60)
        #expect(abs(back.delays[0] - 0.2) < 0.02 && abs(back.delays[1] - 0.3) < 0.02)
        // scaled on reading, and thinned to a frame limit with the time kept
        let small = try #require(PixelAnimation.from(imageData: data, width: 12, height: 8, maxFrames: 1))
        #expect(small.frames.count == 1 && small.width == 12 && abs(small.duration - 0.5) < 0.03)
    }

    @Test func musicSharesTheScreenWithPages() {
        let engine = ScreenEngine.shared
        let savedTakeover = engine.takeover, savedMode = engine.guestMode, savedRotate = engine.rotate, savedIndex = engine.currentIndex
        defer {
            engine.takeover = savedTakeover; engine.guestMode = savedMode; engine.rotate = savedRotate; engine.currentIndex = savedIndex
            engine.allowGuest(); engine.tick()
        }
        let music = PixelBuffer(width: 72, height: 16, fill: RGBA(255, 0, 0))
        var playing = true
        engine.takeover = { _ in playing ? music : nil }
        engine.rotate = false

        // covers the pages while it plays
        engine.guestMode = .instead
        engine.allowGuest()
        engine.tick()
        #expect(engine.owner == .guest && engine.frame == music && engine.showingName == engine.guestName)
        // a message is more important than music
        engine.notify("привет", seconds: 30)
        engine.tick()
        #expect(engine.owner == .message && engine.frame != music)
        engine.dismissOverlay()
        engine.tick()
        #expect(engine.owner == .guest)
        // the user sends it away: pages are back and stay back while the same music goes on
        engine.dismissGuest()
        engine.tick()
        #expect(engine.owner == .pages && engine.frame != music)
        engine.tick()
        #expect(engine.owner == .pages)
        // flipping pages by hand while music covers them also sends the music away
        engine.allowGuest()
        engine.tick()
        #expect(engine.owner == .guest)
        engine.next()
        engine.tick()
        #expect(engine.owner == .pages)
        // the music stops and starts again: it may come back
        playing = false
        engine.tick()
        #expect(engine.owner == .pages && !engine.guestAvailable)
        playing = true
        engine.tick()
        #expect(engine.owner == .guest)

        // as a page: one more stop after the last page, in both directions
        engine.guestMode = .page
        engine.tick()
        #expect(engine.owner == .pages, "in page mode music waits for its turn")
        let stops = engine.pages.filter(\.enabled).count
        var sawGuest = 0
        for _ in 0..<(stops + 1) * 2 {
            engine.next()
            engine.tick()
            if engine.owner == .guest { sawGuest += 1 }
        }
        #expect(sawGuest == 2, "two full circles pass the music page twice")
        // while the music page is on screen and the music stops, the pages take over at once
        while engine.owner != .guest { engine.next(); engine.tick() }
        playing = false
        engine.tick()
        #expect(engine.owner == .pages && !engine.onGuestPage)
    }

    @Test func melodyMakesSamples() {
        let data = SoundLibrary.synthesize("C5:100 -:50 E5:100")
        #expect(data.count == Int(44100 * 0.25) * 2)
        #expect(SoundLibrary.frequency("A4") == 440)
        #expect(SoundLibrary.frequency("-") == nil)
    }

    @Test func busyStateFromSnapshot() {
        let off = BusyState(snapshot: ["snapshot": ["type": "NOT_STARTED", "busy_bar_settings": ["theme": "busy"]]])
        #expect(!off.isRunning && off.phase == "свободен")
        let rest = BusyState(snapshot: ["snapshot": ["type": "INTERVAL", "is_paused": false, "current_interval": 1,
                                                     "current_interval_time_left_ms": 5000, "current_interval_time_total_ms": 60000]])
        #expect(rest.isRunning && rest.isRest && !rest.isBusy && rest.leftMs == 5000)
    }
}
