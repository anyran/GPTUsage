import Foundation
import Testing
@testable import gptusage

struct OAuthProtocolTests {
    private func parse(_ query: String, path: String = "/auth/callback", host: String = "localhost:1455", method: String = "GET") -> OAuthCallback {
        OAuthCallback.parse("\(method) \(path)?\(query) HTTP/1.1\r\nHost: \(host)\r\n\r\n", port: 1455, state: "expected")
    }

    @Test func onlyMatchingCallbackCompletesLogin() {
        #expect(parse("state=expected&code=a%2Bb&client_id=other") == .authorized("a+b"))
        #expect(parse("state=expected&error=access_denied") == .denied)
        #expect(parse("state=expected&error=server_error") == .failed)
        #expect(parse("state=wrong&error=access_denied") == .ignored)
    }

    @Test func ignoresMalformedOrUnrelatedTraffic() {
        let query = "state=expected&code=valid"
        #expect(parse(query, path: "/favicon.ico") == .ignored)
        #expect(parse(query, host: "other.invalid") == .ignored)
        #expect(parse(query, method: "POST") == .ignored)
        for value in ["code=a", "state=expected", "state=expected&code=", "state=expired&code=a",
                      query + "&state=expected", query + "&code=b", query + "&error=access_denied"] {
            #expect(parse(value) == .ignored)
        }
    }

    @Test func metadataSupportsBase64URLAndMissingClaims() {
        let json = #"{"email":"a+test@unit.invalid","https://api.openai.com/auth":{"chatgpt_account_id":"abc"},"name":"🔍"}"#
        let payload = Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let metadata = AccountClaims("header.\(payload).signature")
        #expect(metadata.accountID == "abc")
        #expect(metadata.email == "a+test@unit.invalid")
        #expect(AccountClaims("invalid").accountID == nil)
        #expect(AccountClaims(nil).email == nil)
    }

    @Test func formEncodingPreservesLiteralPlusAndDelimiters() throws {
        let data = try #require(formEncoded(["code": "a+b &c=d"]))
        #expect(String(decoding: data, as: UTF8.self) == "code=a%2Bb%20%26c%3Dd")
    }
}
