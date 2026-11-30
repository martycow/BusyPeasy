import AppKit
import Foundation

/// Starts the long-running parts of the app once, and stops them on quit.
enum AppBootstrap {
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        registerSources()
        if let i = CommandLine.arguments.firstIndex(of: "--sheet"), CommandLine.arguments.count > i + 1 {
            ContactSheet.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            exit(0)
        }
        if CommandLine.arguments.contains("--lights-test") {
            // Read-only check of lamp discovery: prints what answers and quits.
            Task {
                let model = LightsModel.shared
                await model.scan()
                print("lamps: \(model.lights.count), online: \(model.online.count), error: \(model.lastError ?? "none")")
                for light in model.lights {
                    let s = model.states[light.id]
                    print("  \(light.model) \(light.address) \(light.name) on=\(s?.on ?? false) brightness=\(s?.brightness ?? -1) \(s?.color.hex ?? "?") kelvin=\(s?.kelvin ?? -1)")
                }
                exit(0)
            }
            return
        }
        if CommandLine.arguments.contains("--bar-test") {
            // End-to-end check with the real bar: draws each page for a moment, reads the screen back, compares, gives the screen back.
            Task {
                let device = DeviceModel.shared
                if device.host.isEmpty { await device.discover() }
                await device.refreshStatus()
                print("bar: \(device.host) reachable=\(device.reachable == true) firmware=\(device.status.firmware) access=\(device.accessMode) busy=\(device.busy.phase)")
                let engine = ScreenEngine.shared
                for page in engine.pages {
                    // let slow sources answer first
                    _ = engine.render(page, time: 1)
                    try? await Task.sleep(for: .seconds(2))
                    let frame = engine.render(page, time: 1).flattened()
                    do {
                        let started = Date()
                        try await device.client.drawFrame(frame, app: DeviceModel.appName, priority: device.priority)
                        let ms = Int(Date().timeIntervalSince(started) * 1000)
                        try? await Task.sleep(for: .milliseconds(600))
                        let seen = try await device.client.screen()
                        let lit = frame.pixels.indices.filter { frame.pixels[$0].luminance > 0.2 }
                        let match = lit.filter { seen.pixels[$0].luminance > 0.05 }.count
                        let dark = frame.pixels.indices.filter { frame.pixels[$0].luminance < 0.02 }
                        let darkMatch = dark.filter { seen.pixels[$0].luminance < 0.1 }.count
                        print("page \(page.name): sent in \(ms) ms, lit pixels shown \(match)/\(lit.count), dark pixels dark \(darkMatch)/\(dark.count)")
                    } catch {
                        print("page \(page.name): FAILED \(error.localizedDescription)")
                    }
                    try? await Task.sleep(for: .seconds(1))
                }
                try? await device.client.clear(app: DeviceModel.appName)
                print("screen given back")
                exit(0)
            }
            return
        }
        DeviceModel.shared.start()
        ScreenEngine.shared.start()
        if let folder = Screenshots.requested {
            // Look, do not touch: no frames to the bar, no rules, no effects.
            LightsModel.shared.start()
            Screenshots.run(to: folder)
            return
        }
        Modules.start()
    }

    /// Core data sources. Feature modules add their own in `Modules.start()`.
    static func registerSources() {
        let hub = DataHub.shared
        hub.register(TimeSource())
        hub.register(SystemSource())
        hub.register(BusySource())
        Modules.registerSources(hub)
    }

    static func shutdown() async {
        Modules.stop()
        await ScreenEngine.shared.releaseAndWait()
    }
}

/// Draws every widget at every size with sample data, for checking presets by eye:
/// `sheet-<n>.png` (scaled 6×, three columns: 1/3, 1/2, full) and `sheet.txt` with a list of problems.
enum ContactSheet {
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let widgets = WidgetLibrary.shared.widgets
        let ctx = DataHub.shared.sampleOnlyContext
        var report: [String] = []
        let perSheet = 24
        let rowH = WidgetSize.height + 3
        let width = 24 + 2 + 36 + 2 + 72
        for (n, chunk) in stride(from: 0, to: widgets.count, by: perSheet).map({ Array(widgets[$0..<min($0 + perSheet, widgets.count)]) }).enumerated() {
            var sheet = PixelBuffer(width: width, height: chunk.count * rowH, fill: RGBA(24, 24, 28))
            for (row, widget) in chunk.enumerated() {
                var x = 0
                for size in WidgetSize.allCases {
                    var cell = PixelBuffer(width: size.width, height: WidgetSize.height, fill: .black)
                    let drawn = WidgetRenderer.render(widget, size: size, ctx: ctx, params: [:], time: 0.2)
                    cell.blit(drawn, x: 0, y: 0)
                    sheet.blit(cell, x: x, y: row * rowH)
                    if drawn.isBlank { report.append("\(widget.id) \(size.rawValue): пусто") }
                    x += size.width + 2
                }
                let missing = widget.sources.filter { DataHub.shared.source($0) == nil }
                if !missing.isEmpty { report.append("\(widget.id): нет источника данных \(missing.sorted().joined(separator: ", "))") }
                let known = Set(ctx.values.keys).union(ctx.numbers.keys).union(ctx.series.keys)
                let unknown = widget.dataKeys.filter { !known.contains($0) }
                if !unknown.isEmpty { report.append("\(widget.id): неизвестные значения \(unknown.sorted().joined(separator: ", "))") }
            }
            try? sheet.pngData(scale: 6)?.write(to: folder.appendingPathComponent("sheet-\(n + 1).png"))
            let names = chunk.enumerated().map { "\($0 + 1). \($1.id) — \($1.name)" }.joined(separator: "\n")
            try? names.write(to: folder.appendingPathComponent("sheet-\(n + 1).txt"), atomically: true, encoding: .utf8)
        }
        report.insert("Виджетов: \(widgets.count). Источников данных: \(DataHub.shared.sources.count).", at: 0)
        try? report.joined(separator: "\n").write(to: folder.appendingPathComponent("sheet.txt"), atomically: true, encoding: .utf8)
        print(report.joined(separator: "\n"))
    }
}
