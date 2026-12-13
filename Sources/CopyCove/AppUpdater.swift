import AppKit
import SwiftUI

@MainActor
final class AppUpdater: ObservableObject {
    enum Phase {
        case idle, checking, current, available(CopyCoveRelease), downloading, ready(PreparedUpdate), failed(String)
    }

    @Published private(set) var phase = Phase.idle
    let current: String? = {
        #if DEBUG
        // XCTest hosts the offscreen previews. Its version belongs to Xcode.
        if ProcessInfo.processInfo.environment["COPYCOVE_RENDER_FIXTURES"] == "1",
           let version = try? String(contentsOfFile: "VERSION", encoding: .utf8) {
            return version.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }()
    private let source = UpdateSource()
    private var task: Task<Void, Never>?
    private(set) var reopenAfterQuit = false
    var canRestart: () -> Bool = { false }

    func check() {
        guard let current else { return }
        switch phase {
        case .checking, .downloading, .ready: return
        default: break
        }
        phase = .checking
        task = Task {
            do {
                let latest = try await source.latest(after: current)
                try Task.checkCancellation()
                phase = latest.map(Phase.available) ?? .current
            } catch { if !Task.isCancelled { phase = .failed(error.localizedDescription) } }
        }
    }

    func download() {
        guard case .available(let release) = phase, let current else { return }
        phase = .downloading
        task = Task {
            do {
                let bytes = try await source.archive(for: release)
                try Task.checkCancellation()
                let update = try await Task.detached(priority: .userInitiated) {
                    try PreparedUpdate.prepare(bytes, release: release, current: current)
                }.value
                try Task.checkCancellation()
                phase = .ready(update)
            } catch { if !Task.isCancelled { phase = .failed(error.localizedDescription) } }
        }
    }

    func cancel() {
        task?.cancel()
        phase = .idle
    }

    func install() {
        guard case .ready(let update) = phase, !reopenAfterQuit else { return }
        guard canRestart() else {
            phase = .failed("Check history storage and wait for any changes to finish before updating.")
            return
        }
        do {
            try update.install()
            reopenAfterQuit = true
            phase = .idle
            NSApp.terminate(nil)
        } catch { phase = .failed(error.localizedDescription) }
    }

    /// Run only after the serial vault queue has drained. Use Launch Services
    /// so macOS handles approval of the downloaded app in the usual way.
    func finishShutdown() {
        cancel()
        guard reopenAfterQuit else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", Bundle.main.bundleURL.path, "--args", "--after-update",
                             String(ProcessInfo.processInfo.processIdentifier)]
        do { try process.run() }
        catch { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
    }
}

@MainActor
struct UpdateRow: View {
    @ObservedObject var updater: AppUpdater
    private let releases = URL(string: "https://github.com/ahmedhxssam/CopyCove/releases/latest")!

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("CopyCove \(updater.current ?? "Preview")").font(.headline)
                Spacer()
                switch updater.phase {
                case .checking, .downloading, .ready:
                    Button("Cancel") { updater.cancel() }
                case .available(let version):
                    Link("Release notes", destination: version.notesURL)
                default:
                    Button("Check for Updates") { updater.check() }
                }
            }
            Group {
                switch updater.phase {
                case .idle:
                    Text("Checks GitHub only on request. Clips stay on this Mac.")
                case .checking: Text("Checking GitHub…")
                case .current: Text("You have the latest release.")
                case .available(let version):
                    HStack {
                        Text("Version \(version.version) is available.")
                        Spacer()
                        Button("Download Update") { updater.download() }
                    }
                case .downloading: Text("Checking the build and downloading the update…")
                case .ready(let update):
                    Text("Version \(update.version) is ready. Restarting ends the queue and discards memory-only clips. macOS may ask you to approve the new version.")
                    Button("Install and Reopen") { updater.install() }
                        .buttonStyle(.borderedProminent)
                case .failed(let message):
                    Text(message).foregroundStyle(.orange)
                    Link("View release on GitHub", destination: releases)
                }
            }
            .font(.system(size: 11.5)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 13))
    }
}
