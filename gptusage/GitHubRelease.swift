import CryptoKit
import Foundation

/// Versions produced by our release workflow: vMAJOR.MINOR[.PATCH].
nonisolated struct UpdateVersion: Comparable, Sendable {
    private let numbers: [Int]

    init?(_ value: String) {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        var parsed: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = Int(part) else { return nil }
            parsed.append(number)
        }
        if parsed.count == 2 { parsed.append(0) }
        numbers = parsed
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.numbers.lexicographicallyPrecedes(rhs.numbers)
    }
}

nonisolated enum UpdateFailure: Error, Equatable {
    case network, rateLimited, invalidRelease, checksum, location, diskImage
    case invalidApp, unsupportedSystem, replacement, relaunch, recovery
}

nonisolated struct GitHubRelease: Sendable, Equatable {
    static let api = URL(string: "https://api.github.com/repos/anyran/GPTUsage/releases/latest")!
    static let releases = URL(string: "https://github.com/anyran/GPTUsage/releases")!
    static let maximumSize = 64 * 1024 * 1024

    let version: String
    let size: Int
    let checksumSize: Int
    let digest: String
    let checksumDigest: String

    var filename: String { "GPT-Usage-\(version).dmg" }
    var page: URL { Self.releases.appending(path: "tag/v\(version)") }
    var installerURL: URL { Self.releases.appending(path: "download/v\(version)/\(filename)") }
    var checksumURL: URL { installerURL.appendingPathExtension("sha256") }

    private struct Response: Decodable {
        struct Asset: Decodable {
            let name: String
            let state: String
            let size: Int
            let digest: String?
            let browser_download_url: String
        }
        let tag_name: String
        let html_url: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    init(data: Data) throws {
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              !response.draft, !response.prerelease, response.tag_name.hasPrefix("v") else {
            throw UpdateFailure.invalidRelease
        }
        let tag = response.tag_name
        let number = String(tag.dropFirst())
        guard UpdateVersion(number) != nil,
              response.html_url == Self.releases.appending(path: "tag/\(tag)").absoluteString else {
            throw UpdateFailure.invalidRelease
        }

        // Accept only assets belonging to this repository, tag and exact installer name.
        func asset(_ name: String, limit: Int) throws -> (Int, String) {
            let matches = response.assets.filter { $0.name == name }
            guard matches.count == 1, let item = matches.first, item.state == "uploaded",
                  (1...limit).contains(item.size),
                  item.browser_download_url == Self.releases.appending(path: "download/\(tag)/\(name)").absoluteString,
                  let hash = item.digest, hash.hasPrefix("sha256:"), hash.utf8.count == 71,
                  hash.dropFirst(7).utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
            else { throw UpdateFailure.invalidRelease }
            return (item.size, String(hash.dropFirst(7)))
        }

        version = number
        let name = "GPT-Usage-\(number).dmg"
        (size, digest) = try asset(name, limit: Self.maximumSize)
        (checksumSize, checksumDigest) = try asset(name + ".sha256", limit: 1024)
    }

    func isNewer(than installed: String) -> Bool {
        guard let current = UpdateVersion(installed), let next = UpdateVersion(version) else { return false }
        return next > current
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func verifyChecksumFile(_ data: Data) throws {
        guard data.count == checksumSize, Self.sha256(data) == checksumDigest,
              let text = String(data: data, encoding: .utf8),
              text.trimmingCharacters(in: .newlines) == "\(digest)  \(filename)"
        else { throw UpdateFailure.checksum }
    }

    func verifyInstaller(_ data: Data) throws {
        guard data.count == size, Self.sha256(data) == digest else { throw UpdateFailure.checksum }
    }
}

nonisolated final class GitHubUpdateClient: NSObject, URLSessionTaskDelegate, Sendable {
    static func isAllowedRedirect(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return ["github.com", "api.github.com", "release-assets.githubusercontent.com",
                "objects.githubusercontent.com", "github-releases.githubusercontent.com"].contains(host)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(Self.isAllowedRedirect) == true ? request : nil)
    }

    func latest() async throws -> GitHubRelease {
        let json = try await fetch(GitHubRelease.api, limit: 1_048_576)
        return try GitHubRelease(data: json)
    }

    func download(_ release: GitHubRelease, progress: @escaping @MainActor @Sendable (Double) -> Void) async throws -> Data {
        let checksum = try await fetch(release.checksumURL, limit: release.checksumSize)
        try release.verifyChecksumFile(checksum)
        let image = try await fetch(release.installerURL, limit: release.size, progress: progress)
        try release.verifyInstaller(image)
        return image
    }

    // Use an isolated session. Never send ChatGPT credentials, system cookies or a GitHub token.
    @concurrent
    private func fetch(_ url: URL, limit: Int, progress: (@MainActor @Sendable (Double) -> Void)? = nil) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("GPT-Usage-macOS", forHTTPHeaderField: "User-Agent")
        if url == GitHubRelease.api {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw UpdateFailure.network }
        if http.statusCode == 429 || (http.statusCode == 403 && url == GitHubRelease.api) {
            throw UpdateFailure.rateLimited
        }
        guard http.statusCode == 200, let finalURL = http.url, Self.isAllowedRedirect(finalURL) else {
            throw UpdateFailure.network
        }
        guard http.expectedContentLength <= Int64(limit) else { throw UpdateFailure.invalidRelease }
        var data = Data()
        data.reserveCapacity(min(limit, 2_097_152))
        let step = max(16_384, limit / 100)
        var next = step
        for try await byte in bytes {
            guard data.count < limit else { throw UpdateFailure.invalidRelease }
            data.append(byte)
            if data.count == next {
                try Task.checkCancellation()
                await progress?(Double(data.count) / Double(limit))
                next += step
            }
        }
        try Task.checkCancellation()
        return data
    }
}
