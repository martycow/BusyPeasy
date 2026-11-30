import AppKit
import CoreGraphics
import Foundation

/// `BusyPeasy --icon <file.png>` draws the app icon (1024×1024): the bar with a pea-green smile of LEDs.
enum AppIconMaker {
    static func write(to url: URL) {
        let size = 1024
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        let full = CGRect(x: 0, y: 0, width: size, height: size)
        // rounded square background, the macOS icon shape with its margin
        let tile = full.insetBy(dx: 100, dy: 100)
        let path = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
        ctx.addPath(path)
        ctx.clip()
        let colors = [CGColor(red: 1.0, green: 0.55, blue: 0.20, alpha: 1), CGColor(red: 0.93, green: 0.30, blue: 0.12, alpha: 1)] as CFArray
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])

        // the bar body
        let bar = CGRect(x: tile.minX + 70, y: tile.midY - 125, width: tile.width - 140, height: 250)
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 54, cornerHeight: 54, transform: nil))
        ctx.setFillColor(CGColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1))
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)

        // LEDs: 24×6 picture
        let art = [
            "........................",
            ".gg..gg.......ww.w.w.ww.",
            ".gg..gg.......w.w.w.w.w.",
            "..............w.w.w.w.w.",
            ".g....g.......w.w.w.w.w.",
            "..gggg........ww.w.w.ww.",
        ]
        let cols = 24, rows = art.count
        let screen = bar.insetBy(dx: 38, dy: 44)
        let cell = min(screen.width / CGFloat(cols), screen.height / CGFloat(rows))
        let originX = screen.midX - cell * CGFloat(cols) / 2
        let originY = screen.midY + cell * CGFloat(rows) / 2
        for (y, row) in art.enumerated() {
            for (x, ch) in row.enumerated() {
                let rect = CGRect(x: originX + CGFloat(x) * cell, y: originY - CGFloat(y + 1) * cell, width: cell, height: cell).insetBy(dx: cell * 0.14, dy: cell * 0.14)
                switch ch {
                case "g": ctx.setFillColor(CGColor(red: 0.45, green: 0.95, blue: 0.35, alpha: 1))
                case "w": ctx.setFillColor(CGColor(red: 1, green: 0.85, blue: 0.55, alpha: 1))
                default: ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.07))
                }
                ctx.fillEllipse(in: rect)
            }
        }
        guard let image = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("icon written to \(url.path)")
    }
}
