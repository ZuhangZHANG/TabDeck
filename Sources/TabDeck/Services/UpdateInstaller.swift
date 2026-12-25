import CryptoKit
import Foundation

/// A single, verified download candidate from the selected GitHub release.
struct UpdateInstaller: Equatable, Sendable {
    struct Asset: Decodable {
        let name: String
        let state: String
        let size: Int64
        let digest: String?
    }

    enum Failure: Error { case invalidDownload, integrity, destination }

    let name: String
    let url: URL
    let bytes: Int64
    let sha256: String

    private static var architecture: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    init?(tag: String, assets: [Asset]) {
        guard ReleaseVersion(tag) != nil else { return nil }
        let file = "TabDeck-\(tag)-\(Self.architecture).dmg"
        guard let match = assets.first(where: { $0.name == file && $0.state == "uploaded" }),
              (1...134_217_728).contains(match.size),
              let digest = match.digest, digest.hasPrefix("sha256:") else { return nil }
        let hex = String(digest.dropFirst(7)).lowercased()
        guard hex.utf8.count == 64, hex.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            return nil
        }
        name = file
        bytes = match.size
        sha256 = hex
        // Neither a URL from the release JSON nor a response filename is trusted.
        url = UpdateChecker.page.appendingPathComponent("download")
            .appendingPathComponent(tag).appendingPathComponent(file)
    }

    static func accepts(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return false }
        return ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com",
                "github-releases.githubusercontent.com"].contains(host)
    }

    func download() async throws -> URL {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: GitHubRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("TabDeck", forHTTPHeaderField: "User-Agent")
        let (temporary, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let folder = try FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true)
        return try save(temporary, response: response, to: folder)
    }

    /// Stream from the temporary file so even a larger release stays off the UI
    /// thread and out of memory. Only move a complete, matching DMG to Downloads.
    func save(_ temporary: URL, response: URLResponse, to folder: URL) throws -> URL {
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              Self.accepts(http.url) else { throw Failure.invalidDownload }
        let file = try FileHandle(forReadingFrom: temporary)
        defer { try? file.close() }
        var hash = SHA256()
        var received: Int64 = 0
        while let part = try file.read(upToCount: 256 * 1024), !part.isEmpty {
            try Task.checkCancellation()
            received += Int64(part.count)
            guard received <= bytes else { throw Failure.integrity }
            hash.update(data: part)
        }
        guard received == bytes, hash.finalize().map({ String(format: "%02x", $0) }).joined() == sha256
            else { throw Failure.integrity }
        try Task.checkCancellation()
        for index in 1...999 {
            let filename = index == 1 ? name : "\(name.dropLast(4)) (\(index)).dmg"
            let target = folder.appendingPathComponent(filename)
            do {
                try FileManager.default.moveItem(at: temporary, to: target)
                return target
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw Failure.destination
    }
}

private final class GitHubRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(UpdateInstaller.accepts(request.url) ? request : nil)
    }
}
