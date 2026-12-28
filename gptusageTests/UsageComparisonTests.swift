import Foundation
import Testing
@testable import gptusage

@MainActor
struct UsageComparisonTests {
    let now = Date(timeIntervalSince1970: 1_900_000_000)

    private func account(_ email: String, five: Double?, week: Double, resetsIn seconds: Double) -> UsageAccount {
        let reset = now.addingTimeInterval(seconds)
        return UsageAccount(displayName: email, email: email, fiveHourUsed: five ?? 0,
                            resetDate: reset, weeklyUsed: week, weeklyResetDate: five == nil ? reset : reset.addingTimeInterval(7 * 86400),
                            hasFiveHourWindow: five != nil)
    }

    @Test func mostRemainingUsesTheMostRestrictiveReportedWindow() {
        let a = account("a", five: 1, week: 98, resetsIn: 600)
        let b = account("b", five: nil, week: 25, resetsIn: 300)
        let c = account("c", five: 35, week: 5, resetsIn: 30)
        #expect(ComparisonOrder.allowance.sorted([a, b, c], now: now).map(\.email) == ["b", "c", "a"])
        #expect(ComparisonOrder.reset.sorted([a, b, c], now: now).map(\.email) == ["c", "b", "a"])
        #expect(ComparisonOrder.name.sorted([c, b, a], now: now).map(\.email) == ["a", "b", "c"])
        #expect(b.comparisonWindow(.fiveHour) == nil)
        #expect(b.comparisonWindow(.weekly)?.remaining == 75)
    }

    @Test func missingWindowOrResetIsNotFabricated() throws {
        var a = account("a", five: 53, week: 0, resetsIn: 300)
        a.reportedWindows = [.fiveHour]
        a.hasPrimaryReset = false
        let decoded = try JSONDecoder().decode(UsageAccount.self, from: JSONEncoder().encode(a))
        #expect(decoded.comparisonWindow(.weekly) == nil)
        #expect(decoded.comparisonWindow(.fiveHour)?.remaining == 47)
        #expect(decoded.nextReset(after: now) == nil)
        a.reportedWindows = []
        #expect(a.lowestRemaining == nil)
    }

    @Test func resetOrderSkipsExpiredDates() {
        let expired = account("a", five: nil, week: 86, resetsIn: -1)
        let current = account("b", five: 3, week: 23, resetsIn: 1)
        #expect(ComparisonOrder.reset.sorted([expired, current], now: now).first?.id == current.id)
    }
}
