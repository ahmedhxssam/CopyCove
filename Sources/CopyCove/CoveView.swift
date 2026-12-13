import AppKit
import SwiftUI
import ImageIO

/// SwiftUI's foreground material blurs the content of its own host window.
/// Here the picker floats above other apps, so let AppKit sample behind it.
private struct PickerBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .popover
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

extension Color {
    static let cove = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? NSColor(srgbRed: 0.34, green: 0.90, blue: 0.78, alpha: 1)
                    : NSColor(srgbRed: 0, green: 0.42, blue: 0.40, alpha: 1)
    })
    static let ink = Color(nsColor: .labelColor)
}

extension ClipKind {
    var icon: String {
        switch self {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        case .files: return "folder"
        }
    }

    var tint: Color {
        switch self {
        case .text: return .cove
        case .link: return .blue
        case .image: return .purple
        case .files: return .orange
        }
    }
}

struct IconAction: View {
    let symbol: String
    let hint: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 28, height: 28)
                .background(Color.primary.opacity(hover ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hint)
        .accessibilityLabel(hint)
        .onHover { hover = $0 }
    }
}

struct Keycap: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium, design: .rounded))
            .monospacedDigit().lineLimit(1).fixedSize()
            .foregroundStyle(Color.ink.opacity(0.83))
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 19)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.10)))
    }
}

