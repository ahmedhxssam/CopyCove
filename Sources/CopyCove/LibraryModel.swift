import AppKit
import Combine
import ServiceManagement
import ApplicationServices

/// Only the private serial queue may access the vault. Each operation completes
/// before the next starts, including the shutdown barrier and disk deletion.
private final class VaultQueue: @unchecked Sendable {
    private let vault: Vault
    private let queue = DispatchQueue(label: "CopyCove.Vault", qos: .utility)

    init(_ vault: Vault) { self.vault = vault }

    func async(_ operation: @escaping @Sendable (Vault) -> Void) {
        queue.async { [self] in operation(vault) }
    }
}

@MainActor
final class LibraryModel: ObservableObject {
    enum Page {
        case welcome, history, settings

        var panelSize: NSSize {
            self == .history ? NSSize(width: 722, height: 446) : NSSize(width: 786, height: 492)
        }
    }
    enum Confirmation { case all, unpinned, disableStorage }

    @Published var page: Page = .history {
        didSet { if oldValue != page { pageChanged?(page) } }
    }
    @Published var showQueueIndicator = true {
        didSet {
            defaults.set(showQueueIndicator, forKey: "showQueueIndicator")
            statusChanged?()
        }
    }
    @Published var search = "" { didSet { if search != oldValue { filter(reset: true) } } }
    @Published var scope: Scope = .all { didSet { if scope != oldValue { filter(reset: true) } } }
    @Published var selection = Selection()
    @Published var defaultSeparator: ClipSeparator = .line {
        didSet {
            defaults.set(defaultSeparator.rawValue, forKey: "defaultSeparator")
            selection.separator = defaultSeparator
        }
    }
    @Published private(set) var results: [Clip] = []
    @Published private(set) var history = History()
    @Published private(set) var searching = false
    @Published private(set) var loading = false
    @Published private(set) var storageError: String?
    @Published var message: String?
    @Published var confirmation: Confirmation? {
        didSet { finalConfirmation = false }
    }
    @Published private(set) var finalConfirmation = false
    var canClearAll: Bool { !loading && !deleting && (!history.items.isEmpty || storageError != nil) }
    var canClearUnpinned: Bool {
        !loading && !deleting && !loadFailed && history.items.contains { !$0.pinned }
    }
    @Published var shortcutAvailable = true
    @Published var loginEnabled = false
    @Published var canPaste = false
    @Published var directPaste = false {
        didSet { defaults.set(directPaste, forKey: "directPaste") }
    }
    @Published var alternate = false {
        didSet {
            defaults.set(alternate, forKey: "alternate")
            registerShortcut()
        }
    }
    @Published var paused = false {
        didSet {
            monitor.paused = paused
            defaults.set(paused, forKey: "paused")
            statusChanged?()
        }
    }
    @Published var excluded: [String] = [] {
        didSet {
            defaults.set(excluded, forKey: "excluded")
            monitor.excludedBundleIDs = Set(excluded)
        }
    }
    @Published var limit = 200 {
        didSet { defaults.set(limit, forKey: "limit"); prune() }
    }
    @Published var days = 7 {
        didSet { defaults.set(days, forKey: "days"); prune() }
    }
    @Published private(set) var persist = true
    @Published var showKeyboardHelp = false
    @Published var editingSeparator = false
    @Published private(set) var queue = PasteQueue()
    @Published private(set) var queueShortcutAvailable = false
    private var queueTimeout: Task<Void, Never>?
    @Published var focusToken = 0

    let monitor: PasteboardMonitor
    let shortcut = GlobalShortcut()
    let queueShortcut: QueueShortcutBinding
    var pageChanged: ((Page) -> Void)?
    var statusChanged: (() -> Void)?
    var didCopy: ((Bool) -> Void)?
    var dismiss: (() -> Void)?
    private let defaults: UserDefaults
    private let io: VaultQueue
    let updater = AppUpdater()
    @Published private(set) var deleting = false
    private var loadFailed = false
    private var diskVersion = 0
    private var searchTask: Task<Void, Never>?
    private var messageTask: Task<Void, Never>?
    private var expiryTimer: Timer?

