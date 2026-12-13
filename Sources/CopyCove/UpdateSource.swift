import CryptoKit
import Foundation

struct CopyCoveRelease: Sendable, Equatable {
    let version: String
    let digest: String
    let size: Int
    let commit: String

    static let repository = "ahmedhxssam/CopyCove"
    static let archiveName = "CopyCove-macOS.zip"
    private static let releases = URL(string: "https://github.com/\(repository)/releases")!
    var notesURL: URL { Self.releases.appendingPathComponent("tag/v\(version)") }
    var downloadURL: URL { Self.releases.appendingPathComponent("download/v\(version)/\(Self.archiveName)") }

    // Only canonical, three-part numeric releases are eligible for installation.
    fileprivate static func components(_ value: String) -> [Int]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var result: [Int] = []
        for part in parts {
            guard let number = Int(part), number >= 0, String(number) == part else { return nil }
            result.append(number)
        }
        return result
    }

    func isNewer(than current: String) -> Bool {
        guard let old = Self.components(current), let new = Self.components(version) else { return false }
        return old.lexicographicallyPrecedes(new)
    }

    fileprivate var valid: Bool {
        func hex(_ text: String, length: Int) -> Bool {
            text.utf8.count == length && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
        return Self.components(version) != nil && hex(commit, length: 40) && hex(digest, length: 64)
            && (1...(64 * 1_024 * 1_024)).contains(size)
    }
}

private enum UpdateError: LocalizedError {
    case unavailable, metadata, workflow, integrity

    var errorDescription: String? {
        switch self {
        case .unavailable: return "Couldn’t reach GitHub. Check your connection or try again later."
        case .metadata: return "Couldn’t verify the release details. Check the official GitHub release."
        case .workflow: return "Couldn’t confirm this build in GitHub Actions. Try again when the release is complete."
        case .integrity: return "The download didn’t match the verified build. Installation stopped."
        }
    }
}

/// No network activity until the user explicitly checks for an update.
/// The network client has no access to the clipboard model or vault.
struct UpdateSource: Sendable {
    typealias Fetch = @Sendable (URL, Int) async throws -> Data
    private let fetch: Fetch
    init() { fetch = { try await Self.request($0, limit: $1) } }
    init(fetch: @escaping Fetch) { self.fetch = fetch }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name, state, browserDownloadUrl: String
            let digest: String?
            let size: Int
        }
        let draft, prerelease: Bool
        let tagName, targetCommitish: String
        let assets: [Asset]
    }

    func latest(after current: String) async throws -> CopyCoveRelease? {
        let data: Release = try await api("releases/latest")
        guard !data.draft, !data.prerelease, data.tagName.hasPrefix("v"),
              CopyCoveRelease.components(current) != nil else { throw UpdateError.metadata }
        let archives = data.assets.filter { $0.name == CopyCoveRelease.archiveName }
        guard archives.count == 1, let asset = archives.first, asset.state == "uploaded",
              let hash = asset.digest, hash.hasPrefix("sha256:") else { throw UpdateError.metadata }
        let release = CopyCoveRelease(version: String(data.tagName.dropFirst()), digest: String(hash.dropFirst(7)),
                                      size: asset.size, commit: data.targetCommitish)
        guard release.valid, release.downloadURL.absoluteString == asset.browserDownloadUrl else {
            throw UpdateError.metadata
        }
        return release.isNewer(than: current) ? release : nil
    }

    func archive(for release: CopyCoveRelease) async throws -> Data {
        guard release.valid else { throw UpdateError.metadata }
        try await verifyBuild(release)
        try Task.checkCancellation()
        let bytes = try await fetch(release.downloadURL, release.size)
        guard bytes.count == release.size,
              SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == release.digest
        else { throw UpdateError.integrity }
        return bytes
    }

    private struct Runs: Decodable {
        struct Repo: Decodable { let fullName: String }
        struct Run: Decodable {
            let id: Int
            let headSha, headBranch, path, event, status, conclusion: String
            let repository: Repo
            let headRepository: Repo?
        }
        let workflowRuns: [Run]
    }

    private struct Jobs: Decodable {
        struct Job: Decodable {
            let runId: Int
            let name, headSha, status, conclusion: String
        }
        let jobs: [Job]
    }

    // Release metadata alone is editable. Also match the hash emitted by a
    // successful main-branch build of this exact commit, before fetching the ZIP.
    private func verifyBuild(_ release: CopyCoveRelease) async throws {
        let runs: Runs = try await api("actions/workflows/build.yml/runs?branch=main&head_sha=\(release.commit)&status=success&per_page=10")
        let expected = "Publish v\(release.version) · sha256:\(release.digest)"
        for run in runs.workflowRuns.prefix(10) {
            guard run.id > 0, run.headSha == release.commit, run.headBranch == "main",
                  run.path == ".github/workflows/build.yml", run.event == "push" || run.event == "workflow_dispatch",
                  run.repository.fullName == CopyCoveRelease.repository,
                  run.headRepository?.fullName == CopyCoveRelease.repository,
                  run.status == "completed", run.conclusion == "success" else { continue }
            let list: Jobs = try await api("actions/runs/\(run.id)/jobs")
            if list.jobs.contains(where: {
                $0.runId == run.id && $0.headSha == release.commit && $0.name == expected
                    && $0.status == "completed" && $0.conclusion == "success"
            }) { return }
        }
        throw UpdateError.workflow
    }

    private func api<T: Decodable>(_ path: String) async throws -> T {
        let url = URL(string: "https://api.github.com/repos/\(CopyCoveRelease.repository)/\(path)")!
        let data = try await fetch(url, 1_024 * 1_024)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do { return try decoder.decode(T.self, from: data) }
        catch { throw UpdateError.metadata }
    }

    private static func request(_ url: URL, limit: Int) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 90
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("CopyCove-Updater", forHTTPHeaderField: "User-Agent")
        let rules = UpdateRedirects(archive: url.host == "github.com")
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: rules)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.expectedContentLength <= Int64(limit) else { throw UpdateError.unavailable }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { throw UpdateError.integrity }
                data.append(byte)
            }
            try Task.checkCancellation()
            return data
        } catch let error as UpdateError { throw error }
        catch {
            try Task.checkCancellation()
            throw UpdateError.unavailable
        }
    }
}

final class UpdateRedirects: NSObject, URLSessionTaskDelegate {
    private let archive: Bool
    init(archive: Bool) { self.archive = archive }

    func allows(_ url: URL) -> Bool {
        guard archive, url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host else { return false }
        return ["release-assets.githubusercontent.com", "objects.githubusercontent.com",
                "github-releases.githubusercontent.com"].contains(host)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(allows) == true ? request : nil)
    }
}
