import Foundation

@MainActor
protocol CredentialVault {
    func loadAll() throws -> [ChatGPTCredential]
    func load(key: String) throws -> ChatGPTCredential?
    func save(_ credential: ChatGPTCredential, replacing key: String?) throws
    func delete(key: String) throws
}

@MainActor
protocol UsageFetching {
    func refreshIfNeeded(_ credential: ChatGPTCredential) async throws -> ChatGPTCredential
    func fetch(using credential: ChatGPTCredential) async throws -> ChatGPTUsageSnapshot
}

extension ChatGPTUsageClient: UsageFetching {}

/// Different workspaces can use the same email. Prefer server IDs and use
/// email only to associate older snapshots without an account ID.
struct AccountIdentity: Equatable {
    let id: String?
    let email: String?

    init(id: String?, email: String?) {
        self.id = id?.nonBlank
        self.email = email?.nonBlank?.lowercased()
    }

    var isKnown: Bool { id != nil || email != nil }

    func matches(_ other: Self) -> Bool {
        if let id, let otherID = other.id { return id == otherID }
        guard let email else { return false }
        return email == other.email
    }
}

extension ChatGPTCredential {
    var identity: AccountIdentity { AccountIdentity(id: accountID, email: email) }
    var codexKey: String { identity.id ?? identity.email ?? "unidentified" }
}

struct AccountSession {
    let credential: ChatGPTCredential
    var link: AccountLink

    init(oauth: ChatGPTCredential) {
        credential = oauth
        link = AccountLink(accountID: oauth.identity.id, oauthKey: oauth.accountKey)
    }

    init(codex: ChatGPTCredential) {
        credential = codex
        link = AccountLink(accountID: codex.identity.id, codexKey: codex.codexKey)
    }

    func matches(_ account: UsageAccount) -> Bool {
        if let id = link.accountID, let existing = account.link?.accountID { return id == existing }
        if let key = link.oauthKey, key == account.link?.oauthKey { return true }
        if let key = link.codexKey, key != "unidentified", key == account.link?.codexKey { return true }
        return account.identity.matches(credential.identity)
    }
}

extension UsageAccount {
    var identity: AccountIdentity {
        AccountIdentity(id: link?.accountID, email: email == "ChatGPT account" ? nil : email)
    }
}

@MainActor
final class AccountSessions {
    private let vault: any CredentialVault
    private let client: any UsageFetching
    let reader: CodexAuthReader
    private let defaults: UserDefaults?
    private let exclusionsKey = "usageStore.hiddenCodexAccounts"
    private var exclusions: Set<String> {
        didSet { defaults?.set(Array(exclusions).sorted(), forKey: exclusionsKey) }
    }
    private struct Renewal {
        let id: UUID
        let task: Task<ChatGPTCredential, Error>
    }
    private var renewals: [String: Renewal] = [:]
    private(set) var revision = 0

    init(vault: any CredentialVault, client: any UsageFetching, reader: CodexAuthReader, defaults: UserDefaults?) {
        self.vault = vault
        self.client = client
        self.reader = reader
        self.defaults = defaults
        exclusions = Set(defaults?.stringArray(forKey: exclusionsKey) ?? [])
    }

    func isHidden(_ credential: ChatGPTCredential) -> Bool {
        exclusions.contains(credential.codexKey)
    }

    func restoreCodex() throws {
        let local = try reader.read()
        exclusions.remove(local.codexKey)
        revision += 1
    }

    func load() throws -> [AccountSession] {
        var sessions = try vault.loadAll().map { AccountSession(oauth: $0) }
        guard let local = try? reader.read(), !isHidden(local) else { return sessions }
        if let index = sessions.firstIndex(where: { $0.credential.identity.matches(local.identity) }) {
            sessions[index].link.codexKey = local.codexKey
            if sessions[index].link.accountID == nil { sessions[index].link.accountID = local.identity.id }
        } else {
            sessions.append(AccountSession(codex: local))
        }
        return sessions
    }

    // Invalidate stale usage snapshots, but let other accounts finish saving
    // their rotated refresh tokens even if this changes the account list.
    private func invalidate(_ key: String?) {
        revision += 1
        if let key { renewals.removeValue(forKey: key)?.task.cancel() }
    }

