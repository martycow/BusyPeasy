import AppKit
import SwiftUI

/// `BusyPeasy --shots <folder> [section …]` saves a picture of every section of the main window and quits.
/// For checking the interface without clicking through it. Uses real devices read-only; draws nothing on the bar.
enum Screenshots {
    static var requested: URL? {
        guard let i = CommandLine.arguments.firstIndex(of: "--shots"), CommandLine.arguments.count > i + 1 else { return nil }
        return URL(fileURLWithPath: CommandLine.arguments[i + 1])
    }

    static func run(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let names = Set(AppSection.allCases.map(\.rawValue) + ["editor"])
        let wanted = CommandLine.arguments.drop { $0 != "--shots" }.dropFirst(2).filter { names.contains($0) }
        let sections = AppSection.allCases.filter { wanted.isEmpty || wanted.contains($0.rawValue) }
        Task {
            try? await Task.sleep(for: .seconds(7))
            NSApp.activate(ignoringOtherApps: true)
            if let window = NSApp.windows.first(where: { $0.title == "BusyPeasy" && $0.frame.width > 400 }) {
                window.setContentSize(NSSize(width: 1240, height: 820))
            } else {
                // macOS remembered that the main window was closed: open one just for the pictures.
                let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 1240, height: 820), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
                window.title = "BusyPeasy"
                window.contentViewController = NSHostingController(rootView: RootView().frame(minWidth: 1240, minHeight: 820))
                window.isReleasedWhenClosed = false
                window.makeKeyAndOrderFront(nil)
                shotWindow = window
            }
            try? await Task.sleep(for: .seconds(1))
            for section in sections {
                AppState.shared.editing = nil
                AppState.shared.section = section
                try? await Task.sleep(for: .milliseconds(1200))
                capture(to: folder.appendingPathComponent("\(section.rawValue).png"))
                await countRenders(section.rawValue)
            }
            if wanted.isEmpty || wanted.contains("editor"), var widget = WidgetLibrary.shared.widget("clock.simple") ?? WidgetLibrary.shared.widgets.first {
                if TemplateField.alwaysOpen, var layers = widget.layouts["full"], !layers.isEmpty {
                    // show the value suggestions: a text that ends inside an open {{
                    layers[0].text = "CPU {{sys.c"
                    widget.layouts["full"] = layers
                    AppState.shared.selectLayer = layers[0].id
                }
                AppState.shared.edit(widget)
                try? await Task.sleep(for: .milliseconds(1500))
                capture(to: folder.appendingPathComponent("editor.png"))
                await countRenders("editor")
            }
            exit(0)
        }
    }

    /// With BUSYPEASY_COUNT_RENDERS: leaves the section alone for five seconds while a moving picture plays on the
    /// (preview of the) bar, and prints how many times each big screen was rebuilt. It should be close to zero.
    private static func countRenders(_ name: String) async {
        guard RenderCounter.enabled else { return }
        var a = PixelBuffer(width: 72, height: 16, fill: .black), b = a
        a.fillRect(x: 4, y: 4, w: 8, h: 8, RGBA(255, 0, 0))
        b.fillRect(x: 40, y: 4, w: 8, h: 8, RGBA(0, 255, 0))
        ScreenEngine.shared.notify(animation: PixelAnimation(frames: [a, b], delays: [0.1, 0.1]), seconds: 6)
        try? await Task.sleep(for: .milliseconds(500))
        RenderCounter.reset()
        try? await Task.sleep(for: .seconds(5))
        print("renders in 5 s while an animation plays, \(name): \(RenderCounter.summary.isEmpty ? "none" : RenderCounter.summary)")
        ScreenEngine.shared.dismissOverlay()
    }

    private static var shotWindow: NSWindow?

    private static func capture(to url: URL) {
        guard let window = shotWindow ?? NSApp.windows.first(where: { $0.title == "BusyPeasy" && $0.frame.width > 400 }),
              let view = window.contentView?.superview ?? window.contentView else {
            print("no window for \(url.lastPathComponent)")
            return
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("saved \(url.lastPathComponent) \(Int(view.bounds.width))x\(Int(view.bounds.height))")
    }
}
