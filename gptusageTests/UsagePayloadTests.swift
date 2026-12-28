import Foundation
import Testing
@testable import gptusage

@MainActor
struct UsagePayloadTests {
    private let now = Date(timeIntervalSince1970: 1_900_000_000)

    @Test func bothWindowsAreMatchedByDurationInEitherOrder() throws {
        let data = Data("""
            {"email":" ", "account_id":"", "rate_limit":{
              "primary_window":{"used_percent":12,"limit_window_seconds":604800,"reset_after_seconds":54000},
              "secondary_window":{"used_percent":34,"limit_window_seconds":18000,"reset_after_seconds":3600}
            }}
            """.utf8)
        let credential = SessionFixture().credential()
        let snapshot = try ChatGPTUsageClient.decodeUsage(data, credential: credential, now: now)
        #expect(snapshot.hasFiveHourWindow)
        #expect(snapshot.fiveHourUsed == 34)
        #expect(snapshot.weeklyUsed == 12)
        #expect(snapshot.fiveHourResetDate == now.addingTimeInterval(3600))
        #expect(snapshot.primaryResetDate == snapshot.fiveHourResetDate)
        #expect(snapshot.weeklyResetDate == now.addingTimeInterval(54000))
        #expect(snapshot.accountID == credential.accountID)
        #expect(snapshot.email == credential.email)
    }

    @Test func unusableWindowCannotInventUnusedQuota() throws {
        let credential = SessionFixture().credential()
        for details in [
            #"{"used_percent":10,"limit_window_seconds":3600}"#,
            #"{"limit_window_seconds":18000}"#,
            #"{"used_percent":-1,"limit_window_seconds":604800}"#,
            #"{"used_percent":100,"limit_window_seconds":1e30}"#
        ] {
            let data = Data("{\"rate_limit\":{\"primary_window\":\(details)}}".utf8)
            do {
                _ = try ChatGPTUsageClient.decodeUsage(data, credential: credential)
                Issue.record("Unusable quota window was accepted")
            } catch ChatGPTUsageError.noUsageWindows { }
        }
    }

    @Test func validWeeklyMeasurementWithMissingResetKeepsRealPercentageOnly() throws {
        let json = """
            {"rate_limit":{
                "primary_window":{"limit_window_seconds":18000},
                "secondary_window":{"used_percent":22,"limit_window_seconds":604800}
            }}
            """
        let fixture = SessionFixture()
        let credential = fixture.credential()
        let snapshot = try ChatGPTUsageClient.decodeUsage(Data(json.utf8), credential: credential)
        let store = UsageStore(defaults: nil, sessions: fixture.makeSessions())
        let account = store.apply(snapshot, session: AccountSession(oauth: credential))
        #expect(account.remainingPercent == 78)
        #expect(account.comparisonWindow(.fiveHour) == nil)
        #expect(account.comparisonWindow(.weekly)?.reset == nil)
        #expect(account.timeUntilReset(language: .chinese) == "—")
        #expect(usageForecast(account: account, scope: .current) == nil)
        #expect(account.history.isEmpty)
    }
}
