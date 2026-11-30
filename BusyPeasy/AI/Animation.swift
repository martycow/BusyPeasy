import CoreGraphics
import Foundation
import ImageIO

// Animated pictures: prompts, reading a model's frames, cutting sprite sheets, reading GIFs.

nonisolated extension PixelPrompt {
    /// Asks a text model for a short looping animation: one palette, several frames of rows.
    static func frames(_ prompt: String, target: PixelTarget, frames: Int, colors: Int, allowText: Bool) -> String {
        let w = target.width, h = target.height
        let limit = max(1, min(20, colors))
        var lines = [
            "Draw this as a short looping pixel-art animation: \(prompt.trimmingCharacters(in: .whitespacesAndNewlines))",
            "",
            "The canvas is exactly \(w) columns wide and \(h) rows high. Every pixel is one LED. Make exactly \(frames) frames.",
            "",
            "Answer with one JSON object in this shape, with no other text and no code fence:",
            ##"{"palette": {"a": "#FF3B30", "b": "#FFD60A"}, "frames": [["..aa..", ".abba."], ["..bb..", ".baab."]]}"##,
            "",
            "Rules:",
            "- \"frames\" has exactly \(frames) items. Each item is a list of exactly \(h) strings, each exactly \(w) characters long. Count them.",
            "- One palette for all frames. \".\" is an unlit pixel (black). Every other character must be a key of \"palette\".",
            "- Palette keys are single lowercase letters. Use at most \(limit) colors.",
            "- It is a loop: the last frame must lead back into the first one without a jump.",
            "- Only the moving part changes. Everything that does not move stays pixel-for-pixel identical in every frame, in the same place.",
            "- Move things by 1–2 pixels per frame so the motion reads; do not redraw the subject differently in each frame.",
            "- LEDs glow: use bright, saturated colors. Bold, simple shapes. No gradients, no dithering.",
            target.isIcon ? "- The subject fills the canvas and is centered."
                          : "- This is a wide strip: use the full width and the full height.",
            allowText ? "- Letters and digits are allowed where the description asks for them; make them at least 5 pixels high."
                      : "- No letters, digits or words unless the description asks for them.",
        ]
        if target == .icon8 {
            lines += ["", "Example: a beating heart on an 8×8 canvas, 2 frames:",
                      ##"{"palette": {"r": "#FF3B30"}, "frames": [[".rr..rr.", "rrrrrrrr", "rrrrrrrr", "rrrrrrrr", ".rrrrrr.", "..rrrr..", "...rr...", "........"], ["........", "..r..r..", ".rrrrrr.", ".rrrrrr.", "..rrrr..", "...rr...", "........", "........"]]}"##]
        }
        return lines.joined(separator: "\n")
    }

    static func retryFrames(problems: [String], target: PixelTarget, frames: Int) -> String {
        "That answer cannot be used:\n" + problems.prefix(8).map { "- " + $0 }.joined(separator: "\n")
            + "\n\nSend the whole animation again as one JSON object: \"palette\" and \"frames\" with exactly \(frames) frames, each exactly \(target.height) rows of exactly \(target.width) characters."
    }

    /// Wraps the user's description for an image model that must draw all frames on one sheet.
    static func spriteSheet(_ prompt: String, target: PixelTarget, sheet: SpriteSheet, frames: Int, colors: Int, allowText: Bool) -> String {
        var parts = [
            "A sprite sheet for a looping animation: \(prompt.trimmingCharacters(in: .whitespacesAndNewlines)).",
            "Layout: the picture is divided into a strict grid of \(sheet.columns) column\(sheet.columns == 1 ? "" : "s") and \(sheet.rows) row\(sheet.rows == 1 ? "" : "s") of equal cells, with no gaps, no grid lines, no frames and no numbers. Each cell holds one frame; frames go left to right, top to bottom. Draw exactly \(frames) frames\(sheet.cells > frames ? " and leave the remaining cells plain black" : "").",
            "Consistency: the same subject, the same size, the same position and the same colors in every cell; only the moving part changes a little from frame to frame, and the last frame leads back into the first.",
            "Style: chunky low-resolution pixel art for a tiny \(target.width)×\(target.height) RGB LED matrix sign. Bold, simple, blocky shapes with thick strokes.",
            "Colors: at most \(max(2, colors)) flat, bright, saturated colors on a pure black (#000000) background. No gradients, no shading, no glow, no texture.",
            sheet.cellNote,
        ]
        parts.append(allowText ? "Text only where the description asks for it, in very large blocky letters."
                               : "No text, letters, digits, captions or watermarks.")
        return parts.joined(separator: " ")
    }
}

/// How the frames of an animation are laid out on one big picture asked from an image model.
nonisolated struct SpriteSheet: Equatable, Sendable {
    /// "WIDTHxHEIGHT" for the request.
    var size: String
    var columns: Int
    var rows: Int
    /// Sentence for the prompt about the shape of a cell.
    var cellNote: String

    var cells: Int { columns * rows }

    var pixelSize: (width: Double, height: Double) {
        let parts = size.lowercased().split(separator: "x").compactMap { Double($0) }
        return parts.count == 2 ? (parts[0], parts[1]) : (1024, 1024)
    }

    /// Width of a cell divided by its height.
    var cellAspect: Double {
        let s = pixelSize
        return (s.width / Double(columns)) / (s.height / Double(rows))
    }

    /// Picks the picture size and the grid whose cells are closest in shape to the target, with few empty cells.
    /// The wide 72×16 strip stacks its frames in one column of a tall picture: six rows of 1024×1536 are 4:1 cells.
    static func plan(for target: PixelTarget, frames: Int, model: String) -> SpriteSheet {
        let n = max(2, min(12, frames))
        var sizes = ["1024x1024", "1536x1024", "1024x1536"]
        if ImagePlan.acceptsAnySize(model) { sizes += ["1536x512", "512x1536", "1536x768", "768x1536"] }
        let wanted = Double(target.width) / Double(target.height)
        var best: (score: Double, sheet: SpriteSheet)?
        for size in sizes {
            for columns in 1...n {
                let rows = Int((Double(n) / Double(columns)).rounded(.up))
                guard rows <= 12 else { continue }
                var sheet = SpriteSheet(size: size, columns: columns, rows: rows, cellNote: "")
                let s = sheet.pixelSize
                let cellW = s.width / Double(columns), cellH = s.height / Double(rows)
                // shape first; then empty cells and cells too small to draw in count against a layout
                var score = abs(log(sheet.cellAspect / wanted))
                score += 0.15 * Double(sheet.cells - n)
                if min(cellW, cellH) < 120 { score += 1 }
                if best == nil || score < best!.score {
                    let ratio = sheet.cellAspect
                    sheet.cellNote = ratio > wanted * 1.15 || ratio < wanted / 1.15
                        ? "Each cell is about \(Self.ratioText(ratio)); keep the subject inside the middle of its cell in a \(target.width):\(target.height) box and leave the rest of the cell black."
                        : "Each cell is a wide \(Self.ratioText(ratio)) strip; the subject fills its cell."
                    best = (score, sheet)
                }
            }
        }
        return best?.sheet ?? SpriteSheet(size: "1024x1024", columns: 2, rows: Int((Double(n) / 2).rounded(.up)), cellNote: "")
    }

    private static func ratioText(_ ratio: Double) -> String {
        ratio >= 1 ? String(format: "%.1f:1", ratio) : String(format: "1:%.1f", 1 / ratio)
    }

    /// Cuts the sheet into its first `frames` cells. Each cell loses a thin edge, where models like to draw lines.
    func cut(_ image: CGImage, frames: Int, inset: Double = 0.02) -> [SourceBitmap] {
        let w = Double(image.width), h = Double(image.height)
        let cellW = w / Double(columns), cellH = h / Double(rows)
        var out: [SourceBitmap] = []
        for i in 0..<min(frames, cells) {
            let column = i % columns, row = i / columns
            let rect = CGRect(x: Double(column) * cellW + cellW * inset, y: Double(row) * cellH + cellH * inset,
                              width: cellW * (1 - 2 * inset), height: cellH * (1 - 2 * inset)).integral
            guard let cell = image.cropping(to: rect), let bitmap = SourceBitmap(cgImage: cell) else { continue }
            out.append(bitmap)
        }
        return out
    }
}

/// A text model's animation, parsed and fitted to the target size.
nonisolated struct FramesAnswer: Equatable, Sendable {
    var frames: [PixelBuffer]
    var notes: [String] = []
}

nonisolated extension PixelAnswerParser {
    /// Reads `{"palette": {…}, "frames": [[rows…], …]}` and its usual variations: frames as objects with "rows",
    /// one object per frame, or plain blocks of rows separated by other lines.
    static func parseFrames(_ text: String, width: Int, height: Int, count: Int) throws -> FramesAnswer {
        let cleaned = AnswerText.clean(text)
        var palette: [Character: RGBA] = [:]
        var blocks: [[String]] = []

        for candidate in AnswerText.jsonObjects(in: cleaned) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(candidate.utf8)) as? [String: Any] else { continue }
            let (p, _) = read(object)
            var found: [[String]] = []
            for key in ["frames", "animation", "images", "pictures"] {
                guard let list = object[key] as? [Any] else { continue }
                for item in list {
                    if let rows = item as? [String] {
                        found.append(rows)
                    } else if let frame = item as? [String: Any] {
                        let (framePalette, rows) = read(frame)
                        if !rows.isEmpty { found.append(rows) }
                        for (k, v) in framePalette where palette[k] == nil { palette[k] = v }
                    }
                }
                if !found.isEmpty { break }
            }
            if !found.isEmpty {
                for (k, v) in p { palette[k] = v }
                blocks = found
                break
            }
        }
        if blocks.isEmpty {
            // one JSON object per frame, in the order they are written
            var perFrame: [[String]] = []
            for candidate in AnswerText.jsonObjects(in: cleaned, ordered: true) {
                guard let object = try? JSONSerialization.jsonObject(with: Data(candidate.utf8)) as? [String: Any] else { continue }
                let (p, rows) = read(object)
                for (k, v) in p where palette[k] == nil { palette[k] = v }
                if !rows.isEmpty { perFrame.append(rows) }
            }
            if perFrame.count >= 2 { blocks = perFrame }
        }
        if blocks.isEmpty {
            let runs = looseRuns(cleaned, width: width).filter { $0.count >= max(2, height / 2) }
            if runs.count >= 2 {
                blocks = runs
                for (k, v) in loosePalette(cleaned) where palette[k] == nil { palette[k] = v }
            }
        }
        guard blocks.count >= 2 else {
            throw PixelParseError(problems: [blocks.isEmpty ? "No frames found: the answer must be a JSON object with \"palette\" and \"frames\"."
                                                            : "Only one frame found; an animation needs \(count)."])
        }

        var frames: [PixelBuffer] = []
        var notes: [String] = []
        var problems: [String] = []
        for (i, rows) in blocks.enumerated() {
            do {
                let answer = try build(rows: rows, palette: palette, width: width, height: height, allowBlank: true)
                frames.append(answer.buffer)
                for note in answer.notes where !notes.contains(note) { notes.append(note) }
            } catch let error as PixelParseError {
                problems += error.problems.map { "Frame \(i + 1): \($0)" }
            }
        }
        if !problems.isEmpty { throw PixelParseError(problems: problems) }
        guard frames.contains(where: { !$0.isBlank }) else {
            throw PixelParseError(problems: ["Every frame is empty or too dark to see: use bright colors for the lit pixels."])
        }
        if Set(frames).count == 1 {
            throw PixelParseError(problems: ["All \(frames.count) frames are identical, so nothing moves. Change the moving part from frame to frame."])
        }
        if frames.count != count {
            notes.append(String(localized: "Модель прислала кадров: \(frames.count), просили \(count)."))
        }
        if frames.count > 12 { frames = Array(frames.prefix(12)) }
        return FramesAnswer(frames: frames, notes: notes)
    }
}

