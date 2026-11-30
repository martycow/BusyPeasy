import SwiftUI

// Shared pieces of the interface. Feature screens use these so the app looks like one thing.

/// Draws a bitmap as an LED matrix: every pixel is a round dot on a dark panel.
struct PixelPreview: View {
    let buffer: PixelBuffer
    /// Size of one LED in points.
    var scale: CGFloat = 6
    /// Round dots look like the real bar; squares are better for editing.
    var dots = true
    var showGrid = false

    var body: some View {
        Canvas { context, _ in
            let s = scale
            context.fill(Path(CGRect(x: 0, y: 0, width: CGFloat(buffer.width) * s, height: CGFloat(buffer.height) * s)), with: .color(.black))
            for y in 0..<buffer.height {
                for x in 0..<buffer.width {
                    let p = buffer.pixels[y * buffer.width + x]
                    let rect = CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: s, height: s)
                    if p.a == 0 || (p.r < 6 && p.g < 6 && p.b < 6) {
                        if dots {
                            context.fill(Path(ellipseIn: rect.insetBy(dx: s * 0.3, dy: s * 0.3)), with: .color(.white.opacity(0.06)))
                        }
                        continue
                    }
                    let color = Color(red: Double(p.r) / 255, green: Double(p.g) / 255, blue: Double(p.b) / 255).opacity(Double(p.a) / 255)
                    if dots {
                        context.fill(Path(ellipseIn: rect.insetBy(dx: s * 0.12, dy: s * 0.12)), with: .color(color))
                    } else {
                        context.fill(Path(rect), with: .color(color))
                    }
                }
            }
            if showGrid, s >= 4 {
                var grid = Path()
                for x in 0...buffer.width { grid.move(to: CGPoint(x: CGFloat(x) * s, y: 0)); grid.addLine(to: CGPoint(x: CGFloat(x) * s, y: CGFloat(buffer.height) * s)) }
                for y in 0...buffer.height { grid.move(to: CGPoint(x: 0, y: CGFloat(y) * s)); grid.addLine(to: CGPoint(x: CGFloat(buffer.width) * s, y: CGFloat(y) * s)) }
                context.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 0.5)
            }
        }
        .frame(width: CGFloat(buffer.width) * scale, height: CGFloat(buffer.height) * scale)
        .clipShape(RoundedRectangle(cornerRadius: max(2, scale * 0.6), style: .continuous))
    }
}

/// The bar itself: a black body with the screen inside. Used wherever the whole 72×16 screen is shown.
struct BarPreview: View {
    let buffer: PixelBuffer
    var scale: CGFloat = 8

    var body: some View {
        PixelPreview(buffer: buffer, scale: scale)
            .padding(scale * 1.2)
            .background(Color.black, in: RoundedRectangle(cornerRadius: scale * 2.2, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: scale * 2.2, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
}

/// A rounded panel for a group of controls.
struct Card<Content: View>: View {
    var title: String?
    var symbol: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, symbol: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Label {
                    Text(title).font(.headline)
                } icon: {
                    if let symbol { Image(systemName: symbol).foregroundStyle(.tint) }
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Page scaffold: a big title, a one-line explanation, then the content in a scroll view.
struct Screen<Content: View, Actions: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var actions: Actions
    @ViewBuilder var content: Content

    init(_ title: String, subtitle: String? = nil, @ViewBuilder actions: () -> Actions, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.actions = actions()
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.largeTitle.bold())
                        if let subtitle { Text(subtitle).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    actions
                }
                content
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension Screen where Actions == EmptyView {
    init(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, subtitle: subtitle, actions: { EmptyView() }, content: content)
    }
}

/// A small colored dot with a label: "● На связи".
struct StatusDot: View {
    let text: String
    var color: Color = .green

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// A message for an empty list, with one action.
struct EmptyHint: View {
    let symbol: String
    let title: String
    var message: String = ""
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            if !message.isEmpty { Text(message) }
        } actions: {
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(.borderedProminent) }
        }
    }
}

extension Color {
    init(_ c: RGBA) {
        self.init(red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255)
    }

    /// The color as LED values. Colors outside sRGB are clipped.
    var rgba: RGBA {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return RGBA(UInt8(max(0, min(1, ns.redComponent)) * 255), UInt8(max(0, min(1, ns.greenComponent)) * 255), UInt8(max(0, min(1, ns.blueComponent)) * 255))
    }
}

/// A color well bound to a "#RRGGBB" string.
struct HexColorPicker: View {
    let title: String
    @Binding var hex: String

    var body: some View {
        ColorPicker(title, selection: Binding(
            get: { Color(RGBA(hex: hex) ?? .white) },
            set: { hex = $0.rgba.hex }
        ), supportsOpacity: false)
    }
}
