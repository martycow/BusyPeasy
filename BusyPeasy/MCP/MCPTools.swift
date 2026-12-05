import Foundation

// The actions BusyPeasy offers over MCP. Texts here are read by a language model (the Telegram bot Dictator or
// another agent), not shown in the app, so they are in English and are not translated.
// l10n:off

enum MCPTools {
    static var all: [MCPTool] {
        [
            getStatus, getScreen, showMessage, blinkLED,
            listPages, showPage, setScreen,
            listLights, setLights, applyScene, restoreLights,
            listSounds, playSound, stopSound,
            startBusy, stopBusy, setBar, setMusicSync,
            listRules, runRule,
        ]
    }

    // MARK: Status and screen

    static let getStatus = MCPTool(
        name: "get_status", title: "Status",
        description: "What BusyPeasy and the BUSY Bar are doing now: bar connection, focus timer, widgets and current page, lamps, music sync.",
        readOnly: true
    ) { _ in
        let device = DeviceModel.shared, screen = ScreenEngine.shared, lights = LightsModel.shared
        let busy = device.busy
        return .data([
            "bar": [
                "name": .string(device.name),
                "address": .string(device.host),
                "reachable": JSONValue(device.reachable),
                "error": JSONValue(device.lastError),
            ],
            "busy_timer": [
                "state": .string(busyPhase(busy)),
                "seconds_left": JSONValue(device.busyLeftMs.map { $0 / 1000 }),
            ],
            "screen": [
                "widgets_on": .bool(screen.enabled),
                "rotate_pages": .bool(screen.rotate),
                "current_page": JSONValue(screen.currentPage?.name),
                "showing": .string(screen.showingName),
            ],
            "lights": [
                "known": .int(lights.activeLights.count),
                "online": .int(lights.online.count),
                "on": .int(lights.onCount),
            ],
            "music_sync": .bool(MusicEngine.shared.isOn),
        ])
    }

    static let getScreen = MCPTool(
        name: "get_screen", title: "Screen picture",
        description: "A PNG picture of what BusyPeasy draws on the bar's 72×16 screen right now, scaled up.",
        input: schema(["scale": int("How many image pixels per LED, 1…16. Default 8.")]),
        readOnly: true
    ) { args in
        let scale = max(1, min(16, args["scale"]?.intValue ?? 8))
        let screen = ScreenEngine.shared
        guard let png = screen.frame.pngData(scale: scale) else { throw MCPToolError("Could not make the picture.") }
        let note = screen.enabled ? "The bar shows: \(screen.showingName)." : "Widgets are off, so the bar shows its own screen, not this picture."
        return .image(png: png, note: note)
    }

    static let showMessage = MCPTool(
        name: "show_message", title: "Message on the bar",
        description: "Shows a text on the bar's screen over everything for a few seconds. Long texts scroll. Can also play a sound and blink the LED.",
        input: schema([
            "text": str("The text. Latin, Cyrillic, digits and common signs."),
            "seconds": num("How long to show it, 2…120. Default: long enough to read."),
            "color": str("Text color, #RRGGBB or a name. Default white."),
            "background": str("Background color. Default black."),
            "sound": str("A sound to play with it (name or id from list_sounds)."),
            "led": str("Blink the status LED in this color."),
        ], required: ["text"])
    ) { args in
        let text = try required(args, "text")
        let screen = ScreenEngine.shared
        let seconds = max(2, min(120, args["seconds"]?.doubleValue ?? max(5, Double(text.count) * 0.45)))
        let soundName = args["sound"]?.stringValue
        let sound = try soundName.map { try resolveSound($0).id }
        let fg = try color(args["color"]) ?? .white
        let bg = try color(args["background"]) ?? .black
        let led = try color(args["led"])
        screen.notify(text, color: fg, background: bg, seconds: seconds, sound: sound, led: led)
        var note = "Shown for \(Int(seconds)) s."
        if !screen.enabled { note += " Widgets are off, so the bar does not show it: call set_screen with widgets_on=true first." }
        return .text(note)
    }