extension PictureGenerator {
    /// An animation drawn by a text model, frame by frame. An unusable answer is sent back once with what is wrong.
    static func frames(prompt: String, target: PixelTarget, frames: Int, colors: Int, allowText: Bool, provider: any AIProvider, model: String,
                       progress: (String) -> Void = { _ in }) async throws -> FramesAnswer {
        var messages = [AIMessage.user(PixelPrompt.frames(prompt, target: target, frames: frames, colors: colors, allowText: allowText))]
        progress(L("Модель рисует кадры по точкам…"))
        let first = try await provider.text(AITextRequest(model: model, system: PixelPrompt.system, messages: messages))
        do {
            return try PixelAnswerParser.parseFrames(first, width: target.width, height: target.height, count: frames)
        } catch let error as PixelParseError {
            progress(L("Анимация не получилась — модель пробует ещё раз…"))
            messages += [.assistant(String(first.prefix(12000))), .user(PixelPrompt.retryFrames(problems: error.problems, target: target, frames: frames))]
            let second = try await provider.text(AITextRequest(model: model, system: PixelPrompt.system, messages: messages))
            do {
                var answer = try PixelAnswerParser.parseFrames(second, width: target.width, height: target.height, count: frames)
                answer.notes.insert(L("Получилось со второй попытки."), at: 0)
                return answer
            } catch is PixelParseError {
                throw AIError(kind: .badAnswer, message: L("Модель дважды прислала анимацию, которую не удалось разобрать."),
                              hint: L("Попробуйте ещё раз, возьмите меньше кадров, размер поменьше или модель сильнее."))
            }
        }
    }

