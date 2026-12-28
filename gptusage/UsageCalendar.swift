import Foundation

/// Use calendar boundaries instead of 86,400-second steps across daylight saving changes.
struct UsageMonth {
    let start: Date
    let end: Date
    let dates: [Date]
    let leadingEmptyDays: Int
    let activeDays: Int
    let maxTokens: Int64
    let totals: CodexTokenUsage

    init(containing date: Date, days: [Date: CodexTokenUsage], calendar: Calendar) {
        let interval = calendar.dateInterval(of: .month, for: date)
        let first = interval?.start ?? calendar.startOfDay(for: date)
        start = first
        end = interval?.end ?? first
        leadingEmptyDays = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 0
        dates = (0..<count).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: first).map { calendar.startOfDay(for: $0) }
        }
        var total = CodexTokenUsage()
        var active = 0
        var peak: Int64 = 0
        for day in dates {
            guard let usage = days[day], usage.eventCount > 0 else { continue }
            total.add(usage)
            active += 1
            peak = max(peak, usage.totalTokens)
        }
        totals = total
        activeDays = active
        maxTokens = peak
    }

    func selectedDay(inAdjacentMonth offset: Int, days: [Date: CodexTokenUsage], calendar: Calendar) -> Date {
        guard let adjacent = calendar.date(byAdding: .month, value: offset, to: start) else { return start }
        let month = UsageMonth(containing: adjacent, days: days, calendar: calendar)
        return month.dates.last { (days[$0]?.eventCount ?? 0) > 0 } ?? month.start
    }

    static func change(from previous: CodexTokenUsage?, to current: CodexTokenUsage) -> Double? {
        guard let last = previous?.totalTokens, last > 0 else { return nil }
        return (Double(current.totalTokens) / Double(last) - 1) * 100
    }
}

extension CodexTokenUsage {
    var hasUnpricedModels: Bool {
        modelBreakdown.contains { $0.estimatedAPICostUSD == nil }
    }
}
