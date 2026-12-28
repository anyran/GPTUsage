import AppKit
import CryptoKit
import Foundation
import Network
import Security

struct ChatGPTCredential: Codable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var idToken: String?
    var accountID: String?
    var email: String?
    var clientID: String
    var expiresAt: Date?

    var accountKey: String {
        accountID ?? email ?? clientID
    }
}

enum ChatGPTCredentialError: LocalizedError {
    case authFileMissing
    case authFileInvalid
    case keychainFailure(OSStatus)
    case callbackPortUnavailable
    case callbackInvalid
    case callbackTimedOut
    case browserUnavailable
    case loginCancelled
    case tokenExchangeFailed(Int)
    case tokenResponseInvalid

    var errorDescription: String? {
        switch self {
        case .authFileMissing:
            return "没有找到 Codex 登录缓存，请先登录 Codex 或点击连接 ChatGPT。"
        case .authFileInvalid:
            return "Codex 登录缓存格式无法识别。"
        case .keychainFailure:
            return "无法访问 macOS Keychain。"
        case .callbackPortUnavailable:
            return "本机登录回调端口 1455 不可用，请先关闭其他 Codex 登录窗口。"
        case .callbackInvalid:
            return "登录回调无效或已过期，请重新连接。"
        case .callbackTimedOut:
            return "等待浏览器授权超时，请重试。"
        case .browserUnavailable:
            return "无法打开默认浏览器，请检查系统设置后重试。"
        case .loginCancelled:
            return "ChatGPT 登录已取消。"
        case let .tokenExchangeFailed(status):
            return "ChatGPT 登录失败，OAuth 返回 HTTP \(status)。"
        case .tokenResponseInvalid:
            return "ChatGPT 登录返回了无法识别的凭据。"
        }
    }
}

struct CodexAuthReader {
    private struct AuthFile: Decodable {
        let tokens: Tokens

        struct Tokens: Decodable {
            let accessToken: String
            let refreshToken: String?
            let idToken: String?
            let accountID: String?

            enum CodingKeys: String, CodingKey {
                case accessToken = "access_token"
                case refreshToken = "refresh_token"
                case idToken = "id_token"
                case accountID = "account_id"
            }
        }
    }

    func read() throws -> ChatGPTCredential {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/auth.json")

        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ChatGPTCredentialError.authFileMissing
        }

        do {
            let data = try Data(contentsOf: url)
            let auth = try JSONDecoder().decode(AuthFile.self, from: data)
            let token = auth.tokens
            guard !token.accessToken.isEmpty else {
                throw ChatGPTCredentialError.authFileInvalid
            }

            return ChatGPTCredential(
                accessToken: token.accessToken,
                refreshToken: token.refreshToken,
                idToken: token.idToken,
                accountID: token.accountID,
                email: nil,
                clientID: "app_EMoamEEZ73f0CkXaXp7hrann",
                expiresAt: nil
            )
        } catch let error as ChatGPTCredentialError {
            throw error
        } catch {
            throw ChatGPTCredentialError.authFileInvalid
        }
    }
}

final class ChatGPTCredentialStore {
    private let service = "com.msoox.gptusage.chatgpt"

    func loadAll() -> [ChatGPTCredential] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnData as String: true
        ]

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return []
        }

        let values = result as? [Data] ?? []
        return values.compactMap { try? JSONDecoder().decode(ChatGPTCredential.self, from: $0) }
    }

    func save(_ credential: ChatGPTCredential) throws {
        let data = try JSONEncoder().encode(credential)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: credential.accountKey
        ]

        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecSuccess {
            let update: [String: Any] = [kSecValueData as String: data]
            guard SecItemUpdate(query as CFDictionary, update as CFDictionary) == errSecSuccess else {
                throw ChatGPTCredentialError.keychainFailure(status)
            }
            return
        }

        guard status == errSecItemNotFound else {
            throw ChatGPTCredentialError.keychainFailure(status)
        }

        var item = query
        item[kSecValueData as String] = data
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw ChatGPTCredentialError.keychainFailure(addStatus)
        }
    }
}

@MainActor
final class ChatGPTOAuthAuthenticator {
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

enum OAuthProgress: Equatable {
    case waiting(Date)
    case exchanging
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
