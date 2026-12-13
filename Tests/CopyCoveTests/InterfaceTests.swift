#if DEBUG
import AppKit
import SwiftUI
import XCTest
@testable import CopyCove

/// Render only our own offscreen view with made-up data. No screen capture,
/// general clipboard reads, Accessibility grants or login items are needed.
final class InterfaceTests: XCTestCase {
    @MainActor
    func testPickerRendersInBothAppearances() throws {
        guard ProcessInfo.processInfo.environment["COPYCOVE_RENDER_FIXTURES"] == "1" else {
            throw XCTSkip("Set COPYCOVE_RENDER_FIXTURES=1 to render sample windows on a Mac.")
        }
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/previews", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let now = Date()
        var note = Clip(kind: .text,
                        text: "Saturday in San Francisco\n\n9:00   Ferry Building farmers market\n11:30   Walk to Pier 39\n13:00   Lunch in North Beach\n16:00   Coffee at the park",
                        source: "Notes", date: now.addingTimeInterval(-60))
        note.pinned = true
        let clips = [
            note,
            Clip(kind: .link, text: "https://www.ferrybuildingmarketplace.com", source: "Safari",
                 date: now.addingTimeInterval(-240)),
            Clip(kind: .files, paths: ["/Example/Weekend itinerary.pdf"], source: "Finder",
                 date: now.addingTimeInterval(-780)),
            Clip(kind: .text, text: "Meet at the clock tower by 9.", source: "Messages",
                 date: now.addingTimeInterval(-1080)),
            Clip(kind: .text, text: "Bring the camera and an extra battery", source: "Reminders",
                 date: now.addingTimeInterval(-1860)),
            Clip(kind: .link, text: "https://www.sftravel.com", source: "Safari",
                 date: now.addingTimeInterval(-3600))
        ]
        let model = LibraryModel()
        model.presentFixture(clips)
        XCTAssertEqual(model.current?.id, note.id)
        let examples: [(String, ColorScheme, LibraryModel.Page)] = [
            ("light", .light, .history), ("dark", .dark, .history),
            ("welcome", .light, .welcome), ("settings", .light, .settings),
            ("review", .light, .settings), ("confirm", .dark, .settings),
            ("shortcuts", .light, .history), ("batch", .light, .history),
            ("batch-dark", .dark, .history), ("mixed", .dark, .history),
            ("custom", .light, .history), ("queue", .light, .history)
        ]
        for (name, scheme, page) in examples {
            model.confirmation = nil
            model.selection = Selection()
            model.presentFixture(clips)
            model.showKeyboardHelp = name == "shortcuts"
            model.editingSeparator = name == "custom"
            if name == "queue" {
                model.presentFixture(clips, queued: Array(clips.prefix(4)))
            } else if name == "mixed" {
                [1, 2, 3].forEach { model.toggleBatch(clips[$0]) }
            } else if name.hasPrefix("batch") || name == "custom" {
                let stops = [
                    Clip(kind: .text, text: "North Beach", source: "Messages", date: now.addingTimeInterval(-60)),
                    clips[1],
                    Clip(kind: .text, text: "Pier 39", source: "Maps", date: now.addingTimeInterval(-480)),
                    clips[2],
                    Clip(kind: .text, text: "Ferry Building", source: "Notes", date: now.addingTimeInterval(-900)),
                    clips[3]
                ]
                model.presentFixture(stops)
                [4, 2, 0].forEach { model.toggleBatch(stops[$0]) }
                model.selection.separator = .comma
                XCTAssertEqual(model.selection.combined(in: stops)?.text, "Ferry Building, Pier 39, North Beach")
            }
            model.page = page
            if name == "review" || name == "confirm" {
                model.confirmation = .all
                if name == "confirm" { model.reviewDeletion() }
            }
            try render(CoveView(model: model)
                .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 19)),
                size: page.panelSize, scheme: scheme, output: output, name: name)
        }
        for (name, action, available) in [("indicator", "Copy", true), ("direct", "Paste", true),
                                          ("fallback", "Copy", false)] {
            let hud = QueueIndicatorView(remaining: 3, action: action, shortcutAvailable: available)
            try render(hud.background(Color(nsColor: .windowBackgroundColor), in: Capsule()),
                       size: hud.size, scheme: action == "Copy" ? .dark : .light, output: output, name: name)
        }
    }

    @MainActor
    private func render<Content: View>(_ content: Content, size: NSSize, scheme: ColorScheme,
                                       output: URL, name: String) throws {
        let frame = NSRect(origin: .zero, size: size)
        let window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let root = NSHostingView(rootView: content.environment(\.colorScheme, scheme))
        root.sizingOptions = []
        window.contentView = root
        window.setContentSize(frame.size)
        window.alphaValue = 0
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        let bitmap = try XCTUnwrap(root.bitmapImageRepForCachingDisplay(in: frame))
        root.cacheDisplay(in: frame, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        XCTAssertGreaterThan(png.count, frame.height > 100 ? 8000 : 1000)
        try png.write(to: output.appendingPathComponent("\(name).png"))
        window.orderOut(nil)
        window.close()
    }
}
#endif
