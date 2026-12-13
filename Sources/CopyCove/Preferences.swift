import AppKit
import SwiftUI

@MainActor
struct WelcomeView: View {
    @ObservedObject var model: LibraryModel
    @State private var save = true

    var body: some View {
        HStack(spacing: 30) {
            VStack(alignment: .leading, spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 88, height: 88).padding(.leading, -8)
                Text("CopyCove").font(.system(size: 32, weight: .bold, design: .rounded))
                Text("Copy a few things.\nPaste them in order.")
                    .font(.system(size: 22, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Label("History stays on this Mac", systemImage: "lock.shield")
                    .foregroundStyle(Color.cove).font(.callout.weight(.medium))
                Text("When you check for updates, CopyCove contacts GitHub without sending your clips.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(width: 220, alignment: .leading).padding(.vertical, 24)
            VStack(alignment: .leading, spacing: 14) {
                Text("Your first paste").font(.title2.bold())
                tip("1", "Copy with \(Keys.copy)", "Capture starts when you choose Start CopyCove.")
                tip("2", model.shortcutAvailable ? "Open history with \(model.shortcutLabel)" : "Open history from the menu bar",
                    model.shortcutAvailable ? "Type to search or use the Up and Down Arrow keys." :
                        "Click the stacked squares. Change the shortcut in Settings.")
                tip("3", "Press Return to copy, then \(Keys.paste) to paste", "Direct paste is optional in Settings.")
                tip("4", "Select several clips with \(Keys.toggleSelection)", "Join them or start a queue with \(Keys.queue).")
                Divider()
                Toggle("Remember clips after quitting", isOn: $save)
                    .toggleStyle(.switch).controlSize(.small).font(.body.weight(.medium))
                Text(save ? "Keep up to 200 recent clips for 7 days, encrypted with a key in Keychain. Pins last until removed." :
                        "History and pins stay in memory and disappear when you quit.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Unmarked secrets can be saved. Pause before copying sensitive data.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain)
                    Spacer()
                    Button("Start CopyCove") { model.welcome(save: save) }
                        .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                }
            }.padding(25).frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 15))
        }.padding(.leading, 39).padding(.trailing, 22).padding(.vertical, 16)
    }

    private func tip(_ number: String, _ title: String, _ subtitle: String) -> some View {
        HStack(spacing: 11) {
            Text(number).font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Color.cove).frame(width: 26, height: 26)
                .background(Color.cove.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor
struct SettingsView: View {
    @ObservedObject var model: LibraryModel
    @State private var apps: [AppChoice] = []

    private struct AppChoice: Identifiable {
        let id: String
        let name: String
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                IconAction(symbol: "chevron.left", hint: "Back   \(Keys.escape)") { model.escape() }
                Text("Settings").font(.system(size: 18, weight: .semibold))
                Spacer()
                Button { model.showKeyboardHelp = true } label: {
                    HStack { Text("Keyboard shortcuts"); Keycap(Keys.help) }
                }.buttonStyle(.plain).foregroundStyle(Color.cove)
                Divider().frame(height: 17).padding(.horizontal, 6)
                Button("Quit CopyCove") { NSApp.terminate(nil) }.buttonStyle(.plain)
            }.padding(.horizontal, 18).frame(height: 55)
            Divider()
            ScrollView {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        general
                        exceptions
                    }.frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 12) {
                        UpdateRow(updater: model.updater)
                        history
                        deletion
                    }.frame(maxWidth: .infinity)
                }.padding(.horizontal, 18).padding(.vertical, 12)
            }
        }
        .toggleStyle(.switch).controlSize(.small)
        .onAppear {
            model.refreshPermissions()
            let running = NSWorkspace.shared.runningApplications
            var known = Set<String>()
            apps = running.compactMap { app -> AppChoice? in
                guard app.activationPolicy == .regular, let id = app.bundleIdentifier,
                      let name = app.localizedName, known.insert(id).inserted else { return nil }
                return AppChoice(id: id, name: name)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private var general: some View {
        card("General") {
            Picker("Open history", selection: $model.alternate) {
                Text(Keys.openHistory).tag(false)
                Text(Keys.alternateHistory).tag(true)
            }.pickerStyle(.menu)
            if !model.shortcutAvailable {
                Text("Shortcut in use. Try the other one.").foregroundStyle(.orange)
            }
            Picker("Default separator", selection: $model.defaultSeparator) {
                ForEach(ClipSeparator.allCases.filter { $0 != .custom }, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            Divider()
            Toggle("Launch at login", isOn: Binding(get: { model.loginEnabled }, set: { model.changeLogin($0) }))
            Toggle("Show floating queue indicator", isOn: $model.showQueueIndicator)
            Toggle("Paste directly", isOn: Binding(get: { model.directPaste }, set: {
                if $0 { model.requestPaste() } else { model.directPaste = false }
            }))
            if model.directPaste && !model.canPaste {
                Button("Request Accessibility access") { model.requestPaste() }
            }
            note("Direct paste uses Accessibility to paste into the active app. Otherwise, press \(Keys.paste) after each copy.")
        }
    }

    private var exceptions: some View {
        card("Privacy") {
            Toggle("Pause capture", isOn: $model.paused)
            Menu {
                let available = apps.filter { !model.excluded.contains($0.id) }
                if available.isEmpty { Text("No other apps available") }
                ForEach(available) { app in
                    Button(app.name) { model.excluded.append(app.id) }
                }
            } label: {
                Label("Exclude a running app", systemImage: "plus")
            }
            ForEach(model.excluded, id: \.self) { id in
                HStack {
                    Text(apps.first(where: { $0.id == id })?.name ?? id).lineLimit(1).help(id)
                    Spacer()
                    IconAction(symbol: "minus.circle", hint: "Remove exclusion") {
                        model.excluded.removeAll { $0 == id }
                    }
                }
            }
            note("CopyCove skips common password managers and clips marked private. Detection can miss secrets. Pause before copying anything sensitive.")
        }
    }

    private var history: some View {
        card("History") {
            Toggle("Keep encrypted history on disk", isOn: Binding(get: { model.persist }, set: {
                if $0 { model.enableStorage() } else { model.confirmation = .disableStorage }
            })).disabled(model.loading || model.deleting)
            if let error = model.storageError {
                Text(error).font(.callout).foregroundStyle(.orange)
            } else {
                note(model.persist ? "Your encryption key stays in the login Keychain." :
                     "Clips and pins disappear when you quit.")
            }
            Divider()
            Picker("Recent clips", selection: $model.limit) {
                ForEach([50, 200, 500, 1000], id: \.self) { Text(String($0)).tag($0) }
            }
            Picker("Keep for", selection: $model.days) {
                Text("1 day").tag(1)
                Text("7 days").tag(7)
                Text("30 days").tag(30)
                Text("No time limit").tag(0)
            }
            note("Lower limits remove older clips immediately. Pins skip expiry. History holds up to 50 MiB, including 25 MiB for up to 25 pins.")
        }
    }

    private var deletion: some View {
        card("Clear history") {
            HStack {
                Button("Clear unpinned…") { model.confirmation = .unpinned }
                    .disabled(!model.canClearUnpinned)
                Button("Clear all…", role: .destructive) { model.confirmation = .all }
                    .disabled(!model.canClearAll)
            }.disabled(model.loading || model.deleting)
            note("Both options ask twice. The Mac clipboard and original files stay unchanged.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
    }

    private func card<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.headline)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(13)
            .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.08)))
    }
}

@MainActor
struct DialogView: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        Group {
            if let action = model.confirmation {
                DeletionPrompt(model: model, action: action)
                    .padding(22).frame(maxWidth: 440)
            } else {
                guide
            }
        }
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
        .shadow(color: .black.opacity(0.22), radius: 20, y: 5)
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Keyboard shortcuts").font(.title2.bold())
                Keycap(Keys.help)
                Spacer()
                Button("Done") { model.escape() }.keyboardShortcut(.defaultAction)
            }
            Divider()
            ScrollView {
                HStack(alignment: .top, spacing: 16) {
                    navigation
                    Divider()
                    multiPaste
                }
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: 698, maxHeight: 422)
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 4) {
            heading("Find a clip", icon: "magnifyingglass")
            shortcut(model.shortcutAvailable ? model.shortcutLabel : "Menu bar", "Open or close history")
            shortcut(Keys.search, "Focus search")
            shortcut(Keys.move, "Move between clips")
            shortcut(Keys.filter, "Next or previous filter")
            shortcut(Keys.numbered, "\(model.actionLabel) by number")
            shortcut(Keys.use, "\(model.actionLabel) selection")
            shortcut(Keys.copyOnly, "Always copy")
            heading("Manage history", icon: "tray").padding(.top, 6)
            shortcut(Keys.pin, "Pin or unpin")
            shortcut(Keys.delete, "Delete if search is empty")
            shortcut(Keys.pause, model.paused ? "Resume capture" : "Pause capture")
            shortcut(Keys.settings, "Open settings")
            shortcut(Keys.escape, "Go back or close")
            shortcut(Keys.quit, "Quit CopyCove")
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var multiPaste: some View {
        VStack(alignment: .leading, spacing: 4) {
            heading("Select and combine", icon: "square.stack")
            shortcut(Keys.toggleSelection, "Toggle and advance")
            shortcut(Keys.selectNumbered, "Toggle by number")
            shortcut("Command + Click", "Toggle with mouse")
            shortcut(Keys.reorder, "Reorder with arrows")
            shortcut(Keys.undoSelection, "Remove last pick")
            shortcut(Keys.reverse, "Reverse order")
            shortcut(Keys.separator, "Cycle separators")
            shortcut(Keys.customSeparator, "Custom separator")
            heading("One at a time", icon: "list.number").padding(.top, 6)
            shortcut(Keys.queue, "Start with selected clips")
            if !model.queue.isEmpty && !model.queueShortcutAvailable {
                shortcut(Keys.queue, "\(model.nextActionLabel) next in the picker")
            } else {
                shortcut(Keys.next, "\(model.nextActionLabel) next while queued")
            }
            shortcut(Keys.cancelQueue, "Cancel queue in picker")
            Text(model.usePaste ? "Move to the next field before advancing." :
                 "Press \(Keys.paste) after each copy, including the first.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.cove)
            .padding(.bottom, 2).accessibilityAddTraits(.isHeader)
    }

    private func shortcut(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 4) { Text(label); Spacer(minLength: 0); Keycap(keys) }
            .accessibilityElement(children: .combine)
    }
}

@MainActor
private struct DeletionPrompt: View {
    @ObservedObject var model: LibraryModel
    let action: LibraryModel.Confirmation
    @State private var acknowledged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(model.finalConfirmation ? "Step 2 of 2" : "Step 1 of 2",
                  systemImage: model.finalConfirmation ? "exclamationmark.triangle" : "trash")
                .font(.callout.bold())
                .foregroundStyle(model.finalConfirmation ? Color.red : Color.cove)
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(scope).fixedSize(horizontal: false, vertical: true)
            if model.finalConfirmation {
                // A second click in the Continue button's location cannot delete anything.
                Toggle("I understand that CopyCove cannot undo this.", isOn: $acknowledged)
                    .toggleStyle(.checkbox)
            } else {
                Text("This leaves the Mac clipboard, original files and backups unchanged.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { model.escape() }.keyboardShortcut(.defaultAction)
                if model.finalConfirmation {
                    Button(destructiveLabel, role: .destructive) {
                        guard acknowledged else { return }
                        model.confirm()
                    }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .disabled(!acknowledged || model.loading || model.deleting)
                } else {
                    Button("Continue…") { model.reviewDeletion() }
                        .disabled(model.loading || model.deleting)
                }
            }
        }
    }

    private var title: String {
        switch action {
        case .all: return model.finalConfirmation ? "Permanently delete all history?" : "Clear all history?"
        case .unpinned: return model.finalConfirmation ? "Permanently delete unpinned clips?" : "Clear unpinned clips?"
        case .disableStorage: return model.finalConfirmation ? "Permanently delete saved history?" : "Turn off saved history?"
        }
    }

    private var scope: String {
        switch action {
        case .all:
            return "CopyCove will delete every clip in memory and on disk, including pins and locked history. Any active queue will end."
        case .unpinned:
            return "CopyCove will delete all unpinned clips. Your pins will stay. A queue containing a deleted clip will end."
        case .disableStorage:
            return "CopyCove will turn off saving and delete its history on disk, including saved pins and locked clips. Clips already in memory can still be used until you quit."
        }
    }

    private var destructiveLabel: String {
        switch action {
        case .all: return "Delete all history"
        case .unpinned: return "Delete unpinned clips"
        case .disableStorage: return "Delete saved history"
        }
    }
}
