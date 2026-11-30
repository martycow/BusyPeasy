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
        DeviceModel.shared.start()
        ScreenEngine.shared.start()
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
        // lamps get their old look back asynchronously; do not exit before the commands are out
        await MusicModule.settle()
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
