import CryptoKit
import XCTest
@testable import TabDeck

final class UpdateInstallerTests: XCTestCase {
    #if arch(arm64)
    private let cpu = "arm64"
    #else
    private let cpu = "x86_64"
    #endif
    private var dmgName: String { "TabDeck-v0.3.6-\(cpu).dmg" }
    private let sample = Data(repeating: 23, count: 512 * 1024 + 7)
    private var digest: String {
        "sha256:" + SHA256.hash(data: sample).map { String(format: "%02x", $0) }.joined()
    }
    private var asset: UpdateInstaller.Asset {
        .init(name: dmgName, state: "uploaded", size: Int64(sample.count), digest: digest)
    }

    func testCheckOffersOnlyTheExactDMGAndBuildsItsOwnURL() async throws {
        let body = """
            [{"tag_name":"v0.3.6","draft":false,"prerelease":false,"assets":[
              {"name":"\(dmgName).sha256","state":"uploaded","size":91,"digest":"\(digest)"},
              {"name":"other.dmg","state":"uploaded","size":1,"digest":"\(digest)"},
              {"name":"\(dmgName)","state":"uploaded","size":\(sample.count),"digest":"\(digest)",
               "browser_download_url":"https://example.org/untrusted.dmg"}
            ]}]
            """
        let outcome = await UpdateChecker.check(installed: "0.3.5") { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data(body.utf8), response)
        }
        guard case let .available(tag, preview, candidate) = outcome else { return XCTFail("No update") }
        let installer = try XCTUnwrap(candidate)
        XCTAssertEqual(tag, "v0.3.6")
        XCTAssertFalse(preview)
        XCTAssertEqual(installer.name, dmgName)
        XCTAssertEqual(installer.url.absoluteString, "https://github.com/ZuhangZHANG/TabDeck/releases/download/v0.3.6/\(dmgName)")
        XCTAssertEqual(installer.sha256, String(digest.dropFirst(7)))
        XCTAssertEqual(AppLanguage.chinese[.directDownload], "直接下载")
        XCTAssertEqual(AppLanguage.english[.directDownload], "Download")
    }

    func testWrongBuildIncompleteAndUnverifiableAssetsAreUnavailable() {
        let wrongCPU = cpu == "arm64" ? "x86_64" : "arm64"
        for filename in ["TabDeck-v0.3.6-\(wrongCPU).dmg", dmgName + ".sha256", "../" + dmgName, "TabDeck-v0.3.5-\(cpu).dmg"] {
            XCTAssertNil(UpdateInstaller(tag: "v0.3.6", assets: [.init(name: filename, state: "uploaded", size: 1, digest: digest)]))
        }
        for value in [nil, "sha256:aa", "sha256:" + String(repeating: "z", count: 64), "md5:" + String(digest.dropFirst(7))] {
            XCTAssertNil(UpdateInstaller(tag: "v0.3.6", assets: [.init(name: dmgName, state: "uploaded", size: 1, digest: value)]))
        }
        for size: Int64 in [0, -1, 134_217_729] {
            XCTAssertNil(UpdateInstaller(tag: "v0.3.6", assets: [.init(name: dmgName, state: "uploaded", size: size, digest: digest)]))
        }
        XCTAssertNil(UpdateInstaller(tag: "v0.3.6", assets: [.init(name: dmgName, state: "starter", size: 1, digest: digest)]))
        XCTAssertNil(UpdateInstaller(tag: "../v0.3.6", assets: [asset]))
    }

    func testAllowsOnlySecureGitHubDownloadHosts() {
        for url in ["https://github.com/file", "https://release-assets.githubusercontent.com/file"] {
            XCTAssertTrue(UpdateInstaller.accepts(URL(string: url)))
        }
        for url in ["http://github.com/file", "https://github.com.invalid/file", "https://other@github.com/file",
                    "https://github.com:8123/file", "file:///tmp/file", "https://example.org/file"] {
            XCTAssertFalse(UpdateInstaller.accepts(URL(string: url)))
        }
    }

    private func scratch() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testVerifiedDownloadPreservesExistingFiles() throws {
        let installer = try XCTUnwrap(UpdateInstaller(tag: "v0.3.6", assets: [asset]))
        let response = try XCTUnwrap(HTTPURLResponse(url: installer.url, statusCode: 200, httpVersion: nil, headerFields: nil))
        let folder = try scratch()
        let temporary = folder.appendingPathComponent("pending")
        try sample.write(to: temporary)
        let existing = folder.appendingPathComponent(dmgName)
        try Data("keep".utf8).write(to: existing)
        let saved = try installer.save(temporary, response: response, to: folder)
        XCTAssertEqual(saved.lastPathComponent, "TabDeck-v0.3.6-\(cpu) (2).dmg")
        XCTAssertEqual(try Data(contentsOf: saved), sample)
        XCTAssertEqual(try Data(contentsOf: existing), Data("keep".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporary.path))
    }

    func testBadResponsesAndDamagedFilesNeverBecomeInstallers() throws {
        let installer = try XCTUnwrap(UpdateInstaller(tag: "v0.3.6", assets: [asset]))
        let folder = try scratch()
        let temporary = folder.appendingPathComponent("pending")
        let corrupt = Data(repeating: 1, count: sample.count)
        for (status, data) in [(404, sample), (200, sample.dropLast()), (200, sample + Data([0])), (200, corrupt)] {
            let response = try XCTUnwrap(HTTPURLResponse(url: installer.url, statusCode: status, httpVersion: nil, headerFields: nil))
            try data.write(to: temporary)
            XCTAssertThrowsError(try installer.save(temporary, response: response, to: folder))
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(dmgName).path))
        }
    }

    func testCancellationLeavesNoDMG() async throws {
        let installer = try XCTUnwrap(UpdateInstaller(tag: "v0.3.6", assets: [asset]))
        let response = try XCTUnwrap(HTTPURLResponse(url: installer.url, statusCode: 200, httpVersion: nil, headerFields: nil))
        let folder = try scratch()
        let temporary = folder.appendingPathComponent("pending")
        try sample.write(to: temporary)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try installer.save(temporary, response: response, to: folder)
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled download moved to Downloads")
        } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(dmgName).path))
    }
}
