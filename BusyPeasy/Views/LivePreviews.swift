import SwiftUI

// Small views for things that change many times a second: the bar's picture, a widget drawn with live data.
//
// Each of them reads the fast-changing state in its own body, so only that small view is redrawn. If a big screen
// read `ScreenEngine.shared.frame` or live data values in its own body, the whole screen would be rebuilt on every
// frame of an animation, and macOS closes an open menu or pop-up list when the view that holds it is rebuilt.

/// What the bar shows right now, always up to date.
struct LiveBarPreview: View {
    var scale: CGFloat = 8
    /// With the black body of the bar around the screen.
    var framed = true

    var body: some View {
        let frame = ScreenEngine.shared.frame
        if framed {
            BarPreview(buffer: frame, scale: scale)
        } else {
            PixelPreview(buffer: frame, scale: scale)
        }
    }
}

/// A widget drawn at one size: with sample values (for lists and the editor) or with live data (for a placed widget).
struct WidgetThumb: View {
    let widget: WidgetDefinition
    let size: WidgetSize
    var params: [String: String] = [:]
    var scale: CGFloat = 3
    var live = false
    var dots = true

    var body: some View {
        let hub = DataHub.shared
        // redraw when slow data (weather, prices) arrives
        let _ = hub.revision
        let ctx = live ? hub.context(for: widget, params: params) : hub.sampleContext
        PixelPreview(buffer: WidgetRenderer.render(widget, size: size, ctx: ctx, params: params, time: 0).flattened(), scale: scale, dots: dots)
    }
}

/// A whole page as a small picture.
struct PageThumb: View {
    let page: Page
    var scale: CGFloat = 1.5

    var body: some View {
        let _ = DataHub.shared.revision
        PixelPreview(buffer: ScreenEngine.shared.render(page, time: 0).flattened(), scale: scale)
    }
}

/// Name of what is on the bar's screen now (a page or the music).
struct ShowingName: View {
    var body: some View {
        Text(verbatim: ScreenEngine.shared.showingName).lineLimit(1)
    }
}

/// A dot that is lit while this page is the one on the bar's screen.
struct OnScreenDot: View {
    let pageID: String

    var body: some View {
        let engine = ScreenEngine.shared
        let on = engine.owner != .guest && engine.currentPage?.id == pageID
        Circle().fill(on ? Color.green : Color.clear).frame(width: 7, height: 7)
            .help(on ? "Эта страница сейчас на экране бара" : "")
    }
}

/// The status line under the bar's picture, with the notes about music and the BUSY timer.
struct ScreenStatus: View {
    var body: some View {
        let engine = ScreenEngine.shared
        VStack(alignment: .leading, spacing: 8) {
            Text(engine.status).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            if engine.owner == .guest, engine.guestMode == .instead {
                HStack {
                    Label("Сейчас экран занят музыкой. Страницы вернутся, когда музыка замолчит.", systemImage: "waveform")
                    Spacer()
                    Button("Вернуть страницы сейчас") { engine.dismissGuest() }
                }
                .font(.callout)
                .padding(10)
                .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if engine.owner == .timer {
                Label("Идёт сессия BUSY: бар показывает свой таймер. Это можно отключить в настройках (⌘,).", systemImage: "timer")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// The picture of the bar and its connection state at the bottom of the sidebar.
struct SidebarFooter: View {
    var body: some View {
        let device = DeviceModel.shared
        VStack(alignment: .leading, spacing: 8) {
            LiveBarPreview(scale: 2.5, framed: false)
                .frame(maxWidth: .infinity)
            HStack(spacing: 6) {
                Circle().fill(device.reachable == true ? .green : (device.reachable == nil ? .gray : .red)).frame(width: 7, height: 7)
                Text(device.reachable == true ? device.name : (device.reachable == nil ? L("Ищу BUSY Bar…") : L("BUSY Bar не отвечает")))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if device.reachable == true {
                    Text(verbatim: "\(device.status.battery)%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
    }
}
