import Foundation
import Testing
@testable import gptusage

@MainActor
struct CodexChangesTests {
    @Test func watchDetectsCreationAtomicReplacementAndRemovalAndCanBeStopped() async throws {
        let fixture = SessionFixture()
        let file = CodexAuthReader(homeDirectory: fixture.home).fileURL
        let watcher = CodexLoginWatcher()
        defer {
            watcher.stop()
            try? FileManager.default.removeItem(at: fixture.home)
        }
        var count = 0
        watcher.start(file: file, interval: .milliseconds(15), settle: .milliseconds(10)) { count += 1 }
        func waitForChange(_ expected: Int) async throws {
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while count < expected && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(count == expected)
        }

        try fixture.writeCodex(id: "alpha")
        try await waitForChange(1)
        let first = try #require(CodexFileStamp.read(file))
        try fixture.writeCodex(id: "bravo")
        try FileManager.default.setAttributes([.modificationDate: first.modified], ofItemAtPath: file.path)
        try await waitForChange(2)
        try FileManager.default.removeItem(at: file)
        try await waitForChange(3)
        watcher.stop()
        try fixture.writeCodex(id: "delta")
        try await Task.sleep(for: .milliseconds(80))
        #expect(count == 3)
    }

    @Test func changingAndSigningOutOfCodexRetainsHistoryAndFollowsLocalSelection() async throws {
        let fixture = SessionFixture()
        defer { try? FileManager.default.removeItem(at: fixture.home) }
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        let file = try fixture.writeCodex(id: "first")
        await store.refreshAccounts()
        let first = try #require(store.selectedAccount)
        #expect(first.link?.codexKey == "first")
        try fixture.writeCodex(id: "second")
        await store.refreshAccounts()
        #expect(store.accounts.count == 2)
        #expect(store.state(for: first) == .needsLogin)
        #expect(store.selectedAccount?.link?.accountID == "second")
        try fixture.writeCodex(id: "first")
        await store.refreshAccounts()
        #expect(store.selectedAccountID == first.id)
        try FileManager.default.removeItem(at: file)
        await store.refreshAccounts()
        #expect(store.codexStatus == .missing)
        #expect(store.accounts.count == 2)
        #expect(store.state(for: first) == .needsLogin)
        #expect(fixture.vault.writes == 0)
    }

    @Test func aLocalChangeDoesNotReplaceTheSelectedOAuthAccount() async throws {
        let fixture = SessionFixture()
        defer { try? FileManager.default.removeItem(at: fixture.home) }
        fixture.vault.items = [fixture.credential()]
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        let file = try fixture.writeCodex(id: "first")
        await store.refreshAccounts()
        let selected = try #require(store.selectedAccount)
        #expect(selected.link?.codexKey == "first")
        try fixture.writeCodex(id: "other")
        await store.refreshAccounts()
        #expect(store.selectedAccountID == selected.id)
        #expect(store.selectedAccount?.link?.codexKey == nil)
        #expect(store.state(for: selected) == .live)
        try Data("{".utf8).write(to: file)
        await store.refreshAccounts()
        #expect(store.codexStatus == .unreadable)
        #expect(store.state(for: selected) == .live)
        #expect(try Data(contentsOf: file) == Data("{".utf8))
    }
}