    static let blinkLED = MCPTool(
        name: "blink_led", title: "Blink the LED",
        description: "Blinks the bar's status LED once in a color.",
        input: schema(["color": str("#RRGGBB or a name.")], required: ["color"])
    ) { args in
        guard let c = try color(args["color"]) else { throw MCPToolError("color is required.") }
        ScreenEngine.shared.blinkLED(c)
        return .text(ScreenEngine.shared.enabled ? "Blinked \(c.hex)." : "Widgets are off; the LED blinks only while BusyPeasy draws on the bar.")
    }

    static let listPages = MCPTool(
        name: "list_pages", title: "Pages",
        description: "The pages of widgets the bar shows in turn, and which one is on screen.",
        readOnly: true
    ) { _ in
        let screen = ScreenEngine.shared
        let current = screen.currentPage?.id
        return .data(["pages": .array(screen.pages.map { page in
            [
                "id": .string(page.id), "name": .string(page.name), "enabled": .bool(page.enabled),
                "current": .bool(page.id == current), "layout": .string(page.layout.rawValue),
                "seconds": .number(page.duration),
                "widgets": .array(page.slots.map { slot in JSONValue(slot.flatMap { WidgetLibrary.shared.widget($0.widgetID)?.name }) }),
            ]
        })])
    }

    static let showPage = MCPTool(
        name: "show_page", title: "Open a page",
        description: "Switches the bar to a page: its name or id, or \"next\" / \"previous\".",
        input: schema(["page": str("Page name or id, or next / previous.")], required: ["page"])
    ) { args in
        let wanted = try required(args, "page")
        let screen = ScreenEngine.shared
        switch wanted.lowercased() {
        case "next": screen.next()
        case "previous", "prev", "back": screen.previous()
        default:
            guard let page = match(wanted, in: screen.pages, id: \.id, name: \.name) else {
                throw MCPToolError("No page called \(wanted). Pages: \(screen.pages.map(\.name).joined(separator: ", ")).")
            }
            screen.show(pageID: page.id)
        }
        return .text("Now on page: \(screen.currentPage?.name ?? "?").")
    }

    static let setScreen = MCPTool(
        name: "set_screen", title: "Screen settings",
        description: "Turns BusyPeasy's widgets on the bar on or off, and automatic page rotation. Leave out what should stay as it is.",
        input: schema([
            "widgets_on": bool("Show BusyPeasy's widgets on the bar (off = the bar shows its own clock)."),
            "rotate_pages": bool("Flip pages automatically."),
            "yield_to_busy": bool("Give the screen to the BUSY timer while a session runs."),
        ])
    ) { args in
        let screen = ScreenEngine.shared
        if let v = args["widgets_on"]?.boolValue { screen.enabled = v }
        if let v = args["rotate_pages"]?.boolValue { screen.rotate = v }
        if let v = args["yield_to_busy"]?.boolValue { screen.yieldToBusy = v }
        return .data(["widgets_on": .bool(screen.enabled), "rotate_pages": .bool(screen.rotate), "yield_to_busy": .bool(screen.yieldToBusy)])
    }

    // MARK: Lights

    static let listLights = MCPTool(
        name: "list_lights", title: "Lamps",
        description: "Lamps with their rooms and current state, lamp groups and saved light scenes.",
        readOnly: true
    ) { _ in
        let lights = LightsModel.shared
        if lights.lights.isEmpty { await lights.scan() }
        return .data([
            "lamps": .array(lights.activeLights.map { light in
                let s = lights.states[light.id]
                return [
                    "id": .string(light.id), "name": .string(light.name), "room": .string(light.room),
                    "online": .bool(lights.online.contains(light.id)), "on": JSONValue(s?.on),
                    "brightness": JSONValue(s?.brightness), "color": JSONValue(s.flatMap { $0.kelvin > 0 ? nil : $0.color.hex }),
                    "kelvin": JSONValue(s.flatMap { $0.kelvin > 0 ? $0.kelvin : nil }),
                ]
            }),
            "groups": .array(lights.groups.map { g in
                ["id": .string(g.id), "name": .string(g.name), "lamps": .array(lights.lights(in: g).map { .string($0.name) })]
            }),
            "scenes": .array(lights.scenes.map { ["id": .string($0.id), "name": .string($0.name)] }),
            "error": JSONValue(lights.lastError),
        ])
    }

