//
//  gptusageTests.swift
//  gptusageTests
//
import Testing
import Foundation
@testable import gptusage

@MainActor
struct gptusageTests {

    @MainActor
    @Test func offlineStoreStartsEmptyAndIgnoresRefresh() async {
        let store = UsageStore(defaults: nil)
        #expect(store.accounts.isEmpty)
        #expect(store.selectedAccount == nil)
        #expect(!store.automaticRefreshEnabled)
        #expect(store.prewarmTimes.isEmpty)
        await store.refreshLiveUsage()
        #expect(store.lastSync == nil)
        #expect(store.codexTokenUsage.eventCount == 0)
        #expect(store.accounts.isEmpty)
    }

    @Test func forecastReportsExhaustionBeforeReset() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let account = UsageAccount(
            displayName: "Plus",
            email: "plus@unit-test.invalid",
            fiveHourUsed: 60,
            resetDate: start.addingTimeInterval(5 * 3600),
            history: [
                UsageHistoryPoint(timestamp: start.addingTimeInterval(3600), fiveHourUsed: 30, weeklyUsed: 0),
                UsageHistoryPoint(timestamp: start.addingTimeInterval(7200), fiveHourUsed: 60, weeklyUsed: 0)
            ]
        )
        let forecast = try #require(usageForecast(account: account, scope: .current))
        #expect(forecast.exhaustsBeforeReset)
        #expect(forecast.exhaustionDate == start.addingTimeInterval(12_000))
        #expect(forecast.lineEndDate == forecast.exhaustionDate)
        #expect(forecast.endPercent == 100)
        #expect(forecast.summary(language: .chinese).contains("预计用完"))
    }

    @Test func tokenUsageIsGroupedByRequestModel() {
        var total = CodexTokenUsage()

        var luna = CodexTokenUsage()
        luna.lastModel = "gpt-6-luna"
        luna.inputTokens = 100
        luna.outputTokens = 20
        luna.totalTokens = 120
        luna.eventCount = 1
        total.add(luna)

        var sol = CodexTokenUsage()
        sol.lastModel = "gpt-6.2-sol"
        sol.inputTokens = 40
        sol.outputTokens = 10
        sol.totalTokens = 50
        sol.eventCount = 1
        total.add(sol)

        #expect(total.modelBreakdown.count == 2)
        #expect(total.modelBreakdown.first?.model == "gpt-6-luna")
        #expect(total.modelBreakdown.first?.usage.totalTokens == 120)
        #expect(total.modelBreakdown.first?.usage.eventCount == 1)
    }

    @Test func chineseResetTimeUsesDaysAndChineseGrammar() {
        let account = UsageAccount(
            displayName: "Test",
            email: "test@unit-test.invalid",
            fiveHourUsed: 0,
            resetDate: Date.now.addingTimeInterval(2 * 24 * 60 * 60 + 3 * 60 * 60)
        )

        let value = account.timeUntilReset(language: .chinese)
        #expect(value.contains("天"))
        #expect(!value.contains("in"))
    }

    @Test func weeklyOnlyAccountDoesNotExposeFiveHourWindow() {
        let account = UsageAccount(
            displayName: "Pro",
            email: "pro@unit-test.invalid",
            plan: "Pro",
            fiveHourUsed: 0,
            resetDate: Date.now.addingTimeInterval(6 * 24 * 60 * 60),
            weeklyUsed: 35,
            weeklyResetDate: Date.now.addingTimeInterval(6 * 24 * 60 * 60),
            hasFiveHourWindow: false,
            primaryWindowSeconds: 7 * 24 * 60 * 60
        )

        #expect(account.isWeeklyOnly)
        #expect(account.usedPercent == 35)
        #expect(account.primaryWindowKind == .weekly)
    }

    @Test func resetCandidateMatchesExhaustedWeeklyWindow() {
        let reset = ResetOpportunitySnapshot(
            availableCount: 1,
            coveredWindows: [.weekly],
            expiresAt: Date.now.addingTimeInterval(2 * 60 * 60),
            lastChecked: .now,
            source: "official-usage",
            message: nil
        )
        let account = UsageAccount(
            displayName: "Plus",
            email: "plus@unit-test.invalid",
            fiveHourUsed: 15,
            resetDate: Date.now.addingTimeInterval(2 * 60 * 60),
            weeklyUsed: 100,
            weeklyResetDate: Date.now.addingTimeInterval(5 * 24 * 60 * 60),
            resetOpportunity: reset
        )

        #expect(account.resetCandidateReason == "周额度已用完")
    }

    @Test func resetCandidateUsesThirtyMinuteExpiryRule() {
        let reset = ResetOpportunitySnapshot(
            availableCount: 1,
            coveredWindows: [.weekly],
            expiresAt: Date.now.addingTimeInterval(20 * 60),
            lastChecked: .now,
            source: "official-usage",
            message: nil
        )
        let account = UsageAccount(
            displayName: "Plus",
            email: "plus@unit-test.invalid",
            fiveHourUsed: 0,
            resetDate: Date.now.addingTimeInterval(2 * 60 * 60),
            weeklyUsed: 1,
            weeklyResetDate: Date.now.addingTimeInterval(5 * 24 * 60 * 60),
            resetOpportunity: reset
        )

        #expect(account.resetCandidateReason == "重置机会将在 30 分钟内到期")
    }

    @Test func forecastUsesWindowRateWhenRecentSamplesAreFlat() {
        let reset = Date.now.addingTimeInterval(4 * 60 * 60)
        let start = reset.addingTimeInterval(-5 * 60 * 60)
        let history = [
            UsageHistoryPoint(timestamp: start.addingTimeInterval(60 * 60), fiveHourUsed: 10, weeklyUsed: 0),
            UsageHistoryPoint(timestamp: start.addingTimeInterval(2 * 60 * 60), fiveHourUsed: 10, weeklyUsed: 0)
        ]
        let account = UsageAccount(
            displayName: "Plus",
            email: "plus@unit-test.invalid",
            fiveHourUsed: 10,
            resetDate: reset,
            history: history
        )

        let projection = projectedUsageEndPercent(account: account, scope: .current) ?? 0
        #expect(projection > 10)
    }

    @Test func forecastReportsWindowEndWhenUsageWillNotReachFull() {
        let reset = Date.now.addingTimeInterval(4 * 60 * 60)
        let start = reset.addingTimeInterval(-5 * 60 * 60)
        let history = [
            UsageHistoryPoint(timestamp: start.addingTimeInterval(30 * 60), fiveHourUsed: 1, weeklyUsed: 0),
            UsageHistoryPoint(timestamp: start.addingTimeInterval(45 * 60), fiveHourUsed: 1, weeklyUsed: 0)
        ]
        let account = UsageAccount(
            displayName: "Plus",
            email: "plus@unit-test.invalid",
            fiveHourUsed: 1,
            resetDate: reset,
            history: history
        )

        let forecast = usageForecast(account: account, scope: .current)
        #expect(forecast?.exhaustsBeforeReset == false)
        #expect(forecast?.lineEndDate == reset)
        #expect(forecast.map { $0.summary(language: .chinese).contains("周期结束时剩余") } == true)
    }

    @Test func jsonlReaderUsesRootSessionAndKeepsAstraModel() throws {
        let fileManager = FileManager.default
        let home = fileManager.temporaryDirectory.appendingPathComponent("gptusage-reader-\(UUID().uuidString)")
        let sessions = home.appendingPathComponent(".codex/sessions/2026/12/26", isDirectory: true)
        let childSessions = home.appendingPathComponent(".codex/sessions/2026/12/26-child", isDirectory: true)
        try fileManager.createDirectory(at: sessions, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: childSessions, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: home) }

        let root = """
        {"timestamp":"2026-12-26T10:00:00.000Z","type":"session_meta","payload":{"thread_source":"user","id":"root"}}
        {"timestamp":"2026-12-26T10:00:01.000Z","type":"token_usage_record","payload":{"thread_id":"root","turn_id":"turn-1","model":"gpt-6.3-astra","usage":{"input_tokens":100,"cached_input_tokens":25,"output_tokens":20,"reasoning_output_tokens":4,"total_tokens":120}}}
        {"timestamp":"2026-12-26T10:00:02.000Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"turn-1","time_to_first_token_ms":300,"duration_ms":2000}}
        """
        let child = """
        {"timestamp":"2026-12-26T10:00:00.000Z","type":"session_meta","payload":{"thread_source":"subagent","id":"child"}}
        {"timestamp":"2026-12-26T10:00:01.000Z","type":"token_usage_record","payload":{"thread_id":"child","turn_id":"turn-2","model":"gpt-6-luna","usage":{"input_tokens":999,"output_tokens":999,"total_tokens":1998}}}
        """
        try root.write(to: sessions.appendingPathComponent("root.jsonl"), atomically: true, encoding: .utf8)
        try child.write(to: childSessions.appendingPathComponent("child.jsonl"), atomically: true, encoding: .utf8)

        let result = try #require(CodexTokenUsageReader(homeDirectory: home).scan(since: 0))
        #expect(result.delta.eventCount == 1)
        #expect(result.delta.lastModel == "gpt-6.3-astra")
        #expect(result.delta.inputTokens == 100)
        #expect(result.delta.outputTokens == 20)
        #expect(result.delta.firstTokenLatencyMilliseconds == 300)
        #expect(result.delta.outputTokensPerSecond == 10)
        #expect(!result.delta.modelBreakdown.contains { $0.model == "gpt-6-luna" })
    }

}
