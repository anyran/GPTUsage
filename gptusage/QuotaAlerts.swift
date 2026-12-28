import Combine
import Foundation

struct QuotaAlertPreferences: Codable, Equatable {
    static let choices = [20, 10, 5]
    var enabled = false
    var thresholds = Set(choices)
    var recovery = true
    var includeName = false
}

struct QuotaAlert: Equatable {
    enum Kind: Equatable {
        case low(Int)
        case restored
    }

    let window: UsageWindowKind
    let kind: Kind
    let remaining: Double
    let reset: Date

    func message(name: String?, language: AppLanguage) -> (title: String, body: String) {
        let zh = language.usesChinese
        let label = window == .fiveHour ? (zh ? "五小时额度" : "5-hour quota") : (zh ? "每周额度" : "Weekly quota")
        let percent = Int(remaining.rounded(.down))
        let amount = remaining > 0 && percent == 0 ? "<1%" : "\(percent)%"
        let title: String
        switch kind {
        case .low: title = zh ? "\(label)剩余 \(amount)" : "\(label) · \(amount) left"
        case .restored: title = zh ? "\(label)已恢复" : "\(label) restored"
        }
        let prefix = name.map { "\($0) · " } ?? ""
        let time = reset.formatted(date: .abbreviated, time: .shortened)
        let body = kind == .restored
            ? (zh ? "当前剩余 \(amount)" : "\(amount) remaining")
            : (zh ? "预计于 \(time) 重置" : "Resets \(time)")
        return (prefix + title, body)
    }
}

/// One baseline per account/window, independent of the optional chart history.
/// Store no account names, credentials or notification content in the ledger.
struct QuotaAlertLedger: Codable {
    private struct Baseline: Codable {
        var reset: Date
        var remaining: Double
        var reached: Set<Int>
    }
    private var baselines: [String: Baseline] = [:]

    mutating func remove(_ id: UUID) {
        baselines = baselines.filter { !$0.key.hasPrefix(id.uuidString + ".") }
    }

    mutating func evaluate(_ snapshot: ChatGPTUsageSnapshot, accountID: UUID,
                           preferences: QuotaAlertPreferences, now: Date = .now) -> [QuotaAlert] {
        guard preferences.enabled else { return [] }
        var result: [QuotaAlert] = []
        for window in UsageWindowKind.allCases {
            let five = window == .fiveHour
            let key = accountID.uuidString + "." + window.rawValue
            guard (!five || snapshot.hasFiveHourWindow),
                  let used = five ? snapshot.fiveHourUsed : snapshot.weeklyUsed,
                  used.isFinite, (0...100).contains(used),
                  let reset = five ? snapshot.fiveHourResetDate : snapshot.weeklyResetDate,
                  reset > now else { continue }

            let remaining = 100 - used
            let reached = Set(QuotaAlertPreferences.choices.filter { remaining <= Double($0) })
            let previous = baselines[key]
            let newWindow = previous.map { $0.reset <= now && reset > $0.reset } ?? false
            // Preserve the original boundary when reset_after_seconds fluctuates by a few seconds.
            var next = Baseline(reset: reset, remaining: remaining, reached: reached)
            if let previous, !newWindow {
                if abs(reset.timeIntervalSince(previous.reset)) < 60 { next.reset = previous.reset }
                next.reached.formUnion(previous.reached)
                let crossed = reached.subtracting(previous.reached).intersection(preferences.thresholds)
                if let threshold = crossed.min() {
                    result.append(QuotaAlert(window: window, kind: .low(threshold), remaining: remaining, reset: reset))
                }
            } else if let previous, preferences.recovery, remaining > previous.remaining {
                // The clock passing a reset alone does not confirm any capacity returned.
                result.append(QuotaAlert(window: window, kind: .restored, remaining: remaining, reset: reset))
            }
            baselines[key] = next
        }
        return result
    }
}

enum QuotaPermission: Equatable {
    case notRequested, allowed, denied, unavailable
}

@MainActor
protocol QuotaNotificationSending {
    func permission() async -> QuotaPermission
    func requestPermission() async throws -> Bool
    func deliver(id: String, title: String, body: String) async throws
    func remove(ids: [String])
}

