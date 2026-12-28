import AppKit
import SwiftUI

/// A small message in the corner of the screen that never takes focus from the app you're in.
@MainActor
final class SavedNotice {
    private var panel: NSPanel?
    private var dismissal: Task<Void, Never>?

    func show(_ title: String, detail: String, image: NSImage? = nil, symbol: String, onOpen: @escaping () -> Void) {
        close(animated: false)
        let view = NoticeView(title: title, detail: detail, image: image, symbol: symbol) { [weak self] in
            self?.close(animated: false)
            onOpen()
        } onHover: { [weak self] isOver in
            if isOver { self?.dismissal?.cancel() } else { self?.scheduleDismissal() }
        }
        let host = ClickThroughHostingView(rootView: view)
        let size = host.fittingSize
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // The screen with the pointer is the one being used.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(CGPoint(x: area.maxX - size.width - 4, y: area.maxY - size.height - 4))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        self.panel = panel
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "\(title). \(detail)", .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
        scheduleDismissal()
    }

    private func scheduleDismissal() {
        dismissal?.cancel()
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self?.close(animated: true) }
        }
    }

    private func close(animated: Bool) {
        dismissal?.cancel()
        guard let panel else { return }
        self.panel = nil
        guard animated else { panel.close(); return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel.animator().alphaValue = 0 }) {
            MainActor.assumeIsolated { panel.close() }
        }
    }
}

/// Lets the first click work while another app is active.
private final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct NoticeView: View {
    let title: String
    let detail: String
    let image: NSImage?
    let symbol: String
    let onOpen: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 64, height: 44).clipShape(.rect(cornerRadius: 7))
                } else {
                    Image(systemName: symbol).font(.title2).foregroundStyle(.secondary).frame(width: 40, height: 44)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(width: 320)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .onHover(perform: onHover)
        .padding(12)
    }
}