    var current: Clip? { results.first { $0.id == selection.id } }
    var shortcutLabel: String { alternate ? Keys.alternateHistory : Keys.openHistory }
    var usePaste: Bool { directPaste && canPaste }
    var actionLabel: String { usePaste ? "Paste" : "Copy" }
    var selectedClips: [Clip] { selection.ordered(in: history.items) }
    var needsQueue: Bool { selection.batch.count > 1 && BatchFormat(selectedClips) == .individual }
    var nextActionLabel: String { queue.copyOnly ? "Copy" : actionLabel }
    var firstRun: Bool { !defaults.bool(forKey: "welcomed") }

    init(monitor: PasteboardMonitor = PasteboardMonitor(), defaults: UserDefaults = .standard,
         queueShortcut: QueueShortcutBinding = GlobalShortcut(id: 2), vault: Vault = Vault()) {
        self.monitor = monitor
        self.io = VaultQueue(vault)
        self.defaults = defaults
        self.queueShortcut = queueShortcut
        defaults.register(defaults: ["limit": 200, "days": 7, "persist": true, "showQueueIndicator": true])
        showQueueIndicator = defaults.bool(forKey: "showQueueIndicator")
        if let raw = defaults.string(forKey: "defaultSeparator"),
           let preset = ClipSeparator(rawValue: raw), preset != .custom {
            defaultSeparator = preset
        }
        limit = defaults.integer(forKey: "limit")
        days = defaults.integer(forKey: "days")
        persist = defaults.bool(forKey: "persist")
        directPaste = defaults.bool(forKey: "directPaste")
        alternate = defaults.bool(forKey: "alternate")
        paused = defaults.bool(forKey: "paused")
        excluded = defaults.stringArray(forKey: "excluded") ?? []
        page = firstRun ? .welcome : .history
        monitor.excludedBundleIDs = Set(excluded)
        monitor.paused = paused
        monitor.onClip = { [weak self] clip in self?.receive(clip) }
    }

    #if DEBUG
    // A fixture never starts the monitor, registers the hotkey, or touches the vault.
    func presentFixture(_ clips: [Clip], queued: [Clip] = []) {
        queue = PasteQueue()
        queue.start(afterFirstOf: queued)
        queueShortcutAvailable = !queue.isEmpty
        page = .history
        history = History(items: clips)
        display(clips)
    }
    #endif

    func launch() {
        registerShortcut()
        if !firstRun { start() }
    }

    func registerShortcut() {
        shortcutAvailable = shortcut.register(alternate: alternate)
        statusChanged?()
    }

    func welcome(save: Bool) {
        defaults.set(true, forKey: "welcomed")
        defaults.set(save, forKey: "persist")
        persist = save
        page = .history
        start()
    }

