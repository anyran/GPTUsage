import Foundation
import Testing
@testable import gptusage

/// Only synthetic HTTP responses. The transport closure never opens a network connection.
@MainActor
struct ChatGPTTransportTests {
    private func response(_ request: URLRequest, status: Int = 200, json: String) throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (Data(json.utf8), response)
    }

    private func fields(_ request: URLRequest) throws -> [String: String] {
        let body = try #require(request.httpBody)
        var query = URLComponents()
        query.percentEncodedQuery = String(decoding: body, as: UTF8.self)
        var values: [String: String] = [:]
        for field in query.queryItems ?? [] { values[field.name] = field.value }
        return values
    }

    @Test func exchangeSendsTheOriginalVerifierAndRedirectAndReadsIdentity() async throws {
        let redirect = "http://localhost:1455/auth/callback"
        let transport = ChatGPTTransport { request in
            #expect(request.url?.absoluteString == "https://auth.openai.com/oauth/token")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let parameters = try fields(request)
            #expect(parameters == ["client_id": "fixture", "code": "a+b", "code_verifier": "verifier",
                                   "grant_type": "authorization_code", "redirect_uri": redirect])
            let json = #"{"email":"login@unit.invalid","https://api.openai.com/auth":{"chatgpt_account_id":"fixture-id"}}"#
            let payload = Data(json.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
            return try response(request, json: """
                {"access_token":"fixture-a","refresh_token":"fixture-b","id_token":"head.\(payload).end","expires_in":3600}
                """)
        }
        let credential = try await transport.exchange(code: "a+b", verifier: "verifier", redirectURI: redirect, clientID: "fixture")
        #expect(credential.accountID == "fixture-id")
        #expect(credential.email == "login@unit.invalid")
        #expect(credential.refreshToken == "fixture-b")
        #expect(credential.accessToken == "fixture-a")
        #expect((credential.expiresAt?.timeIntervalSinceNow ?? 0) > 3500)
    }

    @Test func refreshPreservesUnrotatedFieldsAndUsageUsesFreshCredentials() async throws {
        var requests = 0
        let transport = ChatGPTTransport { request in
            requests += 1
            if requests == 1 {
                let body = try fields(request)
                #expect(body["grant_type"] == "refresh_token")
                #expect(body["refresh_token"] == "refresh-only")
                return try response(request, json: #"{"access_token":"new-fixture","expires_in":300}"#)
            }
            #expect(request.url == ChatGPTUsageClient.usageURL)
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer new-fixture")
            #expect(request.value(forHTTPHeaderField: "ChatGPT-Account-Id") == "first")
            return try response(request, json: #"{"rate_limit":{"primary_window":{"used_percent":37,"limit_window_seconds":604800}}}"#)
        }
        var original = SessionFixture().credential()
        original.expiresAt = .distantPast
        original.idToken = "id-fixture"
        let client = ChatGPTUsageClient(transport: transport)
        let updated = try await client.refreshIfNeeded(original)
        #expect(updated.idToken == original.idToken)
        #expect(updated.refreshToken == original.refreshToken)
        #expect(updated.accountID == original.accountID)
        let unchanged = try await client.refreshIfNeeded(updated)
        #expect(unchanged == updated)
        let snapshot = try await client.fetch(using: updated)
        #expect(snapshot.weeklyUsed == 37)
        #expect(requests == 2)
    }

    @Test func unsuccessfulExchangeDoesNotExposeTheResponseOrAcceptEmptyCredentials() async throws {
        for status in [200, 400] {
            let transport = ChatGPTTransport { request in
                try response(request, status: status, json: #"{"access_token":" ","error_description":"private-fixture"}"#)
            }
            do {
                _ = try await transport.exchange(code: "fixture-code", verifier: "fixture", redirectURI: "test", clientID: "unit")
                Issue.record("Invalid response was accepted")
            } catch let error as ChatGPTCredentialError {
                #expect(!error.message(chinese: false).contains("private-fixture"))
                switch error {
                case .tokenResponseInvalid: #expect(status == 200)
                case .tokenExchangeFailed(let value): #expect(value == 400 && status == 400)
                default: Issue.record("Unexpected error")
                }
            }
        }
    }

    @Test func accountSessionDoesNotUsePersistentStores() {
        let configuration = ChatGPTTransport.session.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.urlCredentialStorage == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(!configuration.httpShouldSetCookies)
    }
}
