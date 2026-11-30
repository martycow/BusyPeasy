import Foundation

/// Draws a widget into a bitmap of its size. The same picture goes to the app's preview and to the BUSY Bar.
enum WidgetRenderer {
    /// - Parameters:
    ///   - time: seconds, drives scrolling and blinking.
    static func render(_ widget: WidgetDefinition, size: WidgetSize, ctx: DataContext, params: [String: String] = [:], time: Double = 0) -> PixelBuffer {
        var out = PixelBuffer(width: size.width, height: WidgetSize.height)
        guard let (layers, designed) = widget.layers(for: size) else { return out }
        var merged = widget.defaultParams
        // a setting saved while the app was in Russian (a choice, a default text) still has to match the translated widget
        merged.merge(widget.builtin ? params.mapValues(Loc.preset) : params) { _, new in new }
        if designed == size {
            for layer in layers { draw(layer, into: &out, ctx: ctx, params: merged, time: time) }
        } else {
            // Drawn for another size: render at that size, then center or crop.
            var inner = PixelBuffer(width: designed.width, height: WidgetSize.height)
            for layer in layers { draw(layer, into: &inner, ctx: ctx, params: merged, time: time) }
            out.blit(inner, x: (size.width - designed.width) / 2, y: 0)
        }
        return out
    }

    static func color(_ template: String?, _ ctx: DataContext, _ params: [String: String], fallback: RGBA = .white) -> RGBA {
        guard let template, !template.isEmpty else { return fallback }
        return RGBA(hex: Template.render(template, ctx, params: params)) ?? fallback
    }

    static func draw(_ layer: Layer, into out: inout PixelBuffer, ctx: DataContext, params: [String: String], time: Double) {
        if let cond = layer.visibleIf, !cond.isEmpty, !Template.condition(cond, ctx, params: params) { return }
        if layer.blink == true, Int(time * 2) % 2 == 1 { return }
        let color = color(layer.color, ctx, params)
        switch layer.kind {
        case .text: drawText(layer, &out, ctx, params, time, color)
        case .icon:
            let name = Template.render(layer.icon ?? "", ctx, params: params)
            let size = layer.h ?? 8
            guard let icon = IconLibrary.shared.buffer(name, tint: color, size: size) else { return }
            var x = layer.x
            switch layer.align ?? .left {
            case .left: break
            case .center: x -= icon.width / 2
            case .right: x -= icon.width
            }
            out.blit(icon, x: x, y: layer.y)
        case .rect:
            let w = layer.w ?? out.width, h = layer.h ?? out.height
            switch layer.style ?? "fill" {
            case "stroke":
                out.strokeRect(x: layer.x, y: layer.y, w: w, h: h, color)
            case "gradient":
                let end = Self.color(layer.color2, ctx, params, fallback: .black)
                for i in 0..<max(1, w) {
                    out.fillRect(x: layer.x + i, y: layer.y, w: 1, h: h, color.mixed(with: end, w > 1 ? Double(i) / Double(w - 1) : 0))
                }
            case "gradient_v":
                let end = Self.color(layer.color2, ctx, params, fallback: .black)
                for i in 0..<max(1, h) {
                    out.fillRect(x: layer.x, y: layer.y + i, w: w, h: 1, color.mixed(with: end, h > 1 ? Double(i) / Double(h - 1) : 0))
                }
            default:
                out.fillRoundRect(x: layer.x, y: layer.y, w: w, h: h, radius: layer.radius ?? 0, color)
            }
        case .bar: drawBar(layer, &out, ctx, params, color)
        case .spark: drawSpark(layer, &out, ctx, params, color)
        case .image:
            let id = Template.render(layer.icon ?? "", ctx, params: params)
            guard var image = AssetStore.shared.buffer(id.hasPrefix("asset:") ? String(id.dropFirst(6)) : id, time: time) else { return }
            if let w = layer.w, let h = layer.h, w != image.width || h != image.height, let cg = image.cgImage() {
                image = PixelBuffer.from(cgImage: cg, width: w, height: h, fit: false, smooth: true)
            }
            out.blit(image, x: layer.x, y: layer.y)
        case .spectrum:
            let bands = ctx.series[layer.series ?? "audio.bands"] ?? []
            let w = layer.w ?? out.width, h = layer.h ?? out.height
            guard !bands.isEmpty, w > 0 else { return }
            let barW = max(1, Int(layer.radius ?? 2))
            let step = barW + 1
            let count = max(1, w / step)
            let end = Self.color(layer.color2, ctx, params, fallback: color)
            for i in 0..<count {
                let v = bands[min(bands.count - 1, i * bands.count / count)]
                let bh = max(1, Int((max(0, min(1, v)) * Double(h)).rounded()))
                let c = color.mixed(with: end, count > 1 ? Double(i) / Double(count - 1) : 0)
                out.fillRect(x: layer.x + i * step, y: layer.y + h - bh, w: barW, h: bh, c)
            }
        }
    }

