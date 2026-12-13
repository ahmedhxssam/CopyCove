import AppKit
import SwiftUI

/// This overlay receives only queue metadata. It never reads a clip or asks
/// for focus, including while the user tabs between fields in another app.
@MainActor
struct QueueIndicatorView: View {
    let remaining: Int
    let action: String
    let shortcutAvailable: Bool

    var size: NSSize {
        let extra: CGFloat = remaining >= 1_000 ? 28 : remaining >= 100 ? 14 : 0
        return NSSize(width: (action == "Copy" ? 462 : 310) + extra, height: 44)
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "square.stack.fill")
                .foregroundStyle(Color.cove)
            Text("\(remaining) left")
                .fontWeight(.semibold).monospacedDigit()
            Spacer(minLength: 1)
            Divider().frame(height: 16)
            Spacer(minLength: 1)
            Text(shortcutAvailable ? "\(action) next" : "In history")
            Keycap(Keys.advance(available: shortcutAvailable))
            if action == "Copy" {
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                Text("Paste")
                Keycap(Keys.paste)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, 15)
        .frame(width: size.width, height: size.height)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.13)))
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }
}

@MainActor
final class QueueIndicator {
    private final class OverlayPanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private lazy var panel: NSPanel = {
        let panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return panel
    }()

    private var host: NSHostingView<QueueIndicatorView>?

    func update(remaining: Int, action: String, shortcutAvailable: Bool, visible: Bool) {
        guard visible, remaining > 0,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { hide(); return }

        let content = QueueIndicatorView(remaining: remaining, action: action, shortcutAvailable: shortcutAvailable)
        let bounds = screen.visibleFrame
        let size = content.size
        let origin = NSPoint(x: (bounds.midX - size.width / 2).rounded(), y: bounds.minY + 18)
        if let host {
            host.rootView = content
        } else {
            let root = NSHostingView(rootView: content)
            root.sizingOptions = []
            panel.contentView = root
            host = root
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() {
        if host != nil && panel.isVisible { panel.orderOut(nil) }
    }
}
