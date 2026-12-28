import Foundation

struct ComparisonWindow: Equatable {
    let remaining: Double
    let reset: Date?
}

extension UsageAccount {
    func comparisonWindow(_ kind: UsageWindowKind) -> ComparisonWindow? {
        if let reportedWindows, !reportedWindows.contains(kind) { return nil }
        switch kind {
        case .fiveHour:
            guard hasFiveHourWindow else { return nil }
            return ComparisonWindow(remaining: remainingPercent, reset: hasPrimaryReset == false ? nil : resetDate)
        case .weekly:
            // Legacy snapshots did not distinguish an absent weekly value from zero.
            guard reportedWindows != nil || isWeeklyOnly || weeklyResetDate != nil else { return nil }
            return ComparisonWindow(remaining: 100 - weeklyUsedPercent, reset: weeklyResetDate)
        }
    }

    var lowestRemaining: Double? {
        UsageWindowKind.allCases.compactMap { comparisonWindow($0)?.remaining }.min()
    }

    func nextReset(after now: Date) -> Date? {
        UsageWindowKind.allCases.compactMap { comparisonWindow($0)?.reset }.filter { $0 > now }.min()
    }
}

enum ComparisonOrder: Hashable {
    case allowance, reset, name

    func sorted(_ accounts: [UsageAccount], now: Date) -> [UsageAccount] {
        accounts.sorted { lhs, rhs in
            switch self {
            case .allowance:
                let a = lhs.lowestRemaining ?? -1
                let b = rhs.lowestRemaining ?? -1
                if a != b { return a > b }
            case .reset:
                let a = lhs.nextReset(after: now) ?? .distantFuture
                let b = rhs.nextReset(after: now) ?? .distantFuture
                if a != b { return a < b }
            case .name: break
            }
            let order = lhs.email.localizedCaseInsensitiveCompare(rhs.email)
            return order == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : order == .orderedAscending
        }
    }
}
