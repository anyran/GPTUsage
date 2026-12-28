import AppKit
import CryptoKit
import Foundation
import Security

final class ChatGPTCredentialStore: CredentialVault {
    private let service = "com.msoox.gptusage.chatgpt"

    func loadAll() throws -> [ChatGPTCredential] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnData as String: true
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw ChatGPTCredentialError.keychainFailure(status) }

        let values = result as? [Data] ?? []
        return values.compactMap { try? JSONDecoder().decode(ChatGPTCredential.self, from: $0) }
    }

    func load(key: String) throws -> ChatGPTCredential? {
        var query = itemQuery(key)
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw ChatGPTCredentialError.keychainFailure(status)
        }
        return try JSONDecoder().decode(ChatGPTCredential.self, from: data)
    }

    func save(_ credential: ChatGPTCredential, replacing key: String?) throws {
        let data = try JSONEncoder().encode(credential)
        let query = itemQuery(key ?? credential.accountKey)
        var update: [String: Any] = [kSecValueData as String: data]
        if key != nil { update[kSecAttrAccount as String] = credential.accountKey }
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw ChatGPTCredentialError.keychainFailure(status) }

        var item = itemQuery(credential.accountKey)
        item[kSecValueData as String] = data
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw ChatGPTCredentialError.keychainFailure(addStatus)
        }
    }

    private func itemQuery(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }

    func delete(key: String) throws {
        let query = itemQuery(key)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ChatGPTCredentialError.keychainFailure(status)
        }
    }
}

@MainActor
final class ChatGPTOAuthAuthenticator: BrowserAuthenticating {
    private let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    private let redirectPort: UInt16 = 1455

    static let timeoutSeconds = 300
    private var authorizationURL: URL?

    @discardableResult
    func reopenBrowser() -> Bool {
        guard let authorizationURL else { return false }
        return NSWorkspace.shared.open(authorizationURL)
    }

    func authenticate(chinese: Bool = true, progress: @escaping @MainActor (OAuthProgress) -> Void = { _ in }) async throws -> ChatGPTCredential {
        let verifier = randomToken(byteCount: 32)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncodedString()
        let state = randomToken(byteCount: 24)
        let redirectURI = "http://localhost:\(redirectPort)/auth/callback"
        let callbackServer = try OAuthCallbackServer(port: redirectPort, state: state, chinese: chinese)

        var components = URLComponents(string: "https://auth.openai.com/oauth/authorize")!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: "openid profile email offline_access"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "id_token_add_organizations", value: "true"),
            URLQueryItem(name: "codex_cli_simplified_flow", value: "true"),
            URLQueryItem(name: "originator", value: "gptusage")
        ]

        guard let authorizationURL = components.url else {
            throw ChatGPTCredentialError.callbackInvalid
        }

        let deadline = Date().addingTimeInterval(TimeInterval(Self.timeoutSeconds))
        defer { self.authorizationURL = nil }
        let code = try await callbackServer.waitForCallback(timeout: .seconds(Self.timeoutSeconds)) { [weak self] _ in
            guard let self else { throw CancellationError() }
            self.authorizationURL = authorizationURL
            guard self.reopenBrowser() else { throw ChatGPTCredentialError.browserUnavailable }
            progress(.waiting(deadline))
        }
        self.authorizationURL = nil
        try Task.checkCancellation()
        progress(.exchanging)
        return try await exchange(code: code, verifier: verifier, redirectURI: redirectURI)
    }

    private func exchange(code: String, verifier: String, redirectURI: String) async throws -> ChatGPTCredential {
        var request = URLRequest(url: URL(string: "https://auth.openai.com/oauth/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body = [
            "grant_type": "authorization_code",
            "client_id": clientID,
            "code": code,
            "code_verifier": verifier,
            "redirect_uri": redirectURI
        ]
        request.httpBody = formEncoded(body)

        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ChatGPTCredentialError.tokenResponseInvalid
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ChatGPTCredentialError.tokenExchangeFailed(http.statusCode)
        }

        guard let token = try? JSONDecoder().decode(OAuthTokenResponse.self, from: data),
              token.accessToken.nonBlank != nil else {
            throw ChatGPTCredentialError.tokenResponseInvalid
        }

        let claims = AccountClaims(token.idToken)
        let accessClaims = AccountClaims(token.accessToken)
        return ChatGPTCredential(
            accessToken: token.accessToken,
            refreshToken: token.refreshToken,
            idToken: token.idToken,
            accountID: claims.accountID ?? accessClaims.accountID,
            email: claims.email ?? accessClaims.email,
            clientID: clientID,
            expiresAt: Date().addingTimeInterval(token.expiresIn ?? 3600)
        )
    }
}

private func randomToken(byteCount: Int) -> String {
    let bytes = (0..<byteCount).map { _ in UInt8.random(in: 0...255) }
    return Data(bytes).base64URLEncodedString()
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