    func identify(_ credential: ChatGPTCredential, replacing target: UsageAccount?) async throws -> ChatGPTCredential {
        let needsID = target?.identity.id != nil && credential.identity.id == nil
        let needsEmail = target != nil && target?.identity.id == nil && credential.identity.email == nil
        guard !credential.identity.isKnown || needsID || needsEmail else { return credential }
        // Some providers return opaque tokens. Ask the authenticated usage endpoint
        // for the missing identity before deciding which Keychain record to update.
        let snapshot = try await client.fetch(using: credential)
        var result = credential
        result.accountID = result.accountID?.nonBlank ?? snapshot.accountID?.nonBlank
        result.email = result.email?.nonBlank ?? snapshot.email?.nonBlank
        guard !needsID || result.identity.id != nil else { throw ChatGPTCredentialError.identityMissing }
        return result
    }

    func removePending(key: String) throws {
        try vault.delete(key: key)
        invalidate(key)
    }

    func save(_ credential: ChatGPTCredential, replacing target: UsageAccount?) throws -> AccountSession {
        guard credential.identity.isKnown else { throw ChatGPTCredentialError.identityMissing }
        if let target, !target.identity.matches(credential.identity) {
            throw ChatGPTCredentialError.accountMismatch
        }
        // Migrate an unambiguous email-only entry in the same Keychain update.
        // Never delete a workspace merely because another has the same email.
        let related = try vault.loadAll().filter { $0.identity.matches(credential.identity) }
        let previous = related.count == 1 ? related.first : nil
        let oldKey: String?
        if let previous, previous.identity.id == nil, previous.accountKey != credential.accountKey {
            oldKey = previous.accountKey
        } else {
            oldKey = nil
        }
        try vault.save(credential, replacing: oldKey)
        invalidate(credential.accountKey)
        if let oldKey { renewals.removeValue(forKey: oldKey)?.task.cancel() }
        var session = AccountSession(oauth: credential)
        if let local = try? reader.read(), !isHidden(local), local.identity.matches(credential.identity) {
            session.link.codexKey = local.codexKey
        }
        return session
    }

    func remove(_ account: UsageAccount) throws {
        let stored = try vault.loadAll()
        let matches = stored.filter { item in
            if let key = account.link?.oauthKey { return key == item.accountKey }
            return item.identity.matches(account.identity)
        }
        // An unmigrated email may point to multiple separate workspaces. Do not guess.
        guard matches.count <= 1 else { throw ChatGPTCredentialError.accountMismatch }
        if let match = matches.first { try vault.delete(key: match.accountKey) }
        if let key = account.link?.codexKey { exclusions.insert(key) }
        if let local = try? reader.read(), local.identity.matches(account.identity) {
            exclusions.insert(local.codexKey)
        }
        invalidate(matches.first?.accountKey)
    }

    func fetch(_ session: AccountSession) async throws -> ChatGPTUsageSnapshot {
        let version = revision
        let fresh = try await credential(for: session)
        guard version == revision else { throw CancellationError() }
        let result = try await client.fetch(using: fresh)
        try Task.checkCancellation()
        guard version == revision else { throw CancellationError() }
        if let expected = session.link.accountID, let actual = result.accountID?.nonBlank, actual != expected {
            throw ChatGPTCredentialError.accountMismatch
        }
        return result
    }

    func credential(for session: AccountSession) async throws -> ChatGPTCredential {
        // Codex owns the refresh cycle for its file. Never rotate a token on its behalf.
        guard let key = session.link.oauthKey else { return session.credential }
        if let renewal = renewals[key] { return try await renewal.task.value }
        let id = UUID()
        let task = Task {
            // A prewarm or another account's fetch can have renewed it since load().
            guard let current = try vault.load(key: key) else {
                throw CancellationError()
            }
            let fresh = try await client.refreshIfNeeded(current)
            try Task.checkCancellation()
            guard renewals[key]?.id == id else { throw CancellationError() }
            if fresh != current {
                guard try vault.load(key: key) == current else { throw CancellationError() }
                try vault.save(fresh, replacing: nil)
            }
            return fresh
        }
        renewals[key] = Renewal(id: id, task: task)
        defer { if renewals[key]?.id == id { renewals[key] = nil } }
        return try await task.value
    }
}
