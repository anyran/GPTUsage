import Foundation

/// Parse only a complete loopback HTTP request. Unrelated requests (including a
/// browser's favicon request) must never consume the one pending sign-in.
nonisolated enum OAuthCallback: Equatable {
    case authorized(String)
    case denied
    case failed
    case ignored

    static func parse(_ request: String, port: UInt16, state: String) -> Self {
        let lines = request.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ")
        guard parts.count == 3, parts[0] == "GET", parts[2].hasPrefix("HTTP/1."),
              parts[1].hasPrefix("/auth/callback?"),
              let components = URLComponents(string: String(parts[1])),
              components.path == "/auth/callback", components.fragment == nil
        else { return .ignored }

        let hosts = lines.dropFirst().filter { $0.lowercased().hasPrefix("host:") }
        guard hosts.count == 1,
              hosts[0].dropFirst(5).trimmingCharacters(in: .whitespaces).lowercased() == "localhost:\(port)"
        else { return .ignored }

        var values: [String: String] = [:]
        for item in components.queryItems ?? [] where ["state", "code", "error"].contains(item.name) {
            guard values[item.name] == nil else { return .ignored }
            values[item.name] = item.value ?? ""
        }
        guard !state.isEmpty, values["state"] == state else { return .ignored }
        if let error = values["error"] {
            guard values["code"] == nil else { return .ignored }
            return error == "access_denied" ? .denied : .failed
        }
        guard let code = values["code"], !code.isEmpty else { return .ignored }
        return .authorized(code)
    }
}

nonisolated struct OAuthTokenResponse: Decodable {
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

/// Metadata for matching local records, never proof of a successful sign-in.
nonisolated struct AccountClaims {
    let accountID: String?
    let email: String?

    init(_ token: String?) {
        var claims: [String: Any] = [:]
        if let parts = token?.split(separator: ".", omittingEmptySubsequences: false), parts.count == 3 {
            var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
            if let data = Data(base64Encoded: payload),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                claims = object
            }
        }
        let auth = claims["https://api.openai.com/auth"] as? [String: Any]
        let profile = claims["https://api.openai.com/profile"] as? [String: Any]
        accountID = (auth?["chatgpt_account_id"] as? String)?.nonBlank
        email = (profile?["email"] as? String)?.nonBlank ?? (claims["email"] as? String)?.nonBlank
    }
}

extension String {
    nonisolated var nonBlank: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

nonisolated func formEncoded(_ values: [String: String]) -> Data? {
    var components = URLComponents()
    components.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
    // In application/x-www-form-urlencoded a literal "+" would decode to a space.
    return components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
}