@MainActor
final class QuotaAlerts: ObservableObject {
    @Published private(set) var preferences: QuotaAlertPreferences
    @Published private(set) var permission: QuotaPermission = .notRequested
    @Published private(set) var requesting = false
    @Published private(set) var deliveryFailed = false
    private let defaults: UserDefaults?
    private let sender: any QuotaNotificationSending
    private var ledger: QuotaAlertLedger
    private let settingsKey = "quotaNotifications.preferences"
    private let ledgerKey = "quotaNotifications.windows"
    private var deliveries: [String: Task<Void, Never>] = [:]

    init(defaults: UserDefaults?, sender: any QuotaNotificationSending) {
        self.defaults = defaults
        self.sender = sender
        preferences = defaults?.data(forKey: settingsKey).flatMap { try? JSONDecoder().decode(QuotaAlertPreferences.self, from: $0) }
            ?? QuotaAlertPreferences()
        ledger = defaults?.data(forKey: ledgerKey).flatMap { try? JSONDecoder().decode(QuotaAlertLedger.self, from: $0) }
            ?? QuotaAlertLedger()
    }

    func checkPermission() async {
        guard !requesting else { return }
        let status = await sender.permission()
        if !requesting { permission = status }
    }

    func setEnabled(_ enabled: Bool) async {
        guard !requesting else { return }
        requesting = true
        defer { requesting = false }
        if enabled {
            permission = await sender.permission()
            if permission == .notRequested {
                do { permission = try await sender.requestPermission() ? .allowed : .denied }
                catch { permission = .unavailable }
            }
            guard permission == .allowed else { return }
        }
        guard enabled != preferences.enabled else { return }
        preferences.enabled = enabled
        deliveryFailed = false
        ledger = QuotaAlertLedger()
        for task in deliveries.values { task.cancel() }
        deliveries.removeAll()
        persist()
    }

    func setThreshold(_ percent: Int, enabled: Bool) {
        guard QuotaAlertPreferences.choices.contains(percent) else { return }
        if enabled { preferences.thresholds.insert(percent) } else { preferences.thresholds.remove(percent) }
        persist()
    }

    func setRecovery(_ enabled: Bool) {
        preferences.recovery = enabled
        persist()
    }

    func setIncludeName(_ enabled: Bool) {
        preferences.includeName = enabled
        persist()
    }

    func observe(_ snapshot: ChatGPTUsageSnapshot, account: UsageAccount, language: AppLanguage) {
        guard preferences.enabled else { return }
        let alerts = ledger.evaluate(snapshot, accountID: account.id, preferences: preferences)
        persist()
        for alert in alerts {
            let message = alert.message(name: preferences.includeName ? account.displayName : nil, language: language)
            let id = notificationID(account.id, alert.window)
            deliveries[id]?.cancel()
            deliveries[id] = Task { [weak self] in
                guard let self, !Task.isCancelled else { return }
                let status = await sender.permission()
                guard !Task.isCancelled, preferences.enabled else { return }
                permission = status
                guard status == .allowed else { return }
                do {
                    try await sender.deliver(id: id, title: message.title, body: message.body)
                    if !Task.isCancelled { deliveryFailed = false }
                } catch {
                    if !Task.isCancelled { deliveryFailed = true }
                }
            }
        }
    }

    func waitForDelivery() async {
        for task in deliveries.values { await task.value }
    }

    func remove(_ accountID: UUID) {
        ledger.remove(accountID)
        let ids = UsageWindowKind.allCases.map { notificationID(accountID, $0) }
        for id in ids { deliveries.removeValue(forKey: id)?.cancel() }
        if preferences.enabled { sender.remove(ids: ids) }
        persist()
    }

    private func notificationID(_ accountID: UUID, _ kind: UsageWindowKind) -> String {
        "usage.\(accountID.uuidString).\(kind.rawValue)"
    }

    private func persist() {
        defaults?.set(try? JSONEncoder().encode(preferences), forKey: settingsKey)
        defaults?.set(try? JSONEncoder().encode(ledger), forKey: ledgerKey)
    }
}