@MainActor
struct CoveView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Group {
                switch model.page {
                case .welcome: WelcomeView(model: model)
                case .settings: SettingsView(model: model)
                case .history: picker
                }
            }
            .disabled(model.confirmation != nil || model.showKeyboardHelp || model.editingSeparator)
            if model.editingSeparator {
                Color.black.opacity(0.26).onTapGesture { model.escape() }
                SeparatorEditor(model: model)
            } else if model.showKeyboardHelp || model.confirmation != nil {
                Color.black.opacity(0.26).onTapGesture { model.escape() }
                DialogView(model: model)
            }
            if let message = model.message {
                VStack {
                    Spacer()
                    Text(message).font(.callout.weight(.medium))
                        .padding(.vertical, 9).padding(.horizontal, 16)
                        .background(.regularMaterial, in: Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                        .padding(.bottom, 58)
                }.allowsHitTesting(false).transition(.opacity)
            }
        }
        .tint(.cove)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !reduceTransparency { PickerBackdrop().allowsHitTesting(false) }
            Color(nsColor: .windowBackgroundColor).opacity(reduceTransparency ? 1 : 0.32)
        }
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(.primary.opacity(0.15)))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: model.page)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.message)
        .onChange(of: model.focusToken) { _, _ in refocus() }
    }

    private func refocus() {
        DispatchQueue.main.async {
            if model.page == .history && !model.editingSeparator { focused = true }
        }
    }

    private var picker: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.cove)
                TextField("Search clips, apps, or files", text: $model.search)
                    .font(.system(size: 17)).textFieldStyle(.plain)
                    .focused($focused).onAppear { refocus() }
                    .autocorrectionDisabled(true)
                    .help("Search clipboard   \(Keys.search)")
                    .accessibilityLabel("Search by content, app or file name")
                if model.searching { ProgressView().controlSize(.small) }
                if !model.search.isEmpty {
                    IconAction(symbol: "xmark.circle.fill", hint: "Clear search") { model.search = ""; refocus() }
                        .foregroundStyle(.secondary)
                }
                Button { model.paused.toggle() } label: {
                    HStack(spacing: 6) {
                        Circle().fill(model.paused ? Color.orange : Color.cove).frame(width: 7, height: 7)
                        Text(model.loading ? "Opening…" : (model.paused ? "Paused" : "Capture on")).font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 9).frame(height: 25)
                    .background((model.paused ? Color.orange : Color.cove).opacity(0.095), in: Capsule())
                }.buttonStyle(.plain).help(model.paused ? "Resume capture   \(Keys.pause)" : "Pause capture   \(Keys.pause)")
                IconAction(symbol: "gearshape", hint: "Settings   \(Keys.settings)") { model.page = .settings }
            }
            .padding(.leading, 16).padding(.trailing, 12).frame(height: 50)
            Divider()
            HStack(spacing: 3) {
                ForEach(Scope.allCases, id: \.self) { scope in
                    let selected = model.scope == scope
                    Button {
                        model.scope = scope
                        refocus()
                    } label: {
                        HStack(spacing: 4) {
                            if scope == .pinned { Image(systemName: "pin.fill").font(.system(size: 10)) }
                            Text(scope.rawValue)
                        }
                        .foregroundStyle(selected ? Color.cove : Color.secondary)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        .padding(.horizontal, 9).frame(height: 25)
                        .background(Color.cove.opacity(selected ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    .help("\(scope.rawValue)   \(Keys.filter)")
                }
                Spacer()
                if !model.queue.isEmpty {
                    if model.selection.batch.isEmpty {
                        Button {
                            model.useNext()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.stack")
                                Text("\(model.queue.count) left · \(model.nextActionLabel) next")
                                Keycap(Keys.advance(available: model.queueShortcutAvailable))
                            }.font(.system(size: 12, weight: .medium))
                        }.buttonStyle(.plain).foregroundStyle(Color.cove)
                    } else {
                        Text("Queue · \(model.queue.count) left").font(.caption)
                    }
                    IconAction(symbol: "xmark.circle", hint: "Cancel queue   \(Keys.cancelQueue)") { model.cancelQueue() }
                } else {
                    Text("\(model.results.count) \(model.results.count == 1 ? "clip" : "clips")")
                        .foregroundStyle(.secondary).font(.caption.monospacedDigit())
                }
            }.padding(.leading, 10).padding(.trailing, 14).frame(height: 39)
            if let issue = model.storageError {
                warning(issue)
            } else if !model.shortcutAvailable {
                warning("Shortcut unavailable. Choose the alternate in Settings.")
            } else if model.directPaste && !model.canPaste {
                warning("Direct paste needs Accessibility. Copy with Return, then paste with \(Keys.paste).")
            }
            if model.loading {
                ProgressView("Opening encrypted history…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.results.isEmpty && model.selection.batch.isEmpty {
                empty
            } else {
                HStack(spacing: 0) {
                    if model.results.isEmpty { empty } else { rows }
                    Group {
                        if !model.selection.batch.isEmpty {
                            BatchView(model: model, clips: model.selectedClips)
                        } else if let item = model.current ?? model.results.first {
                            PreviewView(item: item, model: model)
                        }
                    }.frame(width: 348)
                        .padding(.trailing, 10).padding(.bottom, 9)
                }.frame(maxHeight: .infinity)
            }
            Divider()
            footer
        }
    }

    private func warning(_ text: String) -> some View {
        Button { model.page = .settings } label: {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(text).font(.caption)
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }.padding(.horizontal, 18).padding(.vertical, 6)
                .background(.orange.opacity(0.09))
        }.buttonStyle(.plain)
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.results.enumerated()), id: \.element.id) { index, item in
                        ClipRow(item: item, index: index, model: model).id(item.id)
                    }
                }.padding(.horizontal, 9).padding(.vertical, 2)
            }
            .scrollIndicators(.automatic)
            .padding(.bottom, 8)
            .onChange(of: model.selection.id) { _, id in
                if let id { proxy.scrollTo(id) }
            }
            .onChange(of: model.focusToken) { _, _ in
                if let id = model.selection.id { proxy.scrollTo(id, anchor: .top) }
            }
        }.frame(maxWidth: .infinity)
    }

    private var empty: some View {
        let isEmpty = model.history.items.isEmpty
        return VStack(spacing: 13) {
            Image(systemName: isEmpty ? "square.on.square" : "magnifyingglass")
                .font(.system(size: 32, weight: .light)).foregroundStyle(Color.cove)
            Text(isEmpty ? (model.paused ? "Capture is paused" : "Ready for your first copy") : "No matching clips")
                .font(.title3.weight(.semibold))
            Text(isEmpty
                 ? (model.paused ? "Resume capture to start saving new copies." :
                    "Copy with \(Keys.copy). Press \(model.shortcutLabel) to find it here.")
                 : "Try a different search or filter.")
                .foregroundStyle(.secondary)
            if !isEmpty {
                Button("Show all clips") { model.scope = .all; model.search = ""; refocus() }
            } else if model.paused {
                Button("Resume capture") { model.paused = false }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        let count = model.selection.batch.count
        let onlyQueue = model.needsQueue
        let blocked = (model.current == nil && count == 0) || model.searching || model.loading
        return HStack(spacing: 6) {
            Button { model.showKeyboardHelp = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "keyboard").font(.system(size: 15))
                    Keycap(Keys.help)
                }.frame(height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Keyboard shortcuts   \(Keys.help)").accessibilityLabel("Keyboard shortcuts")
            Divider().frame(height: 15).padding(.horizontal, 3)
            Keycap(Keys.toggleSelection)
            Text("Select")
            if count == 0 {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Keycap(Keys.move)
                        Text("Move")
                    }.fixedSize().padding(.leading, 5)
                    Color.clear.frame(width: 0, height: 1)
                }.layoutPriority(-1)
            }
            Spacer(minLength: 2)
            if count > 1 && !onlyQueue {
                Button { model.startQueue() } label: {
                    HStack(spacing: 6) {
                        Text("One at a time").fontWeight(.medium)
                        Keycap(Keys.queue)
                    }.foregroundStyle(Color.ink).padding(.horizontal, 10).frame(height: 31)
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).disabled(blocked)
                    .help("Start with the first clip, then use \(Keys.next) for the next")
            } else if !model.usePaste && !onlyQueue {
                Text("Paste with \(Keys.paste)").padding(.trailing, 4)
            }
            Button { model.choose() } label: {
                HStack(spacing: 10) {
                    Text(onlyQueue ? "Start queue" : count < 2 ? model.actionLabel : "\(model.actionLabel) \(count) clips")
                    Text(Keys.use).font(.system(size: 11, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 5).frame(height: 19)
                        .background(Color(nsColor: .windowBackgroundColor).opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(nsColor: .windowBackgroundColor))
                .padding(.horizontal, 14).frame(height: 31)
                .background(Color.cove, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain).disabled(blocked)
        }.font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            .padding(.leading, 15).padding(.trailing, 10).frame(height: 44)
            .background(.primary.opacity(0.018))
    }
}

@MainActor
private struct ClipRow: View {
    let item: Clip
    let index: Int
    @ObservedObject var model: LibraryModel
    @State private var hovered = false
    var selected: Bool { model.selection.id == item.id }
    var rank: Int? { model.selection.batch.firstIndex(of: item.id).map { $0 + 1 } }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                model.selection.id = item.id
                if NSEvent.modifierFlags.contains(.command) { model.toggleBatch(item) }
                else if let event = NSApp.currentEvent,
                        event.type == .leftMouseUp || event.type == .leftMouseDown,
                        event.clickCount == 2 { model.choose(item) }
            } label: {
                HStack(spacing: 9) {
                    leading
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.title).font(.system(size: 13, weight: .medium))
                            .lineLimit(1).truncationMode(.tail)
                        HStack(spacing: 5) {
                            Text(item.source.isEmpty ? item.kind.rawValue.capitalized : item.source)
                                .lineLimit(1)
                            Text("·")
                            TimelineView(.periodic(from: .now, by: 60)) { context in
                                Text(context.date.timeIntervalSince(item.date) < 60
                                     ? "Just now"
                                     : item.date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 2)
                            if !hovered && !item.pinned && index < 9 {
                                let picking = !model.selection.batch.isEmpty
                                Keycap(Keys.result(String(index + 1), selecting: picking))
                                    .help(picking ? "Toggle this clip" : "Use this clip now")
                            }
                        }.font(.system(size: 11)).foregroundStyle(.secondary)
                            .frame(height: 19)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if hovered {
                IconAction(symbol: rank == nil ? "plus.circle" : "minus.circle",
                           hint: rank == nil ? "Add to selection   \(Keys.toggleSelection)" : "Remove from selection   \(Keys.toggleSelection)") {
                    model.toggleBatch(item)
                }.foregroundStyle(Color.cove)
            }
            if hovered || item.pinned {
                IconAction(symbol: item.pinned ? "pin.fill" : "pin", hint: item.pinned ? "Unpin   \(Keys.pin)" : "Pin   \(Keys.pin)") {
                    model.pin(item)
                }.foregroundStyle(item.pinned ? Color.cove : Color.secondary)
            }
        }
        .padding(.horizontal, 9).frame(height: 48)
        .background(background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.cove.opacity(selected ? 0.25 : 0)))
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(rank.map { "Selection number \($0)" } ?? "")
        .contextMenu {
            Button("Copy") { model.choose(item, copyOnly: true) }
            if model.usePaste { Button("Paste") { model.choose(item) } }
            Button(rank == nil ? "Add to selection" : "Remove from selection") { model.toggleBatch(item) }
            Button(item.pinned ? "Unpin" : "Pin") { model.pin(item) }
            Divider()
            Button("Delete from history", role: .destructive) { model.remove(item) }
        }
    }

    private var background: Color {
        if selected { return Color.cove.opacity(0.15) }
        if rank != nil { return Color.cove.opacity(0.055) }
        return .primary.opacity(hovered ? 0.05 : 0)
    }

    @ViewBuilder private var leading: some View {
        if let rank {
            Text("\(rank)").font(.headline.monospacedDigit())
                .foregroundStyle(Color.cove).frame(minWidth: 31, minHeight: 31)
                .background(Color.cove.opacity(0.16), in: RoundedRectangle(cornerRadius: 9))
        } else if let data = item.imageData {
            Thumbnail(data: data, size: 80).frame(width: 31, height: 31)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            Image(systemName: item.kind.icon).font(.system(size: 15, weight: .medium))
                .foregroundStyle(item.kind.tint).frame(width: 31, height: 31)
                .background(item.kind.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
        }
    }
}

@MainActor
private struct PreviewView: View {
    let item: Clip
    @ObservedObject var model: LibraryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 1) {
                Label(item.kind.rawValue.capitalized, systemImage: item.kind.icon)
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(item.kind.tint)
                    .fixedSize().accessibilityLabel("\(item.kind.rawValue.capitalized) preview")
                Text(details).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary).padding(.leading, 6).help(details)
                Spacer(minLength: 4)
                IconAction(symbol: "plus.circle", hint: "Add to selection   \(Keys.toggleSelection)") {
                    model.toggleBatch(item)
                }.foregroundStyle(Color.cove)
                IconAction(symbol: item.pinned ? "pin.fill" : "pin", hint: item.pinned ? "Unpin   \(Keys.pin)" : "Pin   \(Keys.pin)") {
                    model.pin(item)
                }.foregroundStyle(item.pinned ? Color.cove : Color.secondary)
                IconAction(symbol: "trash", hint: "Delete from history   \(Keys.delete)") { model.remove(item) }
                    .foregroundStyle(.secondary)
            }
            Group {
                if let data = item.imageData {
                    Thumbnail(data: data, size: 768)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                } else {
                    ScrollView {
                        Text(verbatim: preview)
                            .font(.system(size: 15)).lineSpacing(4)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .fixedSize(horizontal: false, vertical: true)
                        if item.text.utf8.count > 16_384 || (item.kind == .files && item.paths.joined(separator: "\n\n").count > 16_384) {
                            Text("Preview shortened. Copy includes the full item.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .id(item.id).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            HStack {
                Text(item.source.isEmpty ? "Clipboard" : item.source).lineLimit(1)
                Spacer()
                Text(item.date.formatted(date: .abbreviated, time: .shortened)).lineLimit(1).fixedSize()
            }.foregroundStyle(.secondary)
        }.font(.system(size: 11.5))
            .padding(.horizontal, 13).padding(.top, 6).padding(.bottom, 10)
            .background(.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.10)))
    }

    private var preview: String {
        if item.kind == .files { return String(item.paths.joined(separator: "\n\n").prefix(16_384)) }
        return String(decoding: item.text.utf8.prefix(16_384), as: UTF8.self)
    }

    private var details: String {
        if item.kind == .files { return "\(item.paths.count) file reference\(item.paths.count == 1 ? "" : "s")" }
        if item.kind == .link, let host = URL(string: item.text)?.host { return host }
        let count = item.imageData?.count ?? item.text.utf8.count
        return ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }
}

private struct Thumbnail: View {
    let data: Data
    let size: Int
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }.task {
            let sourceData = data
            let side = size
            let decoded = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: side,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                guard let source = CGImageSourceCreateWithData(sourceData as CFData, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            if !Task.isCancelled { image = decoded }
        }
    }
}
