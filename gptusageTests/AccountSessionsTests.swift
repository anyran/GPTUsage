import Foundation
import Testing
@testable import gptusage

@MainActor
final class TestVault: CredentialVault {
    var items: [ChatGPTCredential] = []
    var denyDeletion = false
    var writes = 0
    func loadAll() throws -> [ChatGPTCredential] { items }

    func load(key: String) throws -> ChatGPTCredential? { items.first { $0.accountKey == key } }

    func save(_ credential: ChatGPTCredential, replacing key: String?) throws {
        writes += 1
        items.removeAll { $0.accountKey == credential.accountKey || $0.accountKey == key }
        items.append(credential)
    }

    func delete(key: String) throws {
        if denyDeletion { throw ChatGPTCredentialError.keychainFailure(-1) }
        items.removeAll { $0.accountKey == key }
    }
}

@MainActor
final class TestUsageClient: UsageFetching {
    var failingIDs = Set<String>()
    var renew = false
    var refreshCount = 0
    var fetchCount = 0
    var onRefresh: (() -> Void)?
    var onFetch: (() -> Void)?

    func refreshIfNeeded(_ credential: ChatGPTCredential) async throws -> ChatGPTCredential {
        refreshCount += 1
        onRefresh?()
        var result = credential
        if renew { result.accessToken = "updated-fixture" }
        return result
    }

    func fetch(using credential: ChatGPTCredential) async throws -> ChatGPTUsageSnapshot {
        fetchCount += 1
        onFetch?()
        if failingIDs.contains(credential.accountKey) { throw ChatGPTUsageError.httpStatus(401) }
        return ChatGPTUsageSnapshot(
            email: credential.email, accountID: credential.accountID, planType: "plus",
            fiveHourUsed: 27, fiveHourResetDate: Date.now.addingTimeInterval(3600),
            weeklyUsed: 50, weeklyResetDate: Date.now.addingTimeInterval(86400),
            primaryWindowSeconds: 18_000, primaryResetDate: Date.now.addingTimeInterval(3600),
            hasFiveHourWindow: true
        )
    }
}

@MainActor
struct SessionFixture {
    let vault = TestVault()
    let client = TestUsageClient()
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    func makeSessions(defaults: UserDefaults? = nil) -> AccountSessions {
        AccountSessions(vault: vault, client: client, reader: CodexAuthReader(homeDirectory: home), defaults: defaults)
    }

    func credential(id: String? = "first", email: String? = "sample@unit.invalid") -> ChatGPTCredential {
        ChatGPTCredential(accessToken: "test-only", refreshToken: "refresh-only", idToken: nil,
                          accountID: id, email: email, clientID: "test-client", expiresAt: nil)
    }

    @discardableResult
    func writeCodex(id: String) throws -> URL {
        let url = CodexAuthReader(homeDirectory: home).fileURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(["tokens": ["access_token": "local-fixture", "account_id": id]])
        try data.write(to: url, options: [.atomic])
        return url
    }
}

@MainActor
struct AccountSessionsTests {
    @Test func accountIDsSeparateWorkspacesAndKeepMissingEmailsStable() async throws {
        let fixture = SessionFixture()
        fixture.vault.items = [fixture.credential(), fixture.credential(id: "second"), fixture.credential(id: "third", email: nil)]
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        await store.refreshAccounts()
        let ids = store.accounts.map(\.id)
        #expect(ids.count == 3)
        fixture.client.failingIDs = ["second"]
        await store.refreshAccounts()
        #expect(store.accounts.map(\.id) == ids)
        let first = try #require(store.accounts.first)
        let second = try #require(store.accounts.first(where: { $0.link?.accountID == "second" }))
        #expect(store.state(for: first) == .live)
        #expect(store.state(for: second) == .needsLogin)
        store.remove(first)
        #expect(fixture.vault.items.map(\.accountKey) == ["second", "third"])
    }

    @Test func removingLinkedAccountDeletesOnlyAppCredentialAndHidesCodexAcrossLaunches() async throws {
        let fixture = SessionFixture()
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer {
            try? FileManager.default.removeItem(at: fixture.home)
            defaults.removePersistentDomain(forName: domain)
        }
        let file = try fixture.writeCodex(id: "first")
        let before = try Data(contentsOf: file)
        fixture.vault.items = [fixture.credential()]
        let sessions = fixture.makeSessions(defaults: defaults)
        let store = UsageStore(defaults: nil, sessions: sessions)
        await store.refreshAccounts()
        let account = try #require(store.accounts.first)
        #expect(account.link?.oauthKey == "first")
        #expect(account.link?.codexKey == "first")
        #expect(store.accounts.count == 1)
        store.remove(account)
        #expect(fixture.vault.items.isEmpty)
        #expect(store.codexHidden)
        let next = fixture.makeSessions(defaults: defaults)
        #expect(try next.load().isEmpty)
        try next.restoreCodex()
        let local = try #require(try next.load().first)
        _ = try await next.fetch(local)
        #expect(fixture.client.refreshCount == 1)
        #expect(fixture.vault.writes == 0)
        #expect(try Data(contentsOf: file) == before)
    }

