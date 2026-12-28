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

struct EventRow: View {
    let event: ReplayEvent
    let time: String
    var isDimmed = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(time).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Image(systemName: event.kind.symbol)
                .font(.caption).foregroundStyle(event.tint).frame(width: 18)
                .accessibilityLabel(event.kind.label)
            Text(event.title)
                .font(event.kind == .action || event.kind == .navigation ? .callout : .callout.monospaced())
                .foregroundStyle(event.level == .error ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                .lineLimit(2)
            Spacer(minLength: 8)
            if let status = event.status {
                Text(verbatim: "\(status)").font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(event.tint)
            }
            if let duration = event.duration {
                Text("\(Int(duration * 1000)) ms").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .opacity(isDimmed ? 0.35 : 1)
    }
}

/// The frame of a saved replay showing at a moment, decoded once and cached.
struct FrameImage: View {
    let replay: Replay
    let offset: Double
    @MainActor private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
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
        let key = url.path as NSString
        if let cached = Self.cache.object(forKey: key) { return cached }
        guard let image = NSImage(contentsOf: url) else { return nil }
        Self.cache.setObject(image, forKey: key)
        return image
    }
}
