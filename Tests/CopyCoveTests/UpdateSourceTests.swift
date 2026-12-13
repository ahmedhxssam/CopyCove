import Foundation
import XCTest
@testable import CopyCove

final class UpdateSourceTests: XCTestCase {
    private let sha = String(repeating: "a", count: 40)
    private let archiveDigest = "54aa26920a59889309ecb98b189772a90eb2ab8693624a92d9cec4657c957c23"
    private let bytes = Data("Test CopyCove archive".utf8)

    private var release: CopyCoveRelease {
        CopyCoveRelease(version: "1.10.0", digest: archiveDigest, size: bytes.count, commit: sha)
    }

    // Only synthetic, exact endpoint matches. An unexpected network attempt fails the test.
    private func fixture(replacing from: String = "UNUSED", with to: String = "",
                         payload: Data? = nil, allowArchive: Bool = true) -> UpdateSource {
        let base = "https://api.github.com/repos/ahmedhxssam/CopyCove"
        let path = "https://github.com/ahmedhxssam/CopyCove/releases/download/v1.10.0/CopyCove-macOS.zip"
        let responses = [
            "\(base)/releases/latest": """
                {"draft":false,"prerelease":false,"tag_name":"v1.10.0","target_commitish":"\(sha)",
                 "assets":[{"name":"CopyCove-macOS.zip","state":"uploaded","size":\(bytes.count),
                            "digest":"sha256:\(archiveDigest)","browser_download_url":"\(path)"}]}
                """,
            "\(base)/actions/workflows/build.yml/runs?branch=main&head_sha=\(sha)&status=success&per_page=10": """
                {"workflow_runs":[{"id":123,"head_sha":"\(sha)","head_branch":"main","event":"push",
                  "path":".github/workflows/build.yml","status":"completed","conclusion":"success",
                  "repository":{"full_name":"ahmedhxssam/CopyCove"},
                  "head_repository":{"full_name":"ahmedhxssam/CopyCove"}}]}
                """,
            "\(base)/actions/runs/123/jobs": """
                {"jobs":[{"name":"Publish v1.10.0 · sha256:\(archiveDigest)","run_id":123,"head_sha":"\(sha)",
                          "status":"completed","conclusion":"success"}]}
                """
        ]
        let body = payload ?? bytes
        let size = bytes.count
        return UpdateSource { url, limit in
            if let response = responses[url.absoluteString] {
                XCTAssertEqual(limit, 1_024 * 1_024)
                return Data(response.replacingOccurrences(of: from, with: to).utf8)
            }
            XCTAssertTrue(allowArchive)
            XCTAssertEqual(url.absoluteString, path)
            XCTAssertEqual(limit, size)
            return body
        }
    }

    func testStableUpdateIsNumericAndMatchesMainBuild() async throws {
        let source = fixture()
        let newer = try await source.latest(after: "1.9.12")
        XCTAssertEqual(newer, release)
        XCTAssertEqual(newer?.notesURL.absoluteString, "https://github.com/ahmedhxssam/CopyCove/releases/tag/v1.10.0")
        let equal = try await source.latest(after: "1.10.0")
        let older = try await source.latest(after: "2.0.0")
        XCTAssertNil(equal)
        XCTAssertNil(older)
        let archive = try await source.archive(for: release)
        XCTAssertEqual(archive, bytes)
    }

    func testRejectsUntrustedReleaseMetadata() async {
        for (old, new) in [
            ("\"draft\":false", "\"draft\":true"), ("\"prerelease\":false", "\"prerelease\":true"),
            ("v1.10.0", "v1.10.0-beta"), ("v1.10.0", "v01.10.0"), ("v1.10.0", "v1.10.0/../2"),
            ("https://github.com/", "https://untrusted.invalid/"), ("uploaded", "pending"),
            (sha, "main"), ("sha256:", "sha1:"), (archiveDigest, String(repeating: "Z", count: 64)),
            ("\"size\":\(bytes.count)", "\"size\":67108865")
        ] {
            do {
                _ = try await fixture(replacing: old, with: new).latest(after: "1.0.0")
                XCTFail("Accepted \(new)")
            } catch {}
        }
    }

    func testRejectsUncorroboratedBuildBeforeDownload() async {
        for (old, new) in [
            ("push", "pull_request"), ("main", "other"), ("ahmedhxssam/CopyCove", "other/CopyCove"),
            ("build.yml", "other.yml"), ("success", "skipped"), ("\"run_id\":123", "\"run_id\":234"),
            ("Publish v1.10.0", "Publish v1.9.0"), (archiveDigest, String(repeating: "c", count: 64)),
            (sha, String(repeating: "d", count: 40))
        ] {
            do {
                _ = try await fixture(replacing: old, with: new, allowArchive: false).archive(for: release)
                XCTFail("Accepted \(new)")
            } catch {}
        }
    }

    func testRejectsMalformedCandidateBeforeContactingGitHub() async {
        let source = UpdateSource { _, _ in
            XCTFail("Unexpected network request")
            return Data()
        }
        let invalid = CopyCoveRelease(version: "1.3.0", digest: archiveDigest, size: 12, commit: sha + "&branch=test")
        do {
            _ = try await source.archive(for: invalid)
            XCTFail("Accepted a malformed commit")
        } catch {}
    }

    func testRejectsTruncatedOrTamperedArchive() async {
        var tampered = bytes
        tampered[0] ^= 1
        for data in [Data(bytes.dropLast()), tampered] {
            do {
                _ = try await fixture(payload: data).archive(for: release)
                XCTFail("Accepted an invalid download")
            } catch {}
        }
    }

    func testOnlyArchivesCanRedirectToExactGitHubAssetHosts() throws {
        let archive = UpdateRedirects(archive: true)
        let metadata = UpdateRedirects(archive: false)
        let valid = try XCTUnwrap(URL(string: "https://release-assets.githubusercontent.com/file"))
        XCTAssertTrue(archive.allows(valid))
        XCTAssertFalse(metadata.allows(valid))
        for path in ["http://release-assets.githubusercontent.com/file",
                     "https://release-assets.githubusercontent.com.invalid/file",
                     "https://example.org@release-assets.githubusercontent.com/file",
                     "https://objects.githubusercontent.com:999/file"] {
            let url = try XCTUnwrap(URL(string: path))
            XCTAssertFalse(archive.allows(url))
        }
    }
}
