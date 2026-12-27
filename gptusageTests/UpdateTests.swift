import Foundation
import Testing
@testable import gptusage

private struct ReleaseFixture {
    let installer = Data("offline image".utf8)
    let name = "GPT-Usage-1.10.dmg"

    var checksum: Data {
        Data("\(GitHubRelease.sha256(installer))  \(name)\n".utf8)
    }

    func release(draft: Bool = false, prerelease: Bool = false, tag: String = "v1.10",
                 assetHost: String = "github.com", omitChecksum: Bool = false,
                 checksumContents: Data? = nil,
                 mutate: (inout [[String: Any]]) -> Void = { _ in }) throws -> GitHubRelease {
        let base = "https://\(assetHost)/anyran/GPTUsage/releases/download/\(tag)/"
        func asset(_ filename: String, _ data: Data) -> [String: Any] {
            ["name": filename, "size": data.count, "state": "uploaded",
             "digest": "sha256:" + GitHubRelease.sha256(data), "browser_download_url": base + filename]
        }
        var assets = [asset(name, installer)]
        if !omitChecksum {
            assets.append(asset(name + ".sha256", checksumContents ?? checksum))
        }
        mutate(&assets)
        let response: [String: Any] = [
            "tag_name": tag, "draft": draft, "prerelease": prerelease,
            "html_url": "https://github.com/anyran/GPTUsage/releases/tag/\(tag)", "assets": assets
        ]
        return try GitHubRelease(data: JSONSerialization.data(withJSONObject: response))
    }
}

private actor OfflineUpdates: UpdateSource {
    private var result: Result<GitHubRelease, UpdateFailure>
    private(set) var checks = 0
    private(set) var downloads = 0

    init(_ result: Result<GitHubRelease, UpdateFailure>) { self.result = result }

    func withdraw() { result = .failure(.invalidRelease) }

    func latest() async throws -> GitHubRelease {
        checks += 1
        return try result.get()
    }

    func download(_ release: GitHubRelease, progress: @escaping @MainActor @Sendable (Double) -> Void) async throws -> Data {
        downloads += 1
        await progress(0.5)
        try await Task.sleep(for: .seconds(5))
        throw UpdateFailure.network
    }
}

struct UpdateTests {
    @Test func versionsAreNumericAndNeverDowngrade() throws {
        let release = try ReleaseFixture().release()
        #expect(release.isNewer(than: "1.9.9"))
        #expect(!release.isNewer(than: "1.10.0"))
        #expect(!release.isNewer(than: "1.10.1"))
        #expect(!release.isNewer(than: "2.0"))
        #expect(UpdateVersion("1.1") == UpdateVersion("1.1.0"))
        for value in ["", "1", "1..2", "1.2-rc.1", "1.2.3.4", "v1.1", "+1.2", "1.0/../2", "1.２"] {
            #expect(UpdateVersion(value) == nil)
        }
    }

