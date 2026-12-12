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
                Text("Keep the things\nyou copy close.")
                    .font(.system(size: 23, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Label("Stays on your Mac", systemImage: "lock.shield")
                    .foregroundStyle(Color.cove).font(.callout.weight(.medium))
            }.frame(width: 220, alignment: .leading).padding(.vertical, 24)
            VStack(alignment: .leading, spacing: 17) {
                Text("Your clipboard history").font(.title2.bold())
                tip("1", "Copy as usual with ⌘C.", "Capture starts once you choose Start.")
                tip("2", "Bring up history with \(model.shortcutLabel).", "Or click the stacked squares in your menu bar.")
                tip("3", "Pick a clip and press Return.", "Paste with ⌘V. Direct paste is optional in Settings.")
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
                IconAction(symbol: "chevron.left", hint: "Back   Esc") { model.escape() }
                Text("Settings").font(.system(size: 18, weight: .semibold))
                Spacer()
                Button("Keyboard shortcuts") { model.showKeyboardHelp = true }.buttonStyle(.link)
                Divider().frame(height: 17).padding(.horizontal, 6)
                Button("Quit CopyCove") { NSApp.terminate(nil) }.buttonStyle(.plain)
            }.padding(.horizontal, 18).frame(height: 55)
            Divider()
            ScrollView {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 16) {
                        general
                        exceptions
                    }.frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 16) {
                        history
                        deletion
                    }.frame(maxWidth: .infinity)
                }.padding(20)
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
                Text("⇧⌘V").tag(false)
                Text("⌃⌥V").tag(true)
            }.pickerStyle(.segmented).frame(maxWidth: .infinity)
            if !model.shortcutAvailable {
                Text("Shortcut in use. Try the other one.").foregroundStyle(.orange)
            }
            Divider()
            Toggle("Launch at login", isOn: Binding(get: { model.loginEnabled }, set: { model.changeLogin($0) }))
            Toggle("Paste directly on Return", isOn: Binding(get: { model.directPaste }, set: {
                if $0 { model.requestPaste() } else { model.directPaste = false }
            }))
            if model.directPaste && !model.canPaste {
                Button("Request Accessibility access") { model.requestPaste() }
            }
            note("Direct paste sends ⌘V to the previous app. It needs Accessibility access. Copy-only mode works without it.")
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
                    .disabled(!model.history.items.contains { !$0.pinned })
                Button("Clear all…", role: .destructive) { model.confirmation = .all }
                    .disabled(model.history.items.isEmpty)
            }.disabled(model.loading || model.deleting)
            note("Clearing history leaves the current Mac clipboard and original files alone.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
    }

    private func card<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title).font(.headline)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(15)
            .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.08)))
    }
}

@MainActor
struct DialogView: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let action = model.confirmation {
                Text(action == .disableStorage ? "Remove saved history?" : "Clear history?")
                    .font(.title2.bold())
                Text(description(for: action)).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Cancel") { model.escape() }
                    Button(action == .disableStorage ? "Remove saved history" : "Clear", role: .destructive) {
                        model.confirm()
                    }
                }
            } else {
                Text("Keyboard shortcuts").font(.title2.bold())
                shortcut(model.shortcutLabel, "Open or close history")
                shortcut("↑ ↓", "Move between clips")
                shortcut("Tab", "Next filter")
                shortcut("↩", model.usePaste ? "Paste selection" : "Copy selection, then paste with ⌘V")
                shortcut("⌘1–9", "\(model.actionLabel) a numbered result")
                shortcut("⇧↩", "Combine text or links in selection order")
                shortcut("⌘↩", "Copy without direct paste")
                shortcut("⌘P", "Pin or unpin")
                shortcut("⌘⌫", "Delete from history")
                shortcut("⌘,", "Open settings")
                HStack { Spacer(); Button("Done") { model.escape() } }
            }
        }
        .padding(22).frame(width: 403)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
        .shadow(color: .black.opacity(0.22), radius: 20, y: 5)
    }

    private func shortcut(_ keys: String, _ label: String) -> some View {
        HStack { Text(label); Spacer(); Keycap(keys) }
    }

    private func description(for action: LibraryModel.Confirmation) -> String {
        switch action {
        case .all: return "All clips, including pins, will be deleted from history. This cannot be undone."
        case .unpinned: return "Only your pinned clips will remain. This cannot be undone."
        case .disableStorage: return "This deletes the saved history on disk, including any locked clips. Clips already in memory stay available until you quit."
        }
    }
}