    private func start() {
        if persist { load() } else { startMonitoring() }
        expiryTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in self?.prune() }
        }
    }

    private func startMonitoring() {
        monitor.start()
        statusChanged?()
        focusToken += 1
    }

    private func load() {
        loading = true
        io.async { store in
            let outcome = Result { try store.load() }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                loading = false
                switch outcome {
                case .success(let clips):
                    history = History(items: clips)
                    prune()
                    filter(reset: true)
                case .failure:
                    loadFailed = true
                    storageError = "Saved clips are locked or unreadable. Using memory only. Reopen CopyCove to retry."
                }
                startMonitoring()
            }
        }
    }

    func enableStorage() {
        guard !loadFailed, !loading, !deleting else { return }
        persist = true
        defaults.set(true, forKey: "persist")
        save()
    }

    private func save(deletion: Confirmation? = nil) {
        let removing = deletion == .all || deletion == .disableStorage
        guard !loading, !deleting, removing || (persist && !loadFailed) else { return }
        if removing { deleting = true }
        diskVersion += 1
        let version = diskVersion
        let items = history.items
        io.async { store in
            let outcome = Result {
                if removing { try store.delete() } else { try store.save(items) }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, version == diskVersion else { return }
                if removing { deleting = false }
                switch outcome {
                case .success:
                    storageError = nil
                    if removing {
                        loadFailed = false
                        if deletion == .disableStorage {
                            persist = false
                            defaults.set(false, forKey: "persist")
                            notice("Saved history removed. New clips stay in memory.")
                        } else {
                            notice("All CopyCove history deleted.")
                        }
                    }
                case .failure:
                    if removing { loadFailed = true }
                    storageError = removing
                        ? "Deletion incomplete. Saved clips may remain. Check disk access and try again."
                        : "Couldn’t save changes. Older clips may remain on disk. Check Keychain and disk access."
                }
                statusChanged?()
            }
        }
    }

    func shutdown(_ done: @escaping @MainActor @Sendable () -> Void) {
        monitor.stop()
        cancelQueue()
        shortcut.unregister()
        expiryTimer?.invalidate()
        io.async { _ in DispatchQueue.main.async { done() } }
    }

    func show(_ target: Page = .history) {
        confirmation = nil
        if !firstRun && !loading { monitor.poll(); prune() }
        page = firstRun ? .welcome : target
        refreshPermissions()
        selection = Selection(separator: defaultSeparator)
        search = ""
        scope = .all
        filter(reset: true)
        focusToken += 1
    }

    func didHide() {
        confirmation = nil
        showKeyboardHelp = false
        editingSeparator = false
        selection = Selection()
        message = nil
        search = ""
        scope = .all
    }

    func refreshPermissions() {
        canPaste = AXIsProcessTrusted()
        loginEnabled = SMAppService.mainApp.status == .enabled
    }

    func requestPaste() {
        directPaste = true
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        canPaste = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if !canPaste { notice("Grant Accessibility, then reopen CopyCove.") }
    }

    func changeLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch {
            notice("Check Login Items in System Settings.")
        }
        refreshPermissions()
    }

    func notice(_ text: String) {
        messageTask?.cancel()
        message = text
        messageTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { self?.message = nil }
        }
    }

    private func receive(_ item: Clip) {
        guard !deleting else { return }
        history.insert(item)
        changed()
    }

    private func prune() {
        let before = history.items.map(\.id)
        history.trim(limit: limit, days: days)
        if before != history.items.map(\.id) { refreshHistory() }
    }

    private func changed() {
        history.trim(limit: limit, days: days)
        refreshHistory()
    }

    private func refreshHistory() {
        if !queue.isValid(in: history.items) { cancelQueue() }
        filter()
        save()
    }

    func pin(_ item: Clip) {
        guard item.pinned || history.canPin(item.id) else {
            notice("Pins are limited to 25 items and 25 MiB.")
            return
        }
        history.togglePin(item.id)
        changed()
    }

    func remove(_ item: Clip) {
        if selection.id == item.id {
            let position = results.firstIndex(where: { $0.id == item.id }) ?? 0
            selection.move(position + 1 < results.count ? 1 : -1, in: results)
        }
        history.remove(item.id)
        changed()
    }

    private var deletionAllowed: Bool {
        guard !loading, !deleting else { return false }
        switch confirmation {
        case .all: return canClearAll
        case .unpinned: return canClearUnpinned
        case .disableStorage: return persist
        case nil: return false
        }
    }

    func reviewDeletion() {
        guard deletionAllowed else { return }
        finalConfirmation = true
    }

    func confirm() {
        guard finalConfirmation, deletionAllowed, let choice = confirmation else { return }
        confirmation = nil
        switch choice {
        case .all:
            // Delete the on-disk vault explicitly, even if it could not be
            // unlocked at launch. Queue this after all outstanding saves.
            monitor.ignoreCurrentChange()
            cancelQueue()
            history.clear(keepingPinned: false)
            search = ""
            selection = Selection(separator: defaultSeparator)
            filter(reset: true)
            save(deletion: .all)
        case .unpinned:
            monitor.ignoreCurrentChange()
            history.clear(keepingPinned: true)
            changed()
        case .disableStorage:
            save(deletion: .disableStorage)
        }
    }

    func toggleBatch(_ item: Clip, advance: Bool = false) {
        guard !searching, !loading else { return }
        selection.toggle(item)
        if advance { selection.move(1, in: results) }
    }

    func cycleSeparator() {
        guard !selection.batch.isEmpty, BatchFormat(selectedClips) == .text else { return }
        let options = ClipSeparator.allCases.filter { $0 != .custom || !selection.customSeparator.isEmpty }
        let i = options.firstIndex(of: selection.separator) ?? -1
        selection.separator = options[(i + 1) % options.count]
    }

    func choose(_ clip: Clip? = nil, copyOnly: Bool = false) {
        guard !searching, !loading else { return }
        if clip == nil, needsQueue {
            startQueue(copyOnly: copyOnly)
            return
        }
        let item = clip ?? (selection.batch.isEmpty ? current : selection.combined(in: history.items))
        guard let item else { return }
        let ids = clip == nil && !selection.batch.isEmpty ? selection.batch : [item.id]
        monitor.poll()
        let available = Set(history.items.map(\.id))
        guard ids.allSatisfy(available.contains) else { notice("Selection changed. Check the clips and try again."); return }
        guard write(item) else { return }
        cancelQueue()
        didCopy?(usePaste && !copyOnly)
    }

    /// Put just the first clip on the pasteboard now. Never infer that a paste
    /// occurred from time, focus changes or unrelated clipboard activity.
    func startQueue(copyOnly: Bool = false) {
        guard !searching, !loading else { return }
        let order = selection.batch
        guard order.count > 1 else {
            if !queue.isEmpty && order.isEmpty { useNext() }
            else { notice("Select at least two clips with \(Keys.toggleSelection).") }
            return
        }
        monitor.poll()
        let clips = selectedClips
        guard order == selection.batch, let first = clips.first else {
            notice("Selection changed. Check the clips and try again.")
            return
        }
        guard write(first) else { return }
        cancelQueue()
        queue.start(afterFirstOf: clips, copyOnly: copyOnly || !usePaste)
        queueShortcutAvailable = queueShortcut.registerForQueue()
        scheduleQueueTimeout()
        statusChanged?()
        didCopy?(usePaste && !copyOnly)
    }

    @discardableResult
    func useNext() -> Bool {
        guard !queue.isEmpty, !loading, !editingSeparator, !showKeyboardHelp,
              confirmation == nil else { return false }
        monitor.poll()
        prune()
        guard let item = queue.next(in: history.items) else {
            cancelQueue()
            return false
        }
        guard write(item) else { return false }
        let paste = usePaste && !queue.copyOnly
        queue.didWrite(item.id)
        if queue.isEmpty { cancelQueue() }
        else { scheduleQueueTimeout(); statusChanged?() }
        didCopy?(paste)
        return true
    }

    private func write(_ clip: Clip) -> Bool {
        guard monitor.write(clip) else {
            notice("Couldn’t copy this clip. Check its format and try again.")
            return false
        }
        return true
    }

    private func scheduleQueueTimeout() {
        queueTimeout?.cancel()
        queueTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000_000)
            if !Task.isCancelled { self?.cancelQueue() }
        }
    }

    func cancelQueue() {
        guard !queue.isEmpty || queueTimeout != nil else { return }
        queueTimeout?.cancel()
        queueTimeout = nil
        queueShortcut.unregister()
        queueShortcutAvailable = false
        queue = PasteQueue()
        statusChanged?()
    }

    private func filter(reset: Bool = false) {
        searchTask?.cancel()
        let candidates = history.items.filter { scope.contains($0) }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if reset { selection.id = nil }
        if query.isEmpty {
            display(candidates)
        } else {
            searching = true
            searchTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 55_000_000)
                guard !Task.isCancelled else { return }
                let matches = await Task.detached(priority: .userInitiated) {
                    candidates.filter { $0.matches(query) }
                }.value
                if !Task.isCancelled { self?.display(matches) }
            }
        }
    }

    private func display(_ rows: [Clip]) {
        results = rows
        selection.reconcile(with: rows, all: history.items)
        searching = false
    }

    func escape() {
        if editingSeparator { editingSeparator = false; focusToken += 1 }
        else if confirmation != nil { confirmation = nil }
        else if showKeyboardHelp { showKeyboardHelp = false }
        else if page == .settings { page = .history; focusToken += 1 }
        else if !selection.batch.isEmpty { selection.resetBatch() }
        else if !search.isEmpty { search = "" }
        else { dismiss?() }
    }
}