    /// An animation drawn by an image model as one sprite sheet, cut into frames.
    static func spriteSheet(prompt: String, target: PixelTarget, frames: Int, colors: Int, allowText: Bool, provider: any AIProvider, model: String,
                            quality: String = "low", progress: (String) -> Void = { _ in }) async throws -> [SourceBitmap] {
        func ask(_ sheet: SpriteSheet) async throws -> [SourceBitmap] {
            let text = PixelPrompt.spriteSheet(prompt, target: target, sheet: sheet, frames: frames, colors: colors, allowText: allowText)
            let data = try await provider.image(AIImageRequest(model: model, prompt: text, size: sheet.size, quality: quality))
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw AIError(kind: .badAnswer, message: L("Модель прислала файл, который не открывается как картинка."), hint: L("Попробуйте ещё раз."))
            }
            let cut = sheet.cut(image, frames: frames)
            guard cut.count >= 2 else {
                throw AIError(kind: .badAnswer, message: L("Из картинки модели не получилось вырезать кадры."), hint: L("Попробуйте ещё раз или способ «По точкам»."))
            }
            return cut
        }
        progress(L("Модель рисует лист с кадрами…"))
        let sheet = SpriteSheet.plan(for: target, frames: frames, model: model)
        do {
            return try await ask(sheet)
        } catch let error as AIError where error.kind == .badRequest && isAboutSize(error.detail) {
            progress(L("Этот размер модель не умеет — пробуем обычный…"))
            return try await ask(SpriteSheet.plan(for: target, frames: frames, model: ""))
        }
    }
}

nonisolated enum AnimatedImport {
    /// How many pictures a file holds: more than one for a GIF or an animated PNG.
    static func frameCount(_ data: Data) -> Int {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return 0 }
        return CGImageSourceGetCount(source)
    }

    /// The frames of an animated file as big pictures, thinned evenly to `maxFrames`, and the average time of a kept frame.
    static func read(_ data: Data, maxFrames: Int) -> (sources: [SourceBitmap], seconds: Double)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        let step = max(1, Int((Double(count) / Double(max(1, maxFrames))).rounded(.up)))
        var frames: [SourceBitmap] = []
        var index = 0
        while index < count {
            if let image = CGImageSourceCreateImageAtIndex(source, index, nil), let bitmap = SourceBitmap(cgImage: image) { frames.append(bitmap) }
            index += step
        }
        guard !frames.isEmpty else { return nil }
        // total time from the core reader, which knows GIF and APNG delays
        let total = PixelAnimation.from(imageData: data, width: 1, height: 1, maxFrames: 4096)?.duration ?? Double(count) * 0.1
        return (frames, max(0.03, min(2, total / Double(frames.count))))
    }
}