    static let setLights = MCPTool(
        name: "set_lights", title: "Set lamps",
        description: "Turns lamps on or off and sets brightness, color or white temperature. Target: \"all\" (default), a lamp, a group or a room. Setting brightness, color or kelvin turns the lamps on.",
        input: schema([
            "target": str("all, or a lamp, group or room name or id from list_lights."),
            "on": bool("On or off."),
            "brightness": int("1…100."),
            "color": str("#RRGGBB or a color name."),
            "kelvin": int("White temperature 2000…9000 (warm…cold). Use instead of color."),
        ])
    ) { args in
        let lights = LightsModel.shared
        if lights.lights.isEmpty { await lights.scan() }
        let (label, ids) = try resolveLights(args["target"]?.stringValue)
        let on = args["on"]?.boolValue
        let brightness = args["brightness"]?.intValue
        let rgb = try color(args["color"])
        let kelvin = args["kelvin"]?.intValue
        guard on != nil || brightness != nil || rgb != nil || kelvin != nil else {
            throw MCPToolError("Nothing to change: give on, brightness, color or kelvin.")
        }
        for id in ids {
            var state = lights.states[id] ?? LightState()
            if let brightness { state.brightness = max(1, min(100, brightness)); state.on = true }
            if let rgb { state.color = rgb; state.kelvin = 0; state.on = true }
            if let kelvin { state.kelvin = max(2000, min(9000, kelvin)); state.on = true }
            if let on { state.on = on }
            await lights.apply(state, to: id)
        }
        if let error = lights.lastError { return .error("Sent to \(label), but a lamp answered with an error: \(error)") }
        return .text("Done: \(label) (\(ids.count) lamp\(ids.count == 1 ? "" : "s")).")
    }

    static let applyScene = MCPTool(
        name: "apply_scene", title: "Light scene",
        description: "Turns on a saved light scene.",
        input: schema(["scene": str("Scene name or id from list_lights.")], required: ["scene"])
    ) { args in
        let wanted = try required(args, "scene")
        let lights = LightsModel.shared
        guard let scene = match(wanted, in: lights.scenes, id: \.id, name: \.name) else {
            throw MCPToolError("No scene called \(wanted). Scenes: \(lights.scenes.map(\.name).joined(separator: ", ")).")
        }
        if !lights.hasRemembered { lights.remember() }
        lights.apply(scene: scene.id)
        return .text("Scene \(scene.name) is on. restore_lights brings the previous look back.")
    }

    static let restoreLights = MCPTool(
        name: "restore_lights", title: "Restore lamps",
        description: "Brings back how the lamps looked before the last scene or automation rule changed them.",
        input: schema([:])
    ) { _ in
        let lights = LightsModel.shared
        guard lights.hasRemembered else { return .text("Nothing to restore.") }
        lights.restore()
        return .text("Restored.")
    }

    // MARK: Sound

    static let listSounds = MCPTool(
        name: "list_sounds", title: "Sounds",
        description: "Sounds the bar can play: built-in ones, melodies and files the user added.",
        readOnly: true
    ) { _ in
        .data(["sounds": .array(SoundLibrary.shared.sounds.map { ["id": .string($0.id), "name": .string($0.name), "kind": .string($0.kind.rawValue)] })])
    }

