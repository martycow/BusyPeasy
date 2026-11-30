import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A short looping picture: frames of the same size, each with its own time on screen.
nonisolated struct PixelAnimation: Sendable, Equatable {
    var frames: [PixelBuffer]
    /// Seconds each frame stays on screen. Same count as `frames`.
    var delays: [Double]

    init(frames: [PixelBuffer], delays: [Double]) {
        self.frames = frames
        self.delays = frames.indices.map { $0 < delays.count ? max(0.02, delays[$0]) : 0.2 }
    }

    /// Every frame for the same time.
    init(frames: [PixelBuffer], fps: Double) {
        self.init(frames: frames, delays: Array(repeating: 1 / max(0.5, fps), count: frames.count))
    }

    var width: Int { frames.first?.width ?? 0 }
    var height: Int { frames.first?.height ?? 0 }
    var duration: Double { delays.reduce(0, +) }
    var isAnimated: Bool { frames.count > 1 }

    /// The frame that is on screen `time` seconds after the start; the animation loops.
    func frame(at time: Double) -> PixelBuffer {
        guard let first = frames.first else { return PixelBuffer(width: 0, height: 0) }
        let total = duration
        guard frames.count > 1, total > 0 else { return first }
        var t = time.truncatingRemainder(dividingBy: total)
        if t < 0 { t += total }
        for (i, d) in delays.enumerated() {
            if t < d { return frames[i] }
            t -= d
        }
        return frames[frames.count - 1]
    }

    /// The frame number that is on screen at `time`.
    func index(at time: Double) -> Int {
        let total = duration
        guard frames.count > 1, total > 0 else { return 0 }
        var t = time.truncatingRemainder(dividingBy: total)
        if t < 0 { t += total }
        for (i, d) in delays.enumerated() {
            if t < d { return i }
            t -= d
        }
        return frames.count - 1
    }

    /// A looping GIF. Frames are drawn on black (LEDs have no transparency).
    func gifData(scale: Int = 1) -> Data? {
        guard !frames.isEmpty else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, frames.count, nil) else { return nil }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (i, frame) in frames.enumerated() {
            guard let image = frame.flattened().cgImage(scale: scale) else { return nil }
            let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delays[i], kCGImagePropertyGIFUnclampedDelayTime: delays[i]]]
            CGImageDestinationAddImage(dest, image, props as CFDictionary)
        }
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Reads a GIF, an animated PNG or any still picture. With `width`/`height` every frame is scaled to that size;
    /// without them frames keep their own size. At most `maxFrames` frames are kept, spread evenly over the animation.
    static func from(imageData data: Data, width: Int? = nil, height: Int? = nil, fit: Bool = false, smooth: Bool = true, maxFrames: Int = 64) -> PixelAnimation? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        let step = max(1, Int((Double(count) / Double(max(1, maxFrames))).rounded(.up)))
        var frames: [PixelBuffer] = []
        var delays: [Double] = []
        var i = 0
        while i < count {
            guard let image = CGImageSourceCreateImageAtIndex(source, i, nil) else { i += step; continue }
            let w = width ?? image.width, h = height ?? image.height
            frames.append(PixelBuffer.from(cgImage: image, width: w, height: h, fit: fit, smooth: width == nil ? false : smooth))
            // the time of the skipped frames goes to the kept one
            var delay = 0.0
            for j in i..<min(count, i + step) { delay += frameDelay(source, j) }
            delays.append(delay)
            i += step
        }
        guard !frames.isEmpty else { return nil }
        return PixelAnimation(frames: frames, delays: delays)
    }

    private static func frameDelay(_ source: CGImageSource, _ index: Int) -> Double {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else { return 0.1 }
        for (dictionary, unclamped, clamped) in [(kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
                                                 (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime)] {
            guard let d = props[dictionary] as? [CFString: Any] else { continue }
            if let v = d[unclamped] as? Double, v > 0 { return v }
            if let v = d[clamped] as? Double, v > 0 { return v }
        }
        return 0.1
    }
}
