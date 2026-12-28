import Foundation

/// Account requests never share persistent cookies, credentials or cached responses
/// with other sessions. A redirect must not forward a token or its form body.
private nonisolated final class AccountRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct ChatGPTTransport {
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        return URLSession(configuration: configuration, delegate: AccountRedirectPolicy(), delegateQueue: nil)
    }()

    var send: @MainActor (URLRequest) async throws -> (Data, URLResponse) = { request in
        try await session.data(for: request)
    }

    func exchange(code: String, verifier: String, redirectURI: String, clientID: String) async throws -> ChatGPTCredential {
        let token = try await requestToken([
            "grant_type": "authorization_code",
            "client_id": clientID,
            "code": code,
            "code_verifier": verifier,
            "redirect_uri": redirectURI
        ])
        let claims = AccountClaims(token.idToken)
        let accessClaims = AccountClaims(token.accessToken)
        return ChatGPTCredential(
            accessToken: token.accessToken,
            refreshToken: token.refreshToken?.nonBlank,
            idToken: token.idToken?.nonBlank,
            accountID: claims.accountID ?? accessClaims.accountID,
            email: claims.email ?? accessClaims.email,
            clientID: clientID,
            expiresAt: Date().addingTimeInterval(token.expiresIn ?? 3600)
        )
    }

    func refresh(_ credential: ChatGPTCredential, using refreshToken: String) async throws -> ChatGPTCredential {
        let token: OAuthTokenResponse
        do {
            token = try await requestToken([
                "grant_type": "refresh_token",
                "client_id": credential.clientID,
                "refresh_token": refreshToken
            ])
        } catch let ChatGPTCredentialError.tokenExchangeFailed(status) {
            throw ChatGPTUsageError.httpStatus(status)
        } catch ChatGPTCredentialError.tokenResponseInvalid {
            throw ChatGPTUsageError.invalidResponse
        }
        var fresh = credential
        fresh.accessToken = token.accessToken
        fresh.refreshToken = token.refreshToken?.nonBlank ?? credential.refreshToken
        fresh.idToken = token.idToken?.nonBlank ?? credential.idToken
        fresh.expiresAt = Date().addingTimeInterval(token.expiresIn ?? 3600)
        return fresh
    }

    private func requestToken(_ fields: [String: String]) async throws -> OAuthTokenResponse {
        var request = URLRequest(url: URL(string: "https://auth.openai.com/oauth/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formEncoded(fields)
        let (data, response) = try await send(request)
        guard let http = response as? HTTPURLResponse else {
            throw ChatGPTCredentialError.tokenResponseInvalid
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ChatGPTCredentialError.tokenExchangeFailed(http.statusCode)
        }
        guard let token = try? JSONDecoder().decode(OAuthTokenResponse.self, from: data),
              token.accessToken.nonBlank != nil else { throw ChatGPTCredentialError.tokenResponseInvalid }
        return token
    }
}