    static let playSound = MCPTool(
        name: "play_sound", title: "Play a sound",
        description: "Plays a sound on the bar's speaker.",
        input: schema(["sound": str("Sound name or id from list_sounds.")], required: ["sound"])
    ) { args in
        let sound = try resolveSound(try required(args, "sound"))
        if DeviceModel.shared.host.isEmpty { await DeviceModel.shared.discover() }
        guard !DeviceModel.shared.host.isEmpty else { throw MCPToolError("The BUSY Bar is not found in the network.") }
        SoundLibrary.shared.play(sound.id)
        return .text("Playing \(sound.name).")
    }

    static let stopSound = MCPTool(name: "stop_sound", title: "Stop the sound", description: "Stops the sound the bar is playing.", input: schema([:])) { _ in
        SoundLibrary.shared.stop()
        return .text("Stopped.")
    }

    // MARK: Device

    static let startBusy = MCPTool(
        name: "start_busy", title: "Start focus",
        description: "Starts the BUSY focus timer on the bar with the session saved on the bar, like its hardware button.",
        input: schema(["slot": .object(["type": "string", "enum": ["busy", "custom"], "description": "Which saved session. Default busy."])])
    ) { args in
        let device = DeviceModel.shared
        if device.host.isEmpty { await device.discover() }
        guard !device.host.isEmpty else { throw MCPToolError("The BUSY Bar is not found in the network.") }
        let slot = args["slot"]?.stringValue == "custom" ? "custom" : "busy"
        device.startBusy(slot: slot)
        return .text("Starting the \(slot) session.")
    }

    static let stopBusy = MCPTool(name: "stop_busy", title: "Stop focus", description: "Stops the BUSY focus timer.", input: schema([:])) { _ in
        let device = DeviceModel.shared
        if device.host.isEmpty { await device.discover() }
        guard !device.host.isEmpty else { throw MCPToolError("The BUSY Bar is not found in the network.") }
        device.stopBusy()
        return .text("Stopped.")
    }

    static let setBar = MCPTool(
        name: "set_bar", title: "Bar brightness and volume",
        description: "Sets the bar's screen brightness and speaker volume. Leave out what should stay as it is.",
        input: schema([
            "brightness": str("\"auto\", or 0…100."),
            "volume": int("0…100."),
        ])
    ) { args in
        let device = DeviceModel.shared
        if device.host.isEmpty { await device.discover() }
        guard !device.host.isEmpty else { throw MCPToolError("The BUSY Bar is not found in the network.") }
        if let b = args["brightness"]?.stringValue {
            if b.lowercased() == "auto" { device.setBrightness("auto") }
            else if let n = Int(b) ?? args["brightness"]?.intValue { device.setBrightness(String(max(0, min(100, n)))) }
            else { throw MCPToolError("brightness must be auto or 0…100.") }
        }
        if let v = args["volume"]?.intValue { device.setVolume(max(0, min(100, v))) }
        return .data(["brightness": .string(device.brightness), "volume": .int(device.volume)])
    }

    static let setMusicSync = MCPTool(
        name: "set_music_sync", title: "Music sync",
        description: "Starts or stops moving the lamps and the bar's screen to the Mac's sound.",
        input: schema(["on": bool("On or off.")], required: ["on"])
    ) { args in
        guard let on = args["on"]?.boolValue else { throw MCPToolError("on is required.") }
        let music = MusicEngine.shared
        if on != music.isOn { on ? music.start() : music.stop() }
        return .text(on ? "Music sync is on." : "Music sync is off.")
    }

    // MARK: Automation

    static let listRules = MCPTool(
        name: "list_rules", title: "Automation rules",
        description: "The user's automation rules (what happens when a focus session starts, pauses, rests or ends).",
        readOnly: true
    ) { _ in
        .data(["rules": .array(Automation.shared.rules.map {
            ["id": .string($0.id), "name": .string($0.name), "trigger": .string($0.trigger.rawValue), "enabled": .bool($0.enabled),
             "actions": .array($0.actions.map { .string($0.kind.rawValue) })]
        })])
    }

