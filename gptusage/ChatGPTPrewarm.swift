import Foundation

struct ChatGPTPrewarmClient {
    /// ChatGPT-login Codex route. This is intentionally kept separate from the
    /// OpenAI Platform API route because ChatGPT OAuth credentials are not API keys.
    static let endpoint = URL(string: "https://chatgpt.com/backend-api/codex/responses")!

    struct Result {
        let requestID: String?
        let outputTokens: Int64?
    }

    func send(using credential: ChatGPTCredential, model: String) async throws -> Result {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let accountID = credential.accountID, !accountID.isEmpty {
            request.setValue(accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
        }

        let body: [String: Any] = [
            "model": model,
            "instructions": "Reply with OK.",
            "input": [[
                "role": "user",
                "content": [["type": "input_text", "text": "OK"]]
            ]],
            "max_output_tokens": 1,
            "store": false,
            "stream": true
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await ChatGPTTransport.session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ChatGPTUsageError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ChatGPTUsageError.httpStatus(http.statusCode)
        }

        let requestID = http.value(forHTTPHeaderField: "x-request-id")
        var responseID: String?
        var outputTokens: Int64?
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard payload != "[DONE]", let data = payload.data(using: .utf8) else { continue }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            responseID = (json["id"] as? String) ?? responseID
            if let usage = json["usage"] as? [String: Any],
               let value = (usage["output_tokens"] as? NSNumber)?.int64Value {
                outputTokens = value
            }
        }
        return Result(requestID: requestID ?? responseID, outputTokens: outputTokens)
    }
}
