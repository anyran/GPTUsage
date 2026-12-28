import Foundation
import Testing
@testable import gptusage

@MainActor
struct UsageCalendarTests {
    private func calendar(_ identifier: String) throws -> Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = try #require(TimeZone(identifier: identifier))
        value.firstWeekday = 2
        return value
    }

    private func root(_ home: URL, archived: Bool = false) throws -> URL {
        let folder = home.appendingPathComponent(archived ? ".codex/archived_sessions" : ".codex/sessions")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("test.jsonl")
    }

    private let metadata = #"{"type":"session_meta","payload":{"thread_source":"user","id":"root"}}"#

    private func event(_ date: String, model: String = "gpt-6.3-astra", input: Int = 100, output: Int = 20) -> String {
        """
        {"timestamp":"\(date)","type":"token_usage_record","payload":{"model":"\(model)","usage":{"input_tokens":\(input),"output_tokens":\(output),"total_tokens":\(input + output)}}}
        """
    }

    @Test func fileAndMonthTotalsPreservePerModelGroupsAndPricing() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let current = try root(home)
        let archived = try root(home, archived: true)
        let rows = [metadata, event("2026-12-26T10:12:00.000Z"), event("2026-12-26T11:00:00Z", model: "gpt-6-luna"),
                    event("2026-12-27T09:00:00Z", model: "unknown-model"), event("undated")]
        try rows.joined(separator: "\n").write(to: current, atomically: true, encoding: .utf8)
        try [metadata, event("2026-12-25T05:00:00Z"), "{"].joined(separator: "\n").write(to: archived, atomically: true, encoding: .utf8)
        let reader = CodexTokenUsageReader(homeDirectory: home)
        let utc = try calendar("UTC")
        let result = try #require(reader.scan(since: 0, calendar: utc))
        #expect(result.delta.eventCount == 5)
        #expect(result.delta.totalTokens == 600)
        #expect(result.delta.lastModel == "unknown-model")
        #expect(result.days.count == 3)
        let first = try #require(result.days.keys.min())
        let month = UsageMonth(containing: first, days: result.days, calendar: utc)
        #expect(month.activeDays == 3)
        #expect(month.totals.totalTokens == 480)
        #expect(month.maxTokens == 240)
        #expect(month.totals.byModel["gpt-6.3-astra"]?.eventCount == 2)
        #expect(month.totals.byModel["gpt-6-luna"]?.eventCount == 1)
        #expect(month.totals.hasUnpricedModels)
        let estimate = try #require(month.totals.estimatedAPICostUSD)
        let astra = 2.0 * (100 * 8 + 20 * 40)
        let luna = 100.0 * 0.1 + 20.0 * 0.5
        #expect(abs(estimate - (astra + luna) / 1_000_000) < 0.0000001)
        let second = try #require(utc.date(byAdding: .day, value: 1, to: first))
        let usage = try #require(result.days[second])
        #expect(UsageMonth.change(from: result.days[first], to: usage) == 100)
        #expect(UsageMonth.change(from: nil, to: usage) == nil)
    }

    @Test func cachedFilesAreReusedReplacedRegroupedAndRemoved() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let file = try root(home)
        let rows = [metadata, event("2026-12-31T15:59:59Z"), event("2026-12-31T16:00:00Z")]
        try rows.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        let reader = CodexTokenUsageReader(homeDirectory: home)
        let utc = try calendar("UTC")
        let china = try calendar("Asia/Shanghai")
        var cache = CodexTokenCache()
        let first = reader.scan(since: 0, calendar: utc, cache: &cache)
        let next = reader.scan(since: 0, calendar: utc, cache: &cache)
        #expect(cache.filesRead == 1)
        #expect(first?.days.count == 1)
        #expect(next?.days == first?.days)
        let local = try #require(reader.scan(since: 0, calendar: china, cache: &cache))
        #expect(cache.filesRead == 2)
        #expect(local.days.count == 2)
        let last = try #require(local.days.keys.max())
        #expect(china.component(.year, from: last) == 2027)
        let january = UsageMonth(containing: last, days: local.days, calendar: china)
        #expect(january.totals.totalTokens == 120)
        #expect(january.selectedDay(inAdjacentMonth: -1, days: local.days, calendar: china) == local.days.keys.min())
        try [metadata, event("2027-01-02T02:00:00Z", input: 1)].joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        let replaced = reader.scan(since: 0, calendar: china, cache: &cache)
        #expect(cache.filesRead == 3)
        #expect(replaced?.delta.totalTokens == 21)
        try FileManager.default.removeItem(at: file)
        let empty = reader.scan(since: 0, calendar: china, cache: &cache)
        #expect(empty == nil)
    }

    @Test func monthGridUsesLocalBoundariesForLeapYearsAndDaylightSavingTime() throws {
        let la = try calendar("America/Los_Angeles")
        let marchDate = try #require(la.date(from: DateComponents(year: 2024, month: 3, day: 13)))
        let march = UsageMonth(containing: marchDate, days: [:], calendar: la)
        #expect(march.dates.count == 31)
        #expect(march.leadingEmptyDays == 4)
        #expect(march.dates[10].timeIntervalSince(march.dates[9]) == 23 * 3600)
        #expect(march.dates.allSatisfy { $0 == la.startOfDay(for: $0) })
        let previous = march.selectedDay(inAdjacentMonth: -1, days: [:], calendar: la)
        #expect(UsageMonth(containing: previous, days: [:], calendar: la).dates.count == 29)
        let november = try #require(la.date(from: DateComponents(year: 2024, month: 11, day: 1)))
        let fall = UsageMonth(containing: november, days: [:], calendar: la)
        #expect(fall.dates[3].timeIntervalSince(fall.dates[2]) == 25 * 3600)
    }

    @Test func childSessionsNeverContributeToTheCalendar() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let file = try root(home)
        let rows = [metadata.replacingOccurrences(of: "user", with: "subagent"), event("2026-12-26T10:00:00Z")]
        try rows.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        let result = try #require(CodexTokenUsageReader(homeDirectory: home).scan(since: 0))
        #expect(result.delta.eventCount == 0)
        #expect(result.days.isEmpty)
    }
}
