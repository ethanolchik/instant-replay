import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The moment something went wrong as a few frames in order, because most coding agents can look at images but not video.
struct FrameSequence {
    static let maxFrames = 9
    private static let columns = 3
    static let thumbnailWidth = 320, thumbnailHeight = 200
    private static let maxSeconds = 10.0

    /// Frames in order, always including those either side of the biggest changes.
    let frames: [FrameRef]

    init(_ replay: Replay, source: URL) {
        let window = Self.window(replay)
        var candidates = replay.frames.filter { $0.offset > window.lowerBound && $0.offset <= window.upperBound }
        // The frame already on screen when the window opens.
        if var first = replay.frame(at: window.lowerBound) {
            first.offset = max(first.offset, window.lowerBound)
            if first.file != candidates.first?.file { candidates.insert(first, at: 0) }
        }
        var previous: [UInt8]?
        var changes = candidates.map { frame -> Int in
            let pixels = Self.thumbnail(source.appendingPathComponent(frame.file))
            defer { previous = pixels ?? previous }
            guard let pixels, let previous else { return 0 }
            return zip(pixels, previous).count { abs(Int($0) - Int($1)) > 24 }
        }
        let settled = Self.firstSettled(changes: changes, times: candidates.map(\.offset), anchor: Self.anchor(replay))
        candidates.removeFirst(settled)
        changes.removeFirst(settled)
        frames = Self.pick(changes: changes, times: candidates.map(\.offset)).map { candidates[$0] }
    }

    /// When the problem most likely showed: at the first error, or else at the last thing the person did.
    static func anchor(_ replay: Replay) -> Double {
        let action = replay.exportedEvents.last { $0.kind == .action }
        let event = replay.problem == nil ? replay.likelyCause ?? action : action
        return event.map(replay.offset) ?? replay.trimEnd
    }

    /// Scrolling and page changes on the way to the problem would crowd out the problem itself, so this skips past them,
    /// but always keeps the second and a half before the anchor.
    static func firstSettled(changes: [Int], times: [Double], anchor: Double) -> Int {
        let isBig = { (index: Int) in changes[index] > thumbnailWidth * thumbnailHeight / 5 }
        guard let last = changes.indices.last(where: { times[$0] < anchor - 1.5 && isBig($0) }) else { return 0 }
        // Scrolling slows to a stop, so give it a moment longer.
        return changes.indices.first { times[$0] >= times[last] + 0.3 && times[$0] < anchor - 1.5 } ?? last
    }

    /// Up to ten seconds, ending a little after the anchor.
    static func window(_ replay: Replay) -> ClosedRange<Double> {
        let end = min(anchor(replay) + (replay.problem == nil ? 2 : 5), replay.trimEnd)
        return max(replay.trimStart, end - maxSeconds)...max(replay.trimStart, end)
    }

    /// Chooses which frames to keep, given how much each differs from the one before.
    static func pick(changes: [Int], times: [Double]) -> [Int] {
        guard changes.count > maxFrames else { return Array(changes.indices) }
        var chosen: Set<Int> = [0, changes.count - 1]
        for index in changes.indices.dropFirst().sorted(by: { changes[$0] > changes[$1] }) where changes[index] > 0 {
            let pair: Set<Int> = [index - 1, index]
            if chosen.union(pair).count > maxFrames - 2 { break }
            chosen.formUnion(pair)
        }
        // Spend what's left on the longest gaps.
        while chosen.count < maxFrames {
            let sorted = chosen.sorted()
            let gaps = zip(sorted, sorted.dropFirst()).filter { $1 - $0 > 1 }
            guard let gap = gaps.max(by: { times[$0.1] - times[$0.0] < times[$1.1] - times[$1.0] }) else { break }
            let middle = (times[gap.0] + times[gap.1]) / 2
            chosen.insert((gap.0 + 1..<gap.1).min { abs(times[$0] - middle) < abs(times[$1] - middle) }!)
        }
        return chosen.sorted()
    }

    /// A small grey copy, enough to tell how much of the page changed.
    private static func thumbnail(_ url: URL) -> [UInt8]? {
        guard let image = load(url, maxPixels: thumbnailWidth) else { return nil }
        let width = thumbnailWidth, height = thumbnailHeight
        var pixels = [UInt8](repeating: 0, count: width * height)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return isDrawn ? pixels : nil
    }

    private static func load(_ url: URL, maxPixels: Int) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            ] as CFDictionary)
        }
    }

    /// Draws the frames in one image, left to right and top to bottom, each labelled with its time.
    func write(to output: URL, source: URL, label: (FrameRef) -> String) -> Bool {
        let images = frames.compactMap { frame in
            Self.load(source.appendingPathComponent(frame.file), maxPixels: 1200).map { (frame, $0) }
        }
        guard images.count > 1 else { return false }
        let columns = min(Self.columns, images.count), rows = (images.count + columns - 1) / columns
        let gap = 10, bar = 30, cellWidth = 640
        let cellHeight = Int((images.map { Double($0.1.height) / Double($0.1.width) }.max()! * Double(cellWidth)).rounded())
        let width = columns * (cellWidth + gap) + gap, height = rows * (cellHeight + bar + gap) + gap
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        context.setFillColor(CGColor(gray: 0.12, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        for (index, (frame, image)) in images.enumerated() {
            let x = gap + index % columns * (cellWidth + gap)
            let top = height - gap - index / columns * (cellHeight + bar + gap)
            let text = CTLineCreateWithAttributedString(NSAttributedString(string: "\(index + 1)   \(label(frame))", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateUIFontForLanguage(.system, 20, nil)!,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
            ]))
            context.textPosition = CGPoint(x: x + 4, y: top - bar + 9)
            CTLineDraw(text, context)
            let scale = min(Double(cellWidth) / Double(image.width), Double(cellHeight) / Double(image.height))
            let w = Double(image.width) * scale, h = Double(image.height) * scale
            context.draw(image, in: CGRect(x: Double(x), y: Double(top - bar) - h, width: w, height: h))
        }
        guard let sheet = context.makeImage(),
              let file = CGImageDestinationCreateWithURL(output as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(file, sheet, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(file)
    }
}
