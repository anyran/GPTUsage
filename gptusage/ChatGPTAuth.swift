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

    func authenticate() async throws -> ChatGPTCredential {
        let verifier = randomToken(byteCount: 32)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncodedString()
        let state = randomToken(byteCount: 24)
        let redirectURI = "http://localhost:\(redirectPort)/auth/callback"
        let callbackServer = try OAuthCallbackServer(port: redirectPort)
        try await callbackServer.start()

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

        guard NSWorkspace.shared.open(authorizationURL) else {
            throw ChatGPTCredentialError.loginCancelled
        }

        let callback = try await callbackServer.waitForCallback()
        guard let callbackComponents = URLComponents(url: callback, resolvingAgainstBaseURL: false) else {
            throw ChatGPTCredentialError.callbackInvalid
        }

        let values = Dictionary(uniqueKeysWithValues: (callbackComponents.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        guard values["state"] == state else {
            throw ChatGPTCredentialError.callbackInvalid
        }
        if values["error"] == "access_denied" {
            throw ChatGPTCredentialError.loginCancelled
        }
        guard let code = values["code"], !code.isEmpty else {
            throw ChatGPTCredentialError.callbackInvalid
        }

        return try await exchange(
            code: code,
            verifier: verifier,
            redirectURI: redirectURI,
            issuedClientID: values["client_id"] ?? clientID
        )
    }

    private func exchange(code: String, verifier: String, redirectURI: String, issuedClientID: String) async throws -> ChatGPTCredential {
        var request = URLRequest(url: URL(string: "https://auth.openai.com/oauth/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body = [
            "grant_type": "authorization_code",
            "client_id": issuedClientID,
            "code": code,
            "code_verifier": verifier,
            "redirect_uri": redirectURI
        ]
        request.httpBody = formEncoded(body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ChatGPTCredentialError.tokenResponseInvalid
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ChatGPTCredentialError.tokenExchangeFailed(http.statusCode)
        }

        let token = try JSONDecoder().decode(OAuthTokenResponse.self, from: data)
        guard !token.accessToken.isEmpty else {
            throw ChatGPTCredentialError.tokenResponseInvalid
        }

        let claims = decodeJWT(token.idToken)
        let authClaims = claims?["https://api.openai.com/auth"] as? [String: Any]
        let profileClaims = claims?["https://api.openai.com/profile"] as? [String: Any]
        let accountID = authClaims?["chatgpt_account_id"] as? String
        let email = profileClaims?["email"] as? String ?? claims?["email"] as? String

        return ChatGPTCredential(
            accessToken: token.accessToken,
            refreshToken: token.refreshToken,
            idToken: token.idToken,
            accountID: accountID,
            email: email,
            clientID: issuedClientID,
            expiresAt: Date().addingTimeInterval(token.expiresIn ?? 3600)
        )
    }
}

private struct OAuthTokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String?
    let idToken: String?
    let expiresIn: Double?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case idToken = "id_token"
        case expiresIn = "expires_in"
    }
}

private final class OAuthCallbackServer {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.msoox.gptusage.oauth-callback")
    private var callbackContinuation: CheckedContinuation<URL, Error>?
    private var readyContinuation: CheckedContinuation<Void, Error>?
    private var completed = false

    init(port: UInt16) throws {
        guard let endpoint = NWEndpoint.Port(rawValue: port) else {
            throw ChatGPTCredentialError.callbackPortUnavailable
        }
        listener = try NWListener(using: .tcp, on: endpoint)
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { continuation in
            readyContinuation = continuation
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.readyContinuation?.resume()
                        self.readyContinuation = nil
                    case .failed:
                        self.readyContinuation?.resume(throwing: ChatGPTCredentialError.callbackPortUnavailable)
                        self.readyContinuation = nil
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor [weak self] in
                    self?.receive(connection)
                }
            }
            listener.start(queue: queue)
        }
    }

    func waitForCallback() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            callbackContinuation = continuation
        }
    }

    private func receive(_ connection: NWConnection) {
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard state == .ready else { return }
            connection?.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                guard let data else { return }
                Task { @MainActor [weak self, weak connection] in
                    self?.handle(data: data, connection: connection)
                }
            }
        }
        connection.start(queue: queue)
    }

    private func handle(data: Data, connection: NWConnection?) {
        let request = String(decoding: data, as: UTF8.self)
        guard
            let firstLine = request.split(separator: "\r\n", maxSplits: 1).first,
            let path = firstLine.split(separator: " ").dropFirst().first,
            let url = URL(string: "http://localhost\(path)")
        else {
            finish(with: ChatGPTCredentialError.callbackInvalid)
            return
        }

        let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n<h2>GPT Usage</h2><p>登录完成，可以返回应用。</p>"
        connection?.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
            connection?.cancel()
        })
        finish(with: .success(url))
    }

    private func finish(with result: Result<URL, Error>) {
        guard !completed else { return }
        completed = true
        listener.cancel()
        switch result {
        case let .success(url):
            callbackContinuation?.resume(returning: url)
        case let .failure(error):
            callbackContinuation?.resume(throwing: error)
        }
        callbackContinuation = nil
    }

    private func finish(with error: Error) {
        finish(with: .failure(error))
    }
}

private func randomToken(byteCount: Int) -> String {
    let bytes = (0..<byteCount).map { _ in UInt8.random(in: 0...255) }
    return Data(bytes).base64URLEncodedString()
}

private func formEncoded(_ values: [String: String]) -> Data? {
    var components = URLComponents()
    components.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
    return components.percentEncodedQuery?.data(using: .utf8)
}

private func decodeJWT(_ token: String?) -> [String: Any]? {
    guard let token else { return nil }
    let parts = token.split(separator: ".")
    guard parts.count >= 2 else { return nil }
    var payload = String(parts[1])
    payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
    guard let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
