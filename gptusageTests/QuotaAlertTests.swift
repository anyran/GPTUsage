import Foundation
import Testing
@testable import gptusage

@MainActor
private final class TestNotifications: QuotaNotificationSending {
    var status = QuotaPermission.notRequested
    var allow = true
    var requests = 0
    var messages: [String] = []
    var removed: [String] = []

    func permission() async -> QuotaPermission { status }
    func requestPermission() async throws -> Bool {
        requests += 1
        status = allow ? .allowed : .denied
        return allow
    }
    func deliver(id: String, title: String, body: String) async throws {
        messages.append(title + body)
    }
    func remove(ids: [String]) { removed += ids }
}

@MainActor
struct QuotaAlertTests {
    private let id = UUID()
    private let now = Date(timeIntervalSince1970: 1_900_000_000)
    private var enabled: QuotaAlertPreferences { QuotaAlertPreferences(enabled: true) }

    private func snapshot(_ five: Double?, _ weekly: Double? = nil, reset: Date? = nil) -> ChatGPTUsageSnapshot {
        let end = reset ?? now.addingTimeInterval(3600)
        return ChatGPTUsageSnapshot(
            email: nil, accountID: nil, planType: nil, fiveHourUsed: five,
            fiveHourResetDate: five == nil ? nil : end, weeklyUsed: weekly,
            weeklyResetDate: weekly == nil ? nil : end.addingTimeInterval(86400),
            primaryWindowSeconds: nil, primaryResetDate: end, hasFiveHourWindow: five != nil
        )
    }

    @Test func firstSyncSeedsAndSkippedThresholdsProduceOneMostUrgentAlert() throws {
        var ledger = QuotaAlertLedger()
        #expect(ledger.evaluate(snapshot(20), accountID: id, preferences: enabled, now: now).isEmpty)
        let alerts = ledger.evaluate(snapshot(96), accountID: id, preferences: enabled, now: now)
        #expect(alerts.map(\.kind) == [.low(5)])
        let saved = try JSONEncoder().encode(ledger)
        var restored = try JSONDecoder().decode(QuotaAlertLedger.self, from: saved)
        for used in [96.0, 79, 80, 91, 98] {
            #expect(restored.evaluate(snapshot(used), accountID: id, preferences: enabled, now: now).isEmpty)
        }
    }

    @Test func accountsAndWindowKindsHaveIndependentThresholds() {
        var ledger = QuotaAlertLedger()
        let other = UUID()
        _ = ledger.evaluate(snapshot(71, 60), accountID: id, preferences: enabled, now: now)
        _ = ledger.evaluate(snapshot(nil, 76), accountID: other, preferences: enabled, now: now)
        let low = ledger.evaluate(snapshot(80, 92), accountID: id, preferences: enabled, now: now)
        #expect(low.map(\.window) == [.fiveHour, .weekly])
        #expect(low.map(\.kind) == [.low(20), .low(10)])
        let weekly = ledger.evaluate(snapshot(nil, 85), accountID: other, preferences: enabled, now: now)
        #expect(weekly.map(\.window) == [.weekly])
        ledger.remove(id)
        #expect(ledger.evaluate(snapshot(100, 100), accountID: id, preferences: enabled, now: now).isEmpty)
    }

    @Test func recoveryNeedsConfirmedIncreaseAfterResetAndRearmsThresholds() {
        var ledger = QuotaAlertLedger()
        _ = ledger.evaluate(snapshot(70), accountID: id, preferences: enabled, now: now)
        _ = ledger.evaluate(snapshot(100), accountID: id, preferences: enabled, now: now)
        let later = now.addingTimeInterval(3601)
        // A stale server response and a missing window do not confirm recovery.
        #expect(ledger.evaluate(snapshot(0), accountID: id, preferences: enabled, now: later).isEmpty)
        #expect(ledger.evaluate(snapshot(nil), accountID: id, preferences: enabled, now: later).isEmpty)
        let newReset = later.addingTimeInterval(18_000)
        let recovered = snapshot(9, reset: newReset)
        #expect(ledger.evaluate(recovered, accountID: id, preferences: enabled, now: later).map(\.kind) == [.restored])
        #expect(ledger.evaluate(recovered, accountID: id, preferences: enabled, now: later).isEmpty)
        let low = ledger.evaluate(snapshot(96, reset: newReset), accountID: id, preferences: enabled, now: later)
        #expect(low.map(\.kind) == [.low(5)])
    }

    @Test func weeklyOnlyRecoveryAndDisabledOptions() {
        var ledger = QuotaAlertLedger()
        var options = enabled
        options.thresholds = [5]
        _ = ledger.evaluate(snapshot(nil, 78), accountID: id, preferences: options, now: now)
        #expect(ledger.evaluate(snapshot(nil, 91), accountID: id, preferences: options, now: now).isEmpty)
        let later = now.addingTimeInterval(100_000)
        let restored = ledger.evaluate(snapshot(nil, 3, reset: later), accountID: id, preferences: options, now: later)
        #expect(restored.map(\.window) == [.weekly])
        #expect(restored.map(\.kind) == [.restored])
        options.recovery = false
        let next = later.addingTimeInterval(100_000)
        #expect(ledger.evaluate(snapshot(nil, 0, reset: next), accountID: id, preferences: options, now: next).isEmpty)
    }

    @Test func permissionsAreOptInAndDenialIsRespected() async {
        let sender = TestNotifications()
        sender.allow = false
        let alerts = QuotaAlerts(defaults: nil, sender: sender)
        await alerts.checkPermission()
        #expect(sender.requests == 0)
        #expect(!alerts.preferences.enabled)
        await alerts.setEnabled(true)
        #expect(alerts.permission == .denied)
        #expect(!alerts.preferences.enabled)
        await alerts.setEnabled(true)
        #expect(sender.requests == 1)
        sender.status = .allowed
        await alerts.setEnabled(true)
        #expect(alerts.preferences.enabled)
        #expect(!alerts.preferences.includeName)
    }

    @Test func notificationDeliveryIsPrivateAndPreferencesPersist() async throws {
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let sender = TestNotifications()
        let alerts = QuotaAlerts(defaults: defaults, sender: sender)
        let account = UsageAccount(displayName: "Private Name", email: "account@unit.invalid", fiveHourUsed: 60, resetDate: now)
        await alerts.setEnabled(true)
        alerts.setThreshold(20, enabled: false)
        let reset = Date.now.addingTimeInterval(3600)
        alerts.observe(snapshot(60, reset: reset), account: account, language: .english)
        alerts.observe(snapshot(92, reset: reset), account: account, language: .english)
        await alerts.waitForDelivery()
        #expect(sender.messages.count == 1)
        #expect(sender.messages.first?.contains("8%") == true)
        #expect(sender.messages.first?.contains("Private Name") == false)
        #expect(sender.messages.first?.contains(account.email) == false)
        let afterRestart = QuotaAlerts(defaults: defaults, sender: sender)
        #expect(afterRestart.preferences.thresholds == [10, 5])
        afterRestart.observe(snapshot(92, reset: reset), account: account, language: .english)
        await afterRestart.waitForDelivery()
        #expect(sender.messages.count == 1)
        afterRestart.remove(account.id)
        #expect(sender.removed.count == 2)
    }
}
