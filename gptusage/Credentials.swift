import Foundation

struct ChatGPTCredential: Codable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var idToken: String?
    var accountID: String?
    var email: String?
    var clientID: String
    var expiresAt: Date?

    var accountKey: String {
        // Keep the legacy Keychain item name stable when loading an existing entry.
        accountID?.nonBlank ?? email?.nonBlank ?? clientID
    }
}

enum ChatGPTCredentialError: LocalizedError {
    case accountMismatch
    case identityMissing
    case authFileMissing
    case authFileInvalid
    case keychainFailure(Int32)
    case callbackPortUnavailable
    case callbackInvalid
    case callbackTimedOut
    case browserUnavailable
    case loginCancelled
    case tokenExchangeFailed(Int)
    case tokenResponseInvalid

    var errorDescription: String? { message(chinese: true) }

    func message(chinese: Bool) -> String {
        if !chinese {
            switch self {
            case .accountMismatch: return "You signed in to a different account. Choose the original account or add a new one."
            case .identityMissing: return "The account could not be identified. Try signing in again."
            case .authFileMissing: return "No local Codex sign-in found."
            case .authFileInvalid: return "The local Codex credential could not be read."
            case .keychainFailure: return "Unable to access the macOS Keychain."
            case .callbackPortUnavailable: return "Port 1455 is unavailable. Close other Codex sign-in windows and try again."
            case .callbackInvalid: return "Invalid authorization response. Try again."
            case .callbackTimedOut: return "Browser sign-in timed out. Try again."
            case .browserUnavailable: return "Could not open your default browser."
            case .loginCancelled: return "Sign-in cancelled."
            case let .tokenExchangeFailed(status): return "Sign-in failed (HTTP \(status))."
            case .tokenResponseInvalid: return "The server did not return a valid credential."
            }
        }
        switch self {
        case .accountMismatch:
            return "登录的账号与原账号不一致。请选择原账号，或通过「添加账号」登录。"
        case .identityMissing:
            return "无法确认账号身份，请重新登录。"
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
    let fileURL: URL

    init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        fileURL = homeDirectory.appendingPathComponent(".codex/auth.json")
    }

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
        let url = fileURL

        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ChatGPTCredentialError.authFileMissing
        }

        do {
            let data = try Data(contentsOf: url)
            let auth = try JSONDecoder().decode(AuthFile.self, from: data)
            let token = auth.tokens
            guard token.accessToken.nonBlank != nil else {
                throw ChatGPTCredentialError.authFileInvalid
            }

            let claims = AccountClaims(token.idToken)
            let accessClaims = AccountClaims(token.accessToken)
            return ChatGPTCredential(
                accessToken: token.accessToken,
                refreshToken: token.refreshToken,
                idToken: token.idToken,
                accountID: token.accountID?.nonBlank ?? claims.accountID ?? accessClaims.accountID,
                email: claims.email ?? accessClaims.email,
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
