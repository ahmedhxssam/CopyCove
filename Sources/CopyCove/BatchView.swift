import SwiftUI

/// Resolve rows against the history so changing a filter can't hide part of
/// the output. Limit preview work even for a long list of large text clips.
@MainActor
struct BatchView: View {
    @ObservedObject var model: LibraryModel
    let clips: [Clip]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "list.number").foregroundStyle(Color.cove)
                Text("Paste order").font(.system(size: 13, weight: .semibold))
                Text("\(clips.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                IconAction(symbol: "arrow.uturn.backward", hint: "Remove last selection   \(Keys.undoSelection)") {
                    model.selection.removeLast()
                }
                IconAction(symbol: "arrow.up.arrow.down", hint: "Reverse order   \(Keys.reverse)") {
                    model.selection.reverseBatch()
                }.disabled(clips.count < 2)
                Divider().frame(height: 14)
                Button("Clear") { model.selection.resetBatch() }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Clear selection   \(Keys.escape)")
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(clips.enumerated()), id: \.element.id) { i, clip in
                            pick(clip, i).id(clip.id)
                        }
                    }
                }
                .onChange(of: model.selection.batch) { old, new in
                    if new.count > old.count, let last = new.last { proxy.scrollTo(last) }
                    else if let current = model.selection.id, new.contains(current) { proxy.scrollTo(current) }
                    else if let first = new.first { proxy.scrollTo(first, anchor: .top) }
                }
            }.frame(maxHeight: .infinity)
            Divider()
            switch BatchFormat(clips) {
            case .text:
                HStack {
                    Text("Join with").foregroundStyle(.secondary)
                    Spacer()
                    Keycap(Keys.separator).foregroundStyle(.secondary)
                    separatorMenu
                }
                ScrollView {
                    Text(verbatim: preview)
                        .font(.system(size: 14.5)).lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                }
                .id(model.selection.delimiter)
                .frame(minHeight: 62, idealHeight: 96, maxHeight: 96)
                .background(Color.cove.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityLabel("Combined text preview")
            case .files:
                Label("One paste with \(clips.reduce(0) { $0 + $1.paths.count }) file references", systemImage: "folder")
                    .foregroundStyle(Color.cove)
            case .individual:
                Label(clips.count == 1 ? "Add another clip for a queue." : "Use one at a time for this selection.", systemImage: "rectangle.stack")
                    .foregroundStyle(.secondary)
            }
            if clips.count > 1 {
                Text(model.usePaste ? "Queue · \(Keys.next) pastes the next clip."
                     : "Next · \(Keys.next)     Paste · \(Keys.paste)")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 13).padding(.top, 6).padding(.bottom, 10)
        .background(.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.cove.opacity(0.22)))
    }

    private func pick(_ clip: Clip, _ i: Int) -> some View {
        HStack(spacing: 1) {
            Text("\(i + 1)").font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Color.cove).frame(minWidth: 22, minHeight: 22)
                .background(Color.cove.opacity(0.12), in: Circle())
                .padding(.trailing, 6)
            Text(verbatim: clip.title).lineLimit(1).truncationMode(.tail)
                .help(clip.title)
            Spacer(minLength: 2)
            IconAction(symbol: "chevron.up", hint: "Move clip \(i + 1) up") {
                model.selection.moveInBatch(clip.id, by: -1)
            }.disabled(i == 0)
            IconAction(symbol: "chevron.down", hint: "Move clip \(i + 1) down") {
                model.selection.moveInBatch(clip.id, by: 1)
            }.disabled(i + 1 == clips.count)
            IconAction(symbol: "xmark.circle", hint: "Remove clip \(i + 1) from selection") {
                model.selection.toggle(clip)
            }
        }.frame(height: 29)
    }

    private var separatorMenu: some View {
        Menu {
            ForEach(ClipSeparator.allCases, id: \.self) { option in
                Button {
                    if option == .custom { model.editingSeparator = true }
                    else { model.selection.separator = option }
                } label: {
                    let name = option == .custom ? "Custom…" : option.rawValue
                    if model.selection.separator == option { Label(name, systemImage: "checkmark") }
                    else { Text(name) }
                }
            }
        } label: {
            Text(model.selection.separator.rawValue)
        }.fixedSize().help("Next separator   \(Keys.separator)\nCustom separator   \(Keys.customSeparator)")
    }

    private var preview: String {
        var result = ""
        for (i, clip) in clips.enumerated() {
            if i > 0 { result += model.selection.delimiter }
            let remaining = max(0, 4096 - result.utf8.count)
            result += String(decoding: clip.text.utf8.prefix(remaining), as: UTF8.self)
            if clip.text.utf8.count > remaining { return result + "\n… Preview shortened" }
        }
        return result
    }
}

@MainActor
struct SeparatorEditor: View {
    @ObservedObject var model: LibraryModel
    @State private var value = ""
    @FocusState private var editing: Bool
    private var valid: Bool { !value.isEmpty && value.utf8.count <= Selection.customLimit }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom separator").font(.title2.bold())
            TextField("Enter text between clips", text: $value)
                .textFieldStyle(.roundedBorder).focused($editing)
                .autocorrectionDisabled().onSubmit { apply() }
            Text(verbatim: "First" + value + "Second")
                .lineLimit(2).font(.body.monospaced()).foregroundStyle(Color.cove)
            Text("Spaces count. Up to \(Selection.customLimit) bytes. Used until you close the picker.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { model.escape() }
                Button("Use separator") { apply() }.keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }.padding(22).frame(width: 390)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
            .shadow(color: .black.opacity(0.22), radius: 20, y: 5)
            .onAppear {
                value = model.selection.customSeparator.isEmpty ? " · " : model.selection.customSeparator
                editing = true
            }
    }

    private func apply() {
        guard valid, model.editingSeparator else { return }
        model.selection.customSeparator = value
        model.selection.separator = .custom
        model.escape()
    }
}
