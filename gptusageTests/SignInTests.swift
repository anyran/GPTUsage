import Foundation
import Testing
@testable import gptusage

@MainActor
private final class TestBrowser: BrowserAuthenticating {
    let credential: ChatGPTCredential
    var onWait: (() -> Void)?
    var error: ChatGPTCredentialError?
    var starts = 0
    var reopens = 0
    let deadline = Date(timeIntervalSince1970: 2_000_000_000)

    init(_ credential: ChatGPTCredential) { self.credential = credential }

    func authenticate(chinese: Bool, progress: @escaping @MainActor (OAuthProgress) -> Void) async throws -> ChatGPTCredential {
        starts += 1
        progress(.waiting(deadline))
        onWait?()
        if let error { throw error }
        progress(.exchanging)
        return credential
    }

    func reopenBrowser() -> Bool {
        reopens += 1
        return true
    }
}

@MainActor
struct SignInTests {
    @Test func reopeningAndDuplicateClicksStayInOneAttempt() async throws {
        let fixture = SessionFixture()
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        let browser = TestBrowser(fixture.credential())
        let login = SignInController { browser }
        browser.onWait = { [weak login, weak browser] in
            guard let login, let browser else { return }
            #expect(login.phase == .waiting(browser.deadline))
            login.reopen()
        }
        login.start(in: store)
        login.start(in: store)
        await login.waitUntilFinished()
        let account = try #require(store.selectedAccount)
        #expect(login.phase == .connected(account.id))
        #expect(account.remainingPercent == 73)
        #expect(browser.starts == 1)
        #expect(browser.reopens == 1)
        #expect(fixture.vault.writes == 1)
        #expect(store.pendingAccounts.isEmpty)
    }

    @Test func cancellingIgnoresAnAlreadyQueuedCallback() async {
        let fixture = SessionFixture()
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        let browser = TestBrowser(fixture.credential())
        let login = SignInController { browser }
        browser.onWait = { [weak login] in login?.cancel(chinese: true) }
        login.start(in: store)
        await login.waitUntilFinished()
        #expect(login.phase == .cancelled)
        #expect(fixture.vault.items.isEmpty)
        #expect(fixture.client.fetchCount == 0)
        browser.onWait = nil
        login.start(in: store)
        await login.waitUntilFinished()
        #expect(fixture.vault.writes == 1)
    }

    @Test func usageRetryReusesSavedLoginWithoutOpeningBrowser() async throws {
        let fixture = SessionFixture()
        fixture.client.failingIDs = ["first"]
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        let browser = TestBrowser(fixture.credential())
        let login = SignInController { browser }
        login.start(in: store)
        await login.waitUntilFinished()
        guard case .saved = login.phase else { Issue.record("Expected a saved sign-in"); return }
        #expect(store.accounts.isEmpty)
        #expect(store.pendingAccounts.count == 1)
        fixture.client.failingIDs.removeAll()
        login.retryUsage(in: store)
        await login.waitUntilFinished()
        let account = try #require(store.selectedAccount)
        #expect(login.phase == .connected(account.id))
        #expect(store.pendingAccounts.isEmpty)
        #expect(browser.starts == 1)
        #expect(fixture.vault.writes == 1)
    }

    @Test func timeoutAndDenialDoNotStoreCredentials() async {
        let fixture = SessionFixture()
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        let browser = TestBrowser(fixture.credential())
        let login = SignInController { browser }
        browser.error = .callbackTimedOut
        login.start(in: store)
        await login.waitUntilFinished()
        #expect(login.phase == .failed(ChatGPTCredentialError.callbackTimedOut.message(chinese: true)))
        browser.error = .loginCancelled
        login.start(in: store)
        await login.waitUntilFinished()
        #expect(login.phase == .cancelled)
        #expect(fixture.vault.items.isEmpty)
    }

    @Test func failedFirstSyncCanBeForgotten() async throws {
        let fixture = SessionFixture()
        fixture.client.failingIDs = ["first"]
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        let login = SignInController { TestBrowser(fixture.credential()) }
        login.start(in: store)
        await login.waitUntilFinished()
        let pending = try #require(store.pendingAccounts.first)
        store.removePending(pending)
        #expect(fixture.vault.items.isEmpty)
        #expect(store.pendingAccounts.isEmpty)
    }

    @Test func reconnectToDifferentWorkspaceLeavesSelectedAccountAlone() async throws {
        let fixture = SessionFixture()
        fixture.vault.items = [fixture.credential()]
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        await store.refreshAccounts()
        let previous = try #require(store.selectedAccount)
        let login = SignInController { TestBrowser(fixture.credential(id: "different")) }
        login.prepare(for: previous)
        login.start(in: store)
        await login.waitUntilFinished()
        #expect(login.phase == .failed(ChatGPTCredentialError.accountMismatch.message(chinese: true)))
        #expect(fixture.vault.writes == 0)
        #expect(store.selectedAccount == previous)
    }
}
