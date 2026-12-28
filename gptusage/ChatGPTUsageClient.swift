import Foundation

struct ChatGPTUsageSnapshot {
    let email: String?
    let accountID: String?
    let planType: String?
    let fiveHourUsed: Double?
    let fiveHourResetDate: Date?
    let weeklyUsed: Double?
    let weeklyResetDate: Date?
    let primaryWindowSeconds: Double?
    let primaryResetDate: Date?
    let hasFiveHourWindow: Bool
}

enum ChatGPTUsageError: LocalizedError {
    case httpStatus(Int)
    case invalidResponse
    case noUsageWindows

    var errorDescription: String? {
        switch self {
        case let .httpStatus(status):
            if status == 401 || status == 403 {
                return "ChatGPT 拒绝了当前登录态，请重新连接账号。"
            }
            return "ChatGPT 用量接口返回 HTTP \(status)。"
        case .invalidResponse:
            return "ChatGPT 用量接口返回格式无法识别。"
        case .noUsageWindows:
            return "当前账号没有返回五小时或周用量窗口。"
        }
    }
}

struct ChatGPTUsageClient {
    static let usageURL = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    var transport = ChatGPTTransport()

    private struct UsagePayload: Decodable {
        let email: String?
        let accountID: String?
        let planType: String?
        let rateLimit: RateLimit?

        enum CodingKeys: String, CodingKey {
            case email
            case accountID = "account_id"
            case planType = "plan_type"
            case rateLimit = "rate_limit"
        }
    }

    private struct RateLimit: Decodable {
        let primaryWindow: UsageWindow?
        let secondaryWindow: UsageWindow?

        enum CodingKeys: String, CodingKey {
            case primaryWindow = "primary_window"
            case secondaryWindow = "secondary_window"
        }
    }

    fileprivate struct UsageWindow: Decodable {
        let limitWindowSeconds: Double?
        let usedPercent: Double?
        let resetAt: Double?
        let resetAfterSeconds: Double?

        enum CodingKeys: String, CodingKey {
            case limitWindowSeconds = "limit_window_seconds"
            case usedPercent = "used_percent"
            case resetAt = "reset_at"
            case resetAfterSeconds = "reset_after_seconds"
        }
    }

    func refreshIfNeeded(_ credential: ChatGPTCredential) async throws -> ChatGPTCredential {
        guard let expiresAt = credential.expiresAt, expiresAt.timeIntervalSinceNow <= 60 else {
            return credential
        }
        guard let refreshToken = credential.refreshToken?.nonBlank else { return credential }
        return try await transport.refresh(credential, using: refreshToken)
    }

    func fetch(using credential: ChatGPTCredential) async throws -> ChatGPTUsageSnapshot {
        var request = URLRequest(url: Self.usageURL)
        request.httpMethod = "GET"
        request.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let accountID = credential.accountID, !accountID.isEmpty {
            request.setValue(accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
        }

        let (data, response) = try await transport.send(request)
        guard let http = response as? HTTPURLResponse else {
            throw ChatGPTUsageError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ChatGPTUsageError.httpStatus(http.statusCode)
        }

        return try Self.decodeUsage(data, credential: credential)
    }

    static func decodeUsage(_ data: Data, credential: ChatGPTCredential, now: Date = .now) throws -> ChatGPTUsageSnapshot {
        let payload: UsagePayload
        do {
            payload = try JSONDecoder().decode(UsagePayload.self, from: data)
        } catch {
            throw ChatGPTUsageError.invalidResponse
        }

        let windows = [payload.rateLimit?.primaryWindow, payload.rateLimit?.secondaryWindow].compactMap { $0 }
        let measured = windows.filter { normalizedPercent($0.usedPercent) != nil }
        let fiveHour = measured.first { window in
            guard let seconds = window.limitWindowSeconds else { return false }
            return seconds.rounded() == 18_000 || (windows.count == 1 && (14_400...21_600).contains(seconds))
        }
        let weekly = measured.first { $0.limitWindowSeconds?.rounded() == 604_800 }
        // A missing percentage or an unfamiliar interval is not 100% remaining.
        guard let primary = fiveHour ?? weekly else { throw ChatGPTUsageError.noUsageWindows }
        let fiveReset = fiveHour.flatMap { resetDate($0, now: now) }
        let weekReset = weekly.flatMap { resetDate($0, now: now) }

        return ChatGPTUsageSnapshot(
            email: payload.email?.nonBlank ?? credential.email,
            accountID: payload.accountID?.nonBlank ?? credential.accountID,
            planType: payload.planType,
            fiveHourUsed: normalizedPercent(fiveHour?.usedPercent),
            fiveHourResetDate: fiveReset,
            weeklyUsed: normalizedPercent(weekly?.usedPercent),
            weeklyResetDate: weekReset,
            primaryWindowSeconds: primary.limitWindowSeconds,
            primaryResetDate: fiveHour == nil ? weekReset : fiveReset,
            hasFiveHourWindow: fiveHour != nil
        )
    }
}

private func normalizedPercent(_ value: Double?) -> Double? {
    guard let value, value.isFinite, (0...100).contains(value) else { return nil }
    return value
}

private func resetDate(_ window: ChatGPTUsageClient.UsageWindow, now: Date) -> Date? {
    if let resetAt = window.resetAt, resetAt > 0, resetAt <= Date.distantFuture.timeIntervalSince1970 {
        return Date(timeIntervalSince1970: resetAt)
    }
    if let resetAfter = window.resetAfterSeconds, resetAfter > 0, resetAfter <= Date.distantFuture.timeIntervalSince(now) {
        return now.addingTimeInterval(resetAfter)
    }
    return nil
}