    @Test func acceptsOnlyCompleteOfficialStableReleases() throws {
        let fixture = ReleaseFixture()
        let release = try fixture.release()
        #expect(release.installerURL.absoluteString == "https://github.com/anyran/GPTUsage/releases/download/v1.10/GPT-Usage-1.10.dmg")
        #expect(release.checksumURL.lastPathComponent == "GPT-Usage-1.10.dmg.sha256")
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release(draft: true) }
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release(prerelease: true) }
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release(tag: "v1.10-beta") }
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release(omitChecksum: true) }
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release(assetHost: "github.com.invalid") }
        #expect(throws: UpdateFailure.invalidRelease) { try GitHubRelease(data: Data()) }
    }

    @Test func redirectsStayOnGitHubHTTPS() throws {
        let allowed = try #require(URL(string: "https://release-assets.githubusercontent.com/object?key=example"))
        #expect(GitHubUpdateClient.isAllowedRedirect(allowed))
        for value in ["http://github.com", "https://github.com.invalid", "file:///tmp/image",
                      "https://github.com:8443", "https://example@github.com"] {
            let url = try #require(URL(string: value))
            #expect(!GitHubUpdateClient.isAllowedRedirect(url))
        }
    }

    @Test func rejectsAmbiguousOversizedOrIncompleteAssets() throws {
        let fixture = ReleaseFixture()
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release { $0.append($0[0]) } }
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release { $0[0]["size"] = GitHubRelease.maximumSize + 1 } }
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release { $0[1]["size"] = 0 } }
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release { $0[0]["state"] = "starter" } }
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release { $0[0]["digest"] = nil } }
        #expect(throws: UpdateFailure.invalidRelease) { try fixture.release { $0[1]["digest"] = "sha256:no" } }
    }

    @Test func rejectsModifiedDownloadsAndMislabeledChecksums() throws {
        let fixture = ReleaseFixture()
        let release = try fixture.release()
        try release.verifyChecksumFile(fixture.checksum)
        try release.verifyInstaller(fixture.installer)
        var modified = fixture.installer
        modified[0] ^= 1
        #expect(throws: UpdateFailure.checksum) { try release.verifyInstaller(modified) }
        #expect(throws: UpdateFailure.checksum) { try release.verifyChecksumFile(Data()) }
        let different = Data("\(release.digest)  different.dmg\n".utf8)
        let mislabeled = try fixture.release(checksumContents: different)
        #expect(throws: UpdateFailure.checksum) { try mislabeled.verifyChecksumFile(different) }
    }

    @MainActor
    @Test func checksAreThrottledButManualChecksRemainAvailable() async throws {
        let now = Date()
        #expect(UpdateController.nextCheckDelay(lastChecked: nil, now: now) == 0)
        #expect(UpdateController.nextCheckDelay(lastChecked: now.addingTimeInterval(-3600), now: now) == 23 * 3600)
        #expect(UpdateController.nextCheckDelay(lastChecked: now.addingTimeInterval(-86400), now: now) == 0)
        #expect(UpdateController.nextCheckDelay(lastChecked: now.addingTimeInterval(3600), now: now) == 0)

        let source = OfflineUpdates(.success(try ReleaseFixture().release()))
        let model = UpdateController(defaults: nil, currentVersion: "1.9", source: source)
        #expect(!model.automatic)
        let first = try #require(model.check())
        #expect(model.check() == nil)
        await first.value
        #expect(model.phase == .available)
        #expect(model.available?.version == "1.10")
        #expect(model.lastChecked != nil)
        #expect(await source.checks == 1)
        #expect(await source.downloads == 0)
    }

    @MainActor
    @Test func automaticChecksRememberUserChoiceAndDoNotStartDownloads() async throws {
        let suite = "gptusage.updates.\(UUID())"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let source = OfflineUpdates(.success(try ReleaseFixture().release()))
        let first = UpdateController(defaults: preferences, currentVersion: "1.11", source: source)
        for _ in 0..<100 where first.lastChecked == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(first.automatic)
        #expect(first.phase == .current)
        #expect(first.available == nil)
        let next = UpdateController(defaults: preferences, currentVersion: "1.11", source: source)
        #expect(next.phase == .current)
        next.automatic = false
        let reopened = UpdateController(defaults: preferences, currentVersion: "1.11", source: source)
        #expect(!reopened.automatic)
        #expect(await source.checks == 1)
        #expect(await source.downloads == 0)
    }

    @MainActor
    @Test func errorDoesNotCountAsSuccessfulCheck() async {
        let model = UpdateController(defaults: nil, currentVersion: "1.1", source: OfflineUpdates(.failure(.rateLimited)))
        await model.check()?.value
        #expect(model.phase == .failed(.rateLimited))
        #expect(model.available == nil)
        #expect(model.lastChecked == nil)
        #expect(model.install() == nil)
    }

    @MainActor
    @Test func failedRecheckInvalidatesOldOffer() async throws {
        let source = OfflineUpdates(.success(try ReleaseFixture().release()))
        let model = UpdateController(defaults: nil, currentVersion: "1.8", source: source)
        await model.check()?.value
        let stamp = try #require(model.lastChecked)
        #expect(model.available != nil)
        await source.withdraw()
        await model.check()?.value
        #expect(model.phase == .failed(.invalidRelease))
        #expect(model.lastChecked == stamp)
        #expect(model.available == nil)
        #expect(model.install() == nil)
        #expect(await source.downloads == 0)
    }

    @MainActor
    @Test func unsupportedLocationsBlockInstallBeforeDownloading() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appending(path: UUID().uuidString)
        let app = root.appending(path: "Installed.app")
        try manager.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let alias = root.appending(path: "Alias.app")
        try manager.createSymbolicLink(at: alias, withDestinationURL: app)
        #expect(UpdateInstaller.supportsReplacement(at: app))
        #expect(!UpdateInstaller.supportsReplacement(at: alias))
        let source = OfflineUpdates(.success(try ReleaseFixture().release()))
        for path in ["DerivedData/Test.app", "AppTranslocation/Copy.app", "Other"] {
            let url = root.appending(path: path)
            try manager.createDirectory(at: url, withIntermediateDirectories: true)
            let model = UpdateController(defaults: nil, currentVersion: "1.9", appURL: url, source: source)
            await model.check()?.value
            #expect(!model.canReplace)
            #expect(model.install() == nil)
            #expect(model.phase == .failed(.location))
        }
        #expect(await source.downloads == 0)
    }

    @MainActor
    @Test func successfulRelaunchRemovesOldBundle() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appending(path: UUID().uuidString)
        let app = root.appending(path: "Installed.app")
        let staged = StagedUpdate(destination: app, directory: root.appending(path: "stage"))
        try manager.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        try manager.createDirectory(at: staged.candidate, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: app.appending(path: "version"))
        try Data("new".utf8).write(to: staged.candidate.appending(path: "version"))
        try await staged.install { url in
            #expect(url == app)
            let backup = try Data(contentsOf: staged.candidate.appending(path: "version"))
            #expect(backup == Data("old".utf8))
        }
        #expect(try Data(contentsOf: app.appending(path: "version")) == Data("new".utf8))
        #expect(!manager.fileExists(atPath: staged.directory.path))
    }

    @MainActor
    @Test func cancellingADownloadKeepsTheOfferAndExistingApp() async throws {
        let manager = FileManager.default
        let app = manager.temporaryDirectory.appending(path: "\(UUID()).app", directoryHint: .isDirectory)
        try manager.createDirectory(at: app, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: app) }
        let source = OfflineUpdates(.success(try ReleaseFixture().release()))
        let model = UpdateController(defaults: nil, currentVersion: "1.9", appURL: app, source: source)
        await model.check()?.value
        let work = try #require(model.install())
        #expect(model.install() == nil)
        #expect(model.check() == nil)
        model.cancelDownload()
        await work.value
        #expect(model.phase == .available)
        #expect(model.available != nil)
        #expect(manager.fileExists(atPath: app.path))
    }

    @MainActor
    @Test func failedRelaunchRestoresOriginalBundle() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appending(path: "gptusage-swap-\(UUID())")
        let app = root.appending(path: "Old.app")
        let staged = StagedUpdate(destination: app, directory: root.appending(path: "stage"))
        try manager.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        try manager.createDirectory(at: staged.candidate, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: app.appending(path: "version"))
        try Data("new".utf8).write(to: staged.candidate.appending(path: "version"))
        do {
            try await staged.install { url in
                #expect(try Data(contentsOf: url.appending(path: "version")) == Data("new".utf8))
                throw UpdateFailure.relaunch
            }
            Issue.record("Expected a launch failure")
        } catch UpdateFailure.relaunch {}
        #expect(try Data(contentsOf: app.appending(path: "version")) == Data("old".utf8))
        #expect(!manager.fileExists(atPath: staged.directory.path))
    }
}