    static let runRule = MCPTool(
        name: "run_rule", title: "Run a rule",
        description: "Runs the actions of an automation rule now, whatever its trigger.",
        input: schema(["rule": str("Rule name or id from list_rules.")], required: ["rule"])
    ) { args in
        let wanted = try required(args, "rule")
        let automation = Automation.shared
        guard let rule = match(wanted, in: automation.rules, id: \.id, name: \.name) else {
            throw MCPToolError("No rule called \(wanted). Rules: \(automation.rules.map(\.name).joined(separator: ", ")).")
        }
        automation.run(rule)
        return .text("Ran \(rule.name).")
    }

    // MARK: Helpers

    static func busyPhase(_ s: BusyState) -> String {
        if !s.isRunning { return "off" }
        if s.paused { return "paused" }
        return s.isRest ? "rest" : "busy"
    }

    /// By id first, then by name without regard to case, then by the start of a name.
    static func match<T>(_ text: String, in items: [T], id: (T) -> String, name: (T) -> String) -> T? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if let hit = items.first(where: { id($0) == t }) { return hit }
        if let hit = items.first(where: { name($0).compare(t, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) { return hit }
        let starts = items.filter { name($0).range(of: t, options: [.caseInsensitive, .anchored, .diacriticInsensitive]) != nil }
        return starts.count == 1 ? starts[0] : nil
    }

    static func resolveLights(_ target: String?) throws -> (String, [String]) {
        let lights = LightsModel.shared
        let t = (target ?? "all").trimmingCharacters(in: .whitespaces)
        guard !lights.activeLights.isEmpty else { throw MCPToolError("No lamps found. Check that LAN control is on in Govee Home.") }
        if t.isEmpty || ["all", "все", "всё"].contains(t.lowercased()) { return ("all lamps", lights.activeLights.map(\.id)) }
        if let light = match(t, in: lights.lights, id: \.id, name: \.name) { return (light.name, [light.id]) }
        if let group = match(t, in: lights.groups, id: \.id, name: \.name) { return (group.name, lights.lights(in: group).map(\.id)) }
        let room = lights.activeLights.filter { !$0.room.isEmpty && $0.room.compare(t, options: .caseInsensitive) == .orderedSame }
        if !room.isEmpty { return ("room \(room[0].room)", room.map(\.id)) }
        throw MCPToolError("No lamp, group or room called \(t). Call list_lights to see the names.")
    }

    static func resolveSound(_ text: String) throws -> BarSound {
        let sounds = SoundLibrary.shared.sounds
        guard let sound = match(text, in: sounds, id: \.id, name: \.name) else {
            throw MCPToolError("No sound called \(text). Call list_sounds to see the names.")
        }
        return sound
    }

    static func required(_ args: [String: JSONValue], _ key: String) throws -> String {
        guard let v = args[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else {
            throw MCPToolError("\(key) is required.")
        }
        return v
    }

    static func color(_ value: JSONValue?) throws -> RGBA? {
        guard let text = value?.stringValue, !text.isEmpty else { return nil }
        guard let c = RGBA(hex: text) else {
            throw MCPToolError("\(text) is not a color: use #RRGGBB or a name such as red or blue (for warm white use kelvin 2700).")
        }
        return c
    }

    static func schema(_ properties: [String: JSONValue], required: [String] = []) -> JSONValue {
        var out: [String: JSONValue] = ["type": "object", "properties": .object(properties)]
        if !required.isEmpty { out["required"] = .array(required.map(JSONValue.string)) }
        return .object(out)
    }

    static func str(_ d: String) -> JSONValue { ["type": "string", "description": .string(d)] }
    static func int(_ d: String) -> JSONValue { ["type": "integer", "description": .string(d)] }
    static func num(_ d: String) -> JSONValue { ["type": "number", "description": .string(d)] }
    static func bool(_ d: String) -> JSONValue { ["type": "boolean", "description": .string(d)] }
}
// l10n:on