    private static func drawText(_ layer: Layer, _ out: inout PixelBuffer, _ ctx: DataContext, _ params: [String: String], _ time: Double, _ color: RGBA) {
        let text = Template.render(layer.text ?? "", ctx, params: params)
        guard !text.isEmpty else { return }
        let font = Fonts.font(layer.font ?? .small)
        let tw = font.width(of: text)
        if let w = layer.w, w > 0 {
            let box = layer.x...(layer.x + w - 1)
            if tw > w, layer.scroll == true {
                // marquee: 20 pixels a second, a gap of 12 pixels between repeats
                let period = tw + 12
                let offset = Int(time * 20) % period
                font.draw(text, into: &out, x: layer.x - offset, y: layer.y, color: color, clip: box)
                font.draw(text, into: &out, x: layer.x - offset + period, y: layer.y, color: color, clip: box)
                return
            }
            var x = layer.x
            switch layer.align ?? .left {
            case .left: break
            case .center: x += (w - tw) / 2
            case .right: x += w - tw
            }
            font.draw(text, into: &out, x: tw > w ? layer.x : x, y: layer.y, color: color, clip: box)
        } else {
            var x = layer.x
            switch layer.align ?? .left {
            case .left: break
            case .center: x -= tw / 2
            case .right: x -= tw
            }
            font.draw(text, into: &out, x: x, y: layer.y, color: color)
        }
    }

    private static func fraction(_ layer: Layer, _ ctx: DataContext, _ params: [String: String]) -> Double {
        let lo = layer.min ?? 0, hi = layer.max ?? 100
        guard let v = Template.number(layer.value ?? "0", ctx, params: params), hi != lo else { return 0 }
        return max(0, min(1, (v - lo) / (hi - lo)))
    }

    private static func drawBar(_ layer: Layer, _ out: inout PixelBuffer, _ ctx: DataContext, _ params: [String: String], _ color: RGBA) {
        let w = layer.w ?? out.width, h = layer.h ?? 2
        let f = fraction(layer, ctx, params)
        let back = Self.color(layer.color2, ctx, params, fallback: RGBA(40, 40, 44))
        switch layer.style ?? "h" {
        case "v":
            out.fillRect(x: layer.x, y: layer.y, w: w, h: h, back)
            let filled = Int((f * Double(h)).rounded())
            out.fillRect(x: layer.x, y: layer.y + h - filled, w: w, h: filled, color)
        case "dots":
            // one dot per 2 pixels of width
            let count = max(1, (w + 1) / 2)
            let lit = Int((f * Double(count)).rounded())
            for i in 0..<count {
                out.fillRect(x: layer.x + i * 2, y: layer.y, w: 1, h: h, i < lit ? color : back)
            }
        case "segments":
            let count = max(1, Int(layer.radius ?? 5))
            let segW = max(1, (w - (count - 1)) / count)
            let lit = Int((f * Double(count)).rounded())
            for i in 0..<count {
                out.fillRect(x: layer.x + i * (segW + 1), y: layer.y, w: segW, h: h, i < lit ? color : back)
            }
        default:
            out.fillRect(x: layer.x, y: layer.y, w: w, h: h, back)
            out.fillRect(x: layer.x, y: layer.y, w: Int((f * Double(w)).rounded()), h: h, color)
        }
    }

    private static func drawSpark(_ layer: Layer, _ out: inout PixelBuffer, _ ctx: DataContext, _ params: [String: String], _ color: RGBA) {
        let w = layer.w ?? out.width, h = layer.h ?? 8
        guard let all = ctx.series[layer.series ?? ""], !all.isEmpty, w > 0, h > 0 else { return }
        let data = Array(all.suffix(w))
        let lo = layer.min ?? (data.min() ?? 0)
        var hi = layer.max ?? (data.max() ?? 1)
        if hi <= lo { hi = lo + 1 }
        func yFor(_ v: Double) -> Int {
            let f = max(0, min(1, (v - lo) / (hi - lo)))
            return layer.y + h - 1 - Int((f * Double(h - 1)).rounded())
        }
        let startX = layer.x + (w - data.count)
        let style = layer.style ?? "line"
        let dim = color.scaled(0.35)
        var previous: Int?
        for (i, v) in data.enumerated() {
            let x = startX + i
            let y = yFor(v)
            switch style {
            case "bars":
                out.fillRect(x: x, y: y, w: 1, h: layer.y + h - y, color)
            case "area":
                out.fillRect(x: x, y: y, w: 1, h: layer.y + h - y, dim)
                out.plot(x, y, color)
            default:
                if let previous { out.line(x0: x - 1, y0: previous, x1: x, y1: y, color) } else { out.plot(x, y, color) }
            }
            previous = y
        }
    }
}

/// Puts the widgets of a page next to each other on the 72×16 screen.
enum PageRenderer {
    static let width = 72
    static let height = 16

    static func render(_ page: Page, library: (String) -> WidgetDefinition?, context: (WidgetInstance, WidgetDefinition) -> DataContext, time: Double) -> PixelBuffer {
        var out = PixelBuffer(width: width, height: height, fill: .black)
        var x = 0
        for (i, size) in page.layout.sizes.enumerated() {
            defer { x += size.width }
            guard i < page.slots.count, let instance = page.slots[i], let widget = library(instance.widgetID) else { continue }
            let ctx = context(instance, widget)
            out.blit(WidgetRenderer.render(widget, size: size, ctx: ctx, params: instance.params, time: time), x: x, y: 0)
        }
        return out
    }
}