    @Test func missingLegacyLinkMigratesByEmailWithoutSavingTokensToAccount() async throws {
        let fixture = SessionFixture()
        let old = UsageAccount(displayName: "Sample", email: "SAMPLE@unit.invalid", fiveHourUsed: 33, resetDate: .now)
        let persisted = try JSONEncoder().encode(old)
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        store.accounts = [try JSONDecoder().decode(UsageAccount.self, from: persisted)]
        fixture.vault.items = [fixture.credential()]
        await store.refreshAccounts()
        #expect(store.accounts.map(\.id) == [old.id])
        #expect(store.accounts.first?.link?.accountID == "first")
        let data = try JSONEncoder().encode(store.accounts)
        let string = String(decoding: data, as: UTF8.self)
        #expect(!string.contains("test-only"))
        #expect(!string.contains("refresh-only"))
    }

    @Test func deletionFailureAndMismatchedReconnectPreserveOriginalAccount() async throws {
        let fixture = SessionFixture()
        fixture.vault.items = [fixture.credential()]
        let sessions = fixture.makeSessions()
        let store = UsageStore(defaults: nil, sessions: sessions)
        await store.refreshAccounts()
        let account = try #require(store.accounts.first)
        fixture.vault.denyDeletion = true
        store.remove(account)
        #expect(store.accountIssue != nil)
        #expect(store.accounts == [account])
        do {
            _ = try sessions.save(fixture.credential(id: "other"), replacing: account)
            Issue.record("Wrong account accepted")
        } catch ChatGPTCredentialError.accountMismatch { }
        #expect(fixture.vault.items == [fixture.credential()])
    }

    @Test func inFlightRefreshCannotRecreateRemovedCredentialOrSnapshot() async throws {
        let fixture = SessionFixture()
        fixture.vault.items = [fixture.credential()]
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        await store.refreshAccounts()
        let account = try #require(store.accounts.first)
        fixture.client.renew = true
        fixture.client.onRefresh = { [weak store] in store?.remove(account) }
        await store.refreshAccounts()
        #expect(fixture.vault.items.isEmpty)
        #expect(fixture.vault.writes == 0)
        #expect(store.accounts.isEmpty)
    }

    @Test func rotatedCredentialIsSavedEvenWhenUsageFails() async throws {
        let fixture = SessionFixture()
        fixture.vault.items = [fixture.credential()]
        fixture.client.renew = true
        fixture.client.failingIDs = ["first"]
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        await store.refreshAccounts()
        #expect(fixture.vault.items.first?.accessToken == "updated-fixture")
        #expect(store.accounts.isEmpty)
    }

    @Test func removingAnotherAccountDoesNotDiscardAnInFlightTokenRotation() async throws {
        let fixture = SessionFixture()
        fixture.vault.items = [fixture.credential(), fixture.credential(id: "second")]
        fixture.client.renew = true
        let sessions = fixture.makeSessions()
        let first = try #require(try sessions.load().first)
        fixture.client.onRefresh = { [weak sessions] in try? sessions?.removePending(key: "second") }
        let updated = try await sessions.credential(for: first)
        #expect(updated.accessToken == "updated-fixture")
        #expect(fixture.vault.items == [updated])
        #expect(fixture.vault.writes == 1)
    }

    @Test func lateRenewalCannotOverwriteFreshReconnect() async throws {
        let fixture = SessionFixture()
        fixture.vault.items = [fixture.credential()]
        fixture.client.renew = true
        let sessions = fixture.makeSessions()
        let current = try #require(try sessions.load().first)
        var newLogin = fixture.credential()
        newLogin.accessToken = "replacement-fixture"
        fixture.client.onRefresh = { [weak sessions] in _ = try? sessions?.save(newLogin, replacing: nil) }
        do {
            _ = try await sessions.credential(for: current)
            Issue.record("The superseded renewal should be cancelled")
        } catch is CancellationError { }
        #expect(fixture.vault.items == [newLogin])
    }

    @Test func rekeyedCredentialCanBeRemovedEvenWhenFirstUsageCheckFails() async throws {
        let fixture = SessionFixture()
        fixture.vault.items = [fixture.credential(id: nil)]
        let sessions = fixture.makeSessions()
        let store = UsageStore(defaults: nil, sessions: sessions)
        await store.refreshAccounts()
        let old = try #require(store.selectedAccount)
        let session = try sessions.save(fixture.credential(), replacing: old)
        store.recordPending(session)
        store.recordSignInFailure(key: "first", error: ChatGPTUsageError.httpStatus(401))
        #expect(store.selectedAccount?.link?.oauthKey == "first")
        #expect(store.state(for: old) == .needsLogin)
        #expect(fixture.vault.items.count == 1)
        store.remove(old)
        #expect(fixture.vault.items.isEmpty)
        #expect(store.accounts.isEmpty)
    }
}
