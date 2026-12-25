import Foundation

/// GitHub tags use vMAJOR.MINOR.PATCH. A prerelease sorts before its final
/// release, and numeric segments compare numerically (beta.10 follows beta.2).
struct ReleaseVersion: Comparable {
    let numbers: [Int]
    let suffix: [String]

    init?(_ tag: String) {
        guard tag.utf8.count <= 100 else { return nil }
        let version = tag.first == "v" || tag.first == "V" ? String(tag.dropFirst()) : tag
        guard !version.isEmpty else { return nil }
        let parts = version.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let core = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(core.count) else { return nil }
        var values = [Int]()
        for component in core {
            guard component.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int(component) else { return nil }
            values.append(value)
        }
        if values.count == 2 { values.append(0) }
        numbers = values
        suffix = parts.count == 1 ? [] :
            parts[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard suffix.allSatisfy({ part in
            !part.isEmpty && part.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
            }
        }) else { return nil }
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.numbers != rhs.numbers { return lhs.numbers.lexicographicallyPrecedes(rhs.numbers) }
        if lhs.suffix.isEmpty != rhs.suffix.isEmpty { return !lhs.suffix.isEmpty }
        for (a,b) in zip(lhs.suffix, rhs.suffix) where a != b {
            switch (Int(a), Int(b)) {
            case let (x?,y?): if x != y { return x < y }
            case (_?,nil): return true
            case (nil,_?): return false
            default: return a < b
            }
        }
        return lhs.suffix.count < rhs.suffix.count
    }
}

enum UpdateChecker {
    static let repository = "ZuhangZHANG/TabDeck"
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    static let page = URL(string: "https://github.com/\(repository)/releases")!
    private static let endpoint = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=100")!

    enum Outcome: Equatable {
        case available(tag: String, preview: Bool, installer: UpdateInstaller?)
        case current, noReleases, notPublished, rateLimited, offline, failed
    }

    private struct Release: Decodable {
        let tag: String
        let draft: Bool
        let prerelease: Bool
        let assets: [UpdateInstaller.Asset]?
        enum CodingKeys: String, CodingKey {
            case tag = "tag_name"
            case draft, prerelease, assets
        }
    }

    typealias Load = (URLRequest) async throws -> (Data, URLResponse)

    /// Only called from the two explicit Check for Updates actions.
    static func check(installed: String = current, load: Load? = nil) async -> Outcome {
        guard let local = ReleaseVersion(installed) else { return .failed }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("TabDeck", forHTTPHeaderField: "User-Agent")
        request.setValue("2026-03-10", forHTTPHeaderField: "X-GitHub-Api-Version")
        do {
            let (data,response) = try await (load ?? fetch)(request)
            guard let http = response as? HTTPURLResponse else { return .failed }
            switch http.statusCode {
            case 404: return .notPublished
            case 429: return .rateLimited
            case 403: return http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" ? .rateLimited : .failed
            case 200: break
            default: return .failed
            }
            let published = try JSONDecoder().decode([Release].self, from: data).filter { !$0.draft }
            guard !published.isEmpty else { return .noReleases }
            let candidates = published.compactMap { release in
                ReleaseVersion(release.tag).map { ($0,release) }
            }
            guard let (version,release) = candidates.max(by: { $0.0 < $1.0 }) else { return .failed }
            guard version > local else { return .current }
            let installer = UpdateInstaller(tag: release.tag, assets: release.assets ?? [])
            return .available(tag: release.tag, preview: release.prerelease || !version.suffix.isEmpty,
                              installer: installer)
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost,
                                               .timedOut, .cannotFindHost, .cannotConnectToHost].contains(error.code) {
            return .offline
        } catch { return .failed }
    }

    private static func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 18
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        return try await session.data(for: request)
    }
}
