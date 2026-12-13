import AppKit
import ApplicationServices
import SwiftUI

@main
struct CopyCoveApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        if let id = Bundle.main.bundleIdentifier,
           let existing = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }) {
            let args = ProcessInfo.processInfo.arguments
            if let flag = args.firstIndex(of: "--after-update"), args.indices.contains(flag + 1),
               args[flag + 1] == String(existing.processIdentifier) {
                let limit = Date().addingTimeInterval(3)
                while !existing.isTerminated && Date() < limit {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                }
            }
            if !existing.isTerminated {
                _ = existing.activate(options: [])
                return
            }
        }
        let delegate = CoveDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class CoveDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = LibraryModel()
    private let indicator = QueueIndicator()
    private let panel = CovePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
    private var item: NSStatusItem!
    private var target: NSRunningApplication?
    private var outsideClick: Any?
    private var keys: Any?
    private var openingMenu = false
    private var generation = 0
    private var sendingPaste = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(statusClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        panel.delegate = self
        panel.title = "CopyCove"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.animationBehavior = .none
        let root = NSHostingView(rootView: CoveView(model: model))
        root.sizingOptions = []
        panel.contentView = root
        model.pageChanged = { [weak self] page in self?.resizePanel(for: page) }
        model.updater.canRestart = { [weak self] in
            guard let model = self?.model else { return false }
            return !model.loading && !model.deleting && model.storageError == nil && model.confirmation == nil
        }
        model.statusChanged = { [weak self] in self?.updateStatus() }
        model.shortcut.onPress = { [weak self] in self?.toggle() }
        model.queueShortcut.onPress = { [weak self] in self?.nextClip() }
        model.dismiss = { [weak self] in self?.hide() }
        model.didCopy = { [weak self] paste in self?.finish(paste: paste) }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel, self.panel.isKeyWindow else { return event }
            return self.handle(event) ? nil : event
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screenSleeping(_:)),
            name: NSWorkspace.screensDidSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screenSleeping(_:)),
            name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        model.launch()
        updateStatus()
        if model.firstRun || !model.shortcutAvailable { openPanel() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !panel.isVisible { openPanel() }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        hide()
        if let keys { NSEvent.removeMonitor(keys) }
        model.shutdown { [weak self] in
            self?.model.updater.finishShutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc private func screenSleeping(_ note: Notification) {
        model.cancelQueue()
        hide()
    }

    @objc private func nextClip() {
        guard !sendingPaste, !model.queue.isEmpty else { return }
        if !panel.isVisible {
            target = NSWorkspace.shared.frontmostApplication
            model.refreshPermissions()
        } else if model.page != .history || !model.selection.batch.isEmpty {
            NSSound.beep()
            return
        }
        if !model.useNext() { NSSound.beep() }
    }

    private func refreshIndicator() {
        indicator.update(remaining: model.queue.count, action: model.nextActionLabel,
                         shortcutAvailable: model.queueShortcutAvailable,
                         visible: model.showQueueIndicator && !panel.isVisible)
    }

    private func updateStatus() {
        refreshIndicator()
        let queued = !model.queue.isEmpty
        item.length = queued ? NSStatusItem.variableLength : NSStatusItem.squareLength
        item.button?.title = queued ? " \(model.queue.count)" : ""
        item.button?.imagePosition = queued ? .imageLeading : .imageOnly
        let symbol = model.storageError != nil ? "exclamationmark.triangle" :
            (model.paused ? "pause.circle" : queued ? "square.stack" : "square.on.square")
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: "CopyCove")
        icon?.isTemplate = true
        item.button?.image = icon
        let state = model.paused ? "Paused" : (model.shortcutAvailable ? model.shortcutLabel : "Shortcut in use")
        let next = model.queueShortcutAvailable ? Keys.next : "Open picker and press \(Keys.queue)"
        let detail = queued ? "\(model.queue.count) remaining · \(model.nextActionLabel) next · \(next)" : state
        item.button?.toolTip = "CopyCove · \(detail)\nRight-click for options"
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else {
            toggle(fromMenuBar: true)
            return
        }
        hide()
        let menu = NSMenu()
        func add(_ name: String, _ selector: Selector) {
            menu.addItem(withTitle: name, action: selector, keyEquivalent: "").target = self
        }
        add("Open CopyCove", #selector(openFromMenu))
        if !model.firstRun {
            if !model.queue.isEmpty {
                let hint = model.queueShortcutAvailable ? "   \(Keys.next)" : ""
                add("\(model.nextActionLabel) Next (\(model.queue.count) left)\(hint)", #selector(nextClip))
                add("Cancel Queue", #selector(cancelQueue))
                menu.addItem(.separator())
            }
            add(model.paused ? "Resume Capture" : "Pause Capture", #selector(togglePause))
            add("Settings…", #selector(openSettings))
            add("Check for Updates…", #selector(checkForUpdates))
        }
        menu.addItem(.separator())
        add("Quit CopyCove", #selector(quit))
        openingMenu = true
        item.menu = menu
        sender.performClick(nil)
        item.menu = nil
        openingMenu = false
    }

    @objc private func openFromMenu() { openPanel(nearIcon: true) }
    @objc private func openSettings() { openPanel(nearIcon: true, page: .settings) }
    @objc private func checkForUpdates() {
        openSettings()
        model.updater.check()
    }
    @objc private func cancelQueue() { model.cancelQueue() }
    @objc private func togglePause() { model.paused.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func toggle(fromMenuBar: Bool = false) {
        if panel.isVisible { hide() } else { openPanel(nearIcon: fromMenuBar) }
    }

    /// Grow for Settings and onboarding, preserving the picker's center where possible.
    private func resizePanel(for page: LibraryModel.Page) {
        guard panel.isVisible, let bounds = panel.screen?.visibleFrame.insetBy(dx: 12, dy: 12) else { return }
        let width = min(page.panelSize.width, bounds.width)
        let height = min(page.panelSize.height, bounds.height)
        let x = min(max(bounds.minX, panel.frame.midX - width / 2), bounds.maxX - width)
        let y = min(max(bounds.minY, panel.frame.midY - height / 2), bounds.maxY - height)
        panel.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: width, height: height), display: true)
    }

    private func openPanel(nearIcon: Bool = false, page: LibraryModel.Page = .history) {
        generation += 1
        target = NSWorkspace.shared.frontmostApplication
        model.show(page)
        let pointer = NSEvent.mouseLocation
        let anchor = nearIcon ? item.button?.window?.frame : nil
        let point = anchor.map { NSPoint(x: $0.midX, y: $0.midY) } ?? pointer
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main
        guard let bounds = screen?.visibleFrame.insetBy(dx: 12, dy: 12) else { return }
        let width = min(model.page.panelSize.width, bounds.width)
        let height = min(model.page.panelSize.height, bounds.height)
        indicator.hide()
        let x = min(max(bounds.minX, (anchor?.midX ?? bounds.midX) - width / 2), bounds.maxX - width)
        let y = nearIcon ? bounds.maxY - height : bounds.minY + (bounds.height - height) * 0.6
        panel.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: width, height: height), display: true)
        panel.makeKeyAndOrderFront(nil)
        if outsideClick == nil {
            outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
                [weak self] _ in self?.hide()
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        // Give local pop-up menus and child panels time to take focus.
        DispatchQueue.main.async { [weak self] in
            guard let self, panel.isVisible, !panel.isKeyWindow, !openingMenu,
                  panel.attachedSheet == nil && NSApp.keyWindow == nil else { return }
            hide()
        }
    }

    private func hide() {
        generation += 1
        if let outsideClick { NSEvent.removeMonitor(outsideClick); self.outsideClick = nil }
        if panel.isVisible { panel.orderOut(nil) }
        target = nil
        model.didHide()
        refreshIndicator()
    }

    private func finish(paste: Bool) {
        let destination = target
        let change = model.monitor.lastChange
        hide()
        let token = generation
        // The nonactivating panel leaves the destination app in front. Never
        // redirect a paste across an app switch or a newer clipboard change.
        guard paste, let destination, destination != NSRunningApplication.current else {
            flashCopied()
            return
        }
        sendingPaste = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
            self?.sendingPaste = false
            guard let self, token == generation, !destination.isTerminated,
                  destination == NSWorkspace.shared.frontmostApplication,
                  AXIsProcessTrusted(),
                  let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false),
                  NSPasteboard.general.changeCount == change else {
                self?.flashCopied()
                return
            }
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.postToPid(destination.processIdentifier)
            up.postToPid(destination.processIdentifier)
        }
    }

    private func flashCopied() {
        item.button?.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Copied")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.updateStatus() }
    }

    private func editText(_ key: String) -> Bool {
        guard let editor = panel.firstResponder as? NSTextView else { return false }
        switch key {
        case "a": editor.selectAll(nil)
        case "c": editor.copy(nil)
        case "x": editor.cut(nil)
        case "v": editor.pasteAsPlainText(nil)
        case "z": editor.undoManager?.undo()
        default: return false
        }
        return true
    }

    private func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let code = event.keyCode
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        if code == 53 { model.escape(); return true }
        if model.confirmation != nil && (code == 36 || code == 76) {
            if !event.isARepeat { model.escape() }
            return true
        }
        if modifiers == .command && key == "q" { quit(); return true }
        if model.editingSeparator {
            return modifiers == .command && editText(key)
        }
        if modifiers == .command && key == "/" && !model.firstRun && model.confirmation == nil {
            if !event.isARepeat { model.showKeyboardHelp.toggle() }
            return true
        }
        if model.confirmation != nil || model.showKeyboardHelp { return false }
        guard !model.firstRun else { return false }
        if modifiers == .command && key == "," { model.page = .settings; return true }
        guard model.page == .history else { return false }
        if modifiers == [.command, .shift] {
            if key == "p" {
                if !event.isARepeat { model.paused.toggle() }
                return true
            }
            if key == "j", !model.selection.batch.isEmpty, BatchFormat(model.selectedClips) == .text {
                model.editingSeparator = true
                return true
            }
            if code == 51 && !model.selection.batch.isEmpty {
                if !event.isARepeat { model.selection.removeLast() }
                return true
            }
        }
        if modifiers == [.command, .option] {
            if let digit = Int(event.characters(byApplyingModifiers: []) ?? ""),
               (1...9).contains(digit), digit <= model.results.count {
                if !event.isARepeat { model.toggleBatch(model.results[digit - 1]) }
                return true
            }
            if code == 125 || code == 126, let id = model.selection.id, model.selection.batch.contains(id) {
                model.selection.moveInBatch(id, by: code == 125 ? 1 : -1)
                return true
            }
        }
        if modifiers == .command {
            switch key {
            case ".": model.cancelQueue()
            case "r": if !event.isARepeat { model.selection.reverseBatch() }
            case "j": model.cycleSeparator()
            case "p": if let selected = model.current { model.pin(selected) }
            case "f": model.focusToken += 1
            case "a", "c", "x", "v", "z": return editText(key)
            default:
                if code == 51 {
                    if !model.search.isEmpty { return false }
                    if let item = model.current, !model.searching, !event.isARepeat { model.remove(item) }
                } else if code == 36 || code == 76 {
                    model.choose(copyOnly: true)
                } else if let digit = Int(key), (1...9).contains(digit), digit <= model.results.count {
                    model.choose(model.results[digit - 1])
                } else { return false }
            }
            return true
        }
        if code == 36 || code == 76 {
            if event.isARepeat { return true }
            if modifiers == .shift, let selected = model.current {
                model.toggleBatch(selected, advance: true)
            } else if modifiers == .option {
                if model.selection.batch.isEmpty && !model.queue.isEmpty { nextClip() }
                else { model.startQueue() }
            } else if modifiers.isEmpty { model.choose() }
            return true
        }
        if modifiers.isEmpty && (code == 125 || code == 126) {
            model.selection.move(code == 125 ? 1 : -1, in: model.results)
            return true
        }
        if code == 48 && (modifiers.isEmpty || modifiers == .shift) {
            let list = Scope.allCases
            let i = list.firstIndex(of: model.scope) ?? 0
            model.scope = list[(i + (modifiers == .shift ? list.count - 1 : 1)) % list.count]
            return true
        }
        return false
    }
}

private final class CovePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
