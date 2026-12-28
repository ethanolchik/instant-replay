import ReplayCore
import SwiftUI

extension EventKind {
    var label: String {
        switch self {
        case .action: "Clicks"
        case .navigation: "Pages"
        case .request: "Network"
        case .console: "Console"
        case .server: "Server"
        }
    }
    var symbol: String {
        switch self {
        case .action: "cursorarrow.click"
        case .navigation: "globe"
        case .request: "arrow.up.arrow.down"
        case .console: "chevron.left.forwardslash.chevron.right"
        case .server: "terminal"
        }
    }
    var tint: Color {
        switch self {
        case .action: .blue
        case .navigation: .teal
        case .request: .purple
        case .console: .gray
        case .server: .green
        }
    }
}

extension ReplayEvent {
    var tint: Color { level == .error ? .red : level == .warning ? .orange : kind.tint }
}

enum EventFilter: Hashable {
    case all, errors, kind(EventKind)

    static let options: [EventFilter] = [.all, .errors] + EventKind.allCases.map(EventFilter.kind)
    var label: String {
        switch self {
        case .all: "All Events"
        case .errors: "Errors"
        case .kind(let kind): kind.label
        }
    }
    func includes(_ event: ReplayEvent) -> Bool {
        switch self {
        case .all: true
        case .errors: event.level == .error
        case .kind(let kind): event.kind == kind
        }
    }
}

struct FilterMenu: View {
    @Binding var filter: EventFilter
    var body: some View {
        Picker("Show", selection: $filter) {
            ForEach(EventFilter.options, id: \.self) { Text($0.label).tag($0) }
        }
        .labelsHidden().fixedSize()
    }
}

/// A small tinted tile that says what kind of event this is.
struct EventIcon: View {
    let event: ReplayEvent

    var body: some View {
        Image(systemName: event.level == .error && event.kind != .request ? "exclamationmark" : event.kind.symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(event.tint)
            .frame(width: 22, height: 22)
            .background(event.tint.opacity(0.16), in: .rect(cornerRadius: 6))
            .accessibilityLabel(event.kind.label)
    }
}

struct EventRow: View {
    let event: ReplayEvent
    /// Nil when it would repeat the row above.
    let time: String?
    var isDimmed = false

    /// Things the user did or that went wrong stand out. Routine log lines stay quiet.
    private var isQuiet: Bool { event.level == .info && (event.kind == .server || event.kind == .console) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(time ?? "").font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                .frame(width: 52, alignment: .trailing).padding(.top, 4)
            EventIcon(event: event)
            Text(event.title)
                .font(event.kind == .action || event.kind == .navigation
                      ? .callout.weight(.medium) : .system(size: 11.5, design: .monospaced))
                .foregroundStyle(event.level == .error ? AnyShapeStyle(.red) : isQuiet ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .lineLimit(2)
                .padding(.top, 3)
            Spacer(minLength: 4)
            if event.status != nil || event.duration != nil {
                HStack(spacing: 6) {
                    if let duration = event.duration {
                        Text("\(Int(duration * 1000)) ms").foregroundStyle(.tertiary)
                    }
                    if let status = event.status {
                        Text(verbatim: "\(status)").fontWeight(.semibold).foregroundStyle(event.level == .error ? .red : .secondary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background((event.level == .error ? Color.red : .secondary).opacity(0.14), in: .capsule)
                    }
                }
                .font(.caption.monospacedDigit()).padding(.top, 3)
            }
        }
        .padding(.vertical, 2)
        .opacity(isDimmed ? 0.35 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// Pairs each event with its time, leaving out times that repeat the row above.
func timed(_ events: [ReplayEvent], _ format: (ReplayEvent) -> String) -> [(event: ReplayEvent, time: String?)] {
    var previous: String?
    return events.map { event in
        let time = format(event)
        defer { previous = time }
        return (event, time == previous ? nil : time)
    }
}

/// The frame of a saved replay showing at a moment, decoded once and cached.
struct FrameImage: View {
    let replay: Replay
    let offset: Double
    /// Decodes a small version, for thumbnails.
    var maxPixels: Int?
    @MainActor private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 300
        return cache
    }()

    var body: some View {
        if let image = image { Image(nsImage: image).resizable() } else {
            Image(systemName: "terminal").foregroundStyle(.secondary)
        }
    }

    private var image: NSImage? {
        guard let frame = replay.frame(at: offset) else { return nil }
        let url = ReplayStore.folder(for: replay.id).appendingPathComponent(frame.file)
        let key = "\(url.path)@\(maxPixels ?? 0)" as NSString
        if let cached = Self.cache.object(forKey: key) { return cached }
        let decoded: NSImage? = if let maxPixels {
            CGImageSourceCreateWithURL(url as CFURL, nil).flatMap {
                CGImageSourceCreateThumbnailAtIndex($0, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                ] as CFDictionary)
            }.map { NSImage(cgImage: $0, size: .zero) }
        } else { NSImage(contentsOf: url) }
        guard let image = decoded else { return nil }
        Self.cache.setObject(image, forKey: key)
        return image
    }
}
