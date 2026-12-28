import Combine
import Foundation

enum OAuthProgress: Equatable {
    case waiting(Date)
    case exchanging
}

@MainActor
protocol BrowserAuthenticating: AnyObject {
    func authenticate(chinese: Bool, progress: @escaping @MainActor (OAuthProgress) -> Void) async throws -> ChatGPTCredential
    func reopenBrowser() -> Bool
}

/// A display-only description of a login with no usage snapshot yet.
struct PendingAccount: Identifiable, Equatable {
    let id: String
    let label: String
}

@MainActor
final class SignInController: ObservableObject {
    enum Phase: Equatable {
        case ready
        case starting
        case waiting(Date)
        case exchanging
        case checking
        case connected(UUID)
        case saved(String)
        case failed(String)
        case cancelled

        var running: Bool {
            switch self {
            case .starting, .waiting, .exchanging, .checking: return true
            default: return false
            }
        }
    }

    @Published private(set) var phase: Phase = .ready
    @Published private(set) var target: UsageAccount?
    @Published private(set) var reopenFailed = false
    private let makeBrowser: @MainActor () -> any BrowserAuthenticating
    private var browser: (any BrowserAuthenticating)?
    private var work: Task<Void, Never>?
    private var attempt = 0
    private var savedKey: String?

    init(makeBrowser: @escaping @MainActor () -> any BrowserAuthenticating = { ChatGPTOAuthAuthenticator() }) {
        self.makeBrowser = makeBrowser
    }

    func prepare(for account: UsageAccount? = nil) {
        guard !phase.running else { return }
        target = account
        phase = .ready
        savedKey = nil
        reopenFailed = false
    }

    func start(in store: UsageStore) {
        guard !phase.running else { return }
        attempt += 1
        let current = attempt
        let browser = makeBrowser()
        self.browser = browser
        reopenFailed = false
        savedKey = nil
        phase = .starting

        work = Task { [weak self, weak store] in
            guard let self, let store, current == self.attempt else { return }
            defer { self.finish(current) }
            do {
                let credential = try await browser.authenticate(chinese: store.language.usesChinese) { [weak self] progress in
                    guard let self, self.attempt == current else { return }
                    switch progress {
                    case .waiting(let deadline): self.phase = .waiting(deadline)
                    case .exchanging: self.phase = .exchanging
                    }
                }
                try Task.checkCancellation()
                self.browser = nil
                let identified = try await store.sessions.identify(credential, replacing: self.target)
                try Task.checkCancellation()
                if let target = self.target, !store.accounts.contains(where: { $0.id == target.id }) {
                    throw ChatGPTCredentialError.accountMismatch
                }
                let session = try store.sessions.save(identified, replacing: self.target)
                self.savedKey = identified.accountKey
                store.recordPending(session)
                try await self.checkUsage(session, in: store)
            } catch {
                self.report(error, in: store, attempt: current)
            }
        }
    }

    func reopen() {
        guard case .waiting = phase else { return }
        reopenFailed = browser?.reopenBrowser() != true
    }

    func retryUsage(in store: UsageStore) {
        guard case .saved = phase, let savedKey else { return }
        attempt += 1
        let current = attempt
        phase = .checking
        work = Task { [weak self, weak store] in
            guard let self, let store, current == self.attempt else { return }
            defer { self.finish(current) }
            do {
                guard let session = try store.sessions.load().first(where: { $0.link.oauthKey == savedKey }) else {
                    self.savedKey = nil
                    throw ChatGPTCredentialError.identityMissing
                }
                try await self.checkUsage(session, in: store)
            } catch { self.report(error, in: store, attempt: current) }
        }
    }

    func cancel(chinese: Bool) {
        guard phase.running else { return }
        attempt += 1
        work?.cancel()
        work = nil
        browser = nil
        phase = savedKey == nil ? .cancelled : .saved(chinese ? "已停止同步。" : "Usage sync stopped.")
    }

    func didRemove(id: UUID?, key: String?, chinese: Bool) {
        guard (id != nil && target?.id == id) || (key != nil && savedKey == key) else { return }
        cancel(chinese: chinese)
        prepare()
    }

    private func checkUsage(_ session: AccountSession, in store: UsageStore) async throws {
        phase = .checking
        let version = store.sessions.revision
        let snapshot = try await store.sessions.fetch(session)
        try Task.checkCancellation()
        guard version == store.sessions.revision else { throw CancellationError() }
        let account = store.acceptSignIn(snapshot, session: session)
        phase = .connected(account.id)
    }

    private func report(_ error: Error, in store: UsageStore, attempt current: Int) {
        guard attempt == current else { return }
        if let savedKey {
            store.recordSignInFailure(key: savedKey, error: error)
            phase = .saved(store.describe(error))
        } else if case ChatGPTCredentialError.loginCancelled = error {
            phase = .cancelled
        } else {
            phase = .failed(store.describe(error))
        }
    }

    private func finish(_ current: Int) {
        guard attempt == current else { return }
        browser = nil
        work = nil
    }

    func waitUntilFinished() async {
        await work?.value
    }
}
