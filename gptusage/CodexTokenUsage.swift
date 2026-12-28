import Foundation

nonisolated struct CodexTokenUsage: Codable, Equatable {
    var inputTokens: Int64 = 0
    var cachedInputTokens: Int64 = 0
    var cacheWriteInputTokens: Int64 = 0
    var nonCachedInputTokens: Int64 = 0
    var outputTokens: Int64 = 0
    var reasoningOutputTokens: Int64 = 0
    var totalTokens: Int64 = 0
    var eventCount: Int = 0
    var lastEventAt: Date?
    var lastModel: String?
    var firstTokenLatencyMilliseconds: Double?
    var generationDurationMilliseconds: Double?
    /// Number of completed Codex turns that contributed first-token timing.
    /// This is kept separately so averages remain correct when deltas are merged.
    var firstTokenLatencySampleCount: Int = 0
    var byModel: [String: CodexModelTokenUsage] = [:]

    nonisolated init() {}

    nonisolated mutating func add(_ delta: CodexTokenUsage) {
        inputTokens += delta.inputTokens
        cachedInputTokens += delta.cachedInputTokens
        cacheWriteInputTokens += delta.cacheWriteInputTokens
        nonCachedInputTokens += delta.nonCachedInputTokens
        outputTokens += delta.outputTokens
        reasoningOutputTokens += delta.reasoningOutputTokens
        totalTokens += delta.totalTokens
        eventCount += delta.eventCount
        if delta.eventCount > 0 {
            if (delta.lastEventAt ?? .distantPast) >= (lastEventAt ?? .distantPast) {
                lastModel = delta.lastModel ?? "unknown"
            }
            if delta.byModel.isEmpty {
                let model = delta.lastModel ?? "unknown"
                byModel[model, default: CodexModelTokenUsage()].add(delta)
            } else {
                for (model, totals) in delta.byModel {
                    byModel[model, default: CodexModelTokenUsage()].merge(totals)
                }
            }
        }
        if let value = delta.firstTokenLatencyMilliseconds {
            let incomingCount = max(delta.firstTokenLatencySampleCount, 1)
            let existingCount = max(firstTokenLatencySampleCount, 0)
            let existingValue = firstTokenLatencyMilliseconds ?? 0
            firstTokenLatencyMilliseconds = (existingValue * Double(existingCount) + value * Double(incomingCount))
                / Double(existingCount + incomingCount)
            firstTokenLatencySampleCount = existingCount + incomingCount
        }
        if let value = delta.generationDurationMilliseconds {
            generationDurationMilliseconds = (generationDurationMilliseconds ?? 0) + value
        }
        if let eventDate = delta.lastEventAt, eventDate > (lastEventAt ?? .distantPast) {
            lastEventAt = eventDate
        }
    }

    var outputTokensPerSecond: Double? {
        guard let duration = generationDurationMilliseconds, duration > 0 else { return nil }
        return Double(outputTokens) / (duration / 1_000)
    }

    /// Ratio of input tokens served from the prompt cache.
    var cacheHitRatio: Double? {
        guard inputTokens > 0 else { return nil }
        return min(max(Double(cachedInputTokens) / Double(inputTokens), 0), 1)
    }

    var estimatedAPICostUSD: Double? {
        guard !byModel.isEmpty else { return nil }
        var total = 0.0
        var foundPricing = false
        for (model, usage) in byModel {
            guard let pricing = CodexAPIPricing.forModel(model) else { continue }
            foundPricing = true
            total += Double(usage.nonCachedInputTokens) * pricing.inputPerMillion / 1_000_000
            total += Double(usage.cachedInputTokens) * pricing.cachedInputPerMillion / 1_000_000
            total += Double(usage.cacheWriteInputTokens) * pricing.cacheWritePerMillion / 1_000_000
            total += Double(usage.outputTokens) * pricing.outputPerMillion / 1_000_000
        }
        return foundPricing ? total : nil
    }

    var modelBreakdown: [CodexModelUsageSummary] {
        byModel
            .map { CodexModelUsageSummary(model: $0.key, usage: $0.value) }
            .sorted {
                if $0.usage.totalTokens == $1.usage.totalTokens {
                    return $0.model.localizedCaseInsensitiveCompare($1.model) == .orderedAscending
                }
                return $0.usage.totalTokens > $1.usage.totalTokens
            }
    }
}

nonisolated struct CodexModelTokenUsage: Codable, Equatable {
    var inputTokens: Int64 = 0
    var cachedInputTokens: Int64 = 0
    var cacheWriteInputTokens: Int64 = 0
    var nonCachedInputTokens: Int64 = 0
    var outputTokens: Int64 = 0
    var eventCount: Int = 0

    private enum CodingKeys: String, CodingKey {
        case inputTokens
        case cachedInputTokens
        case cacheWriteInputTokens
        case nonCachedInputTokens
        case outputTokens
        case eventCount
    }

    nonisolated init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        inputTokens = try values.decodeIfPresent(Int64.self, forKey: .inputTokens) ?? 0
        cachedInputTokens = try values.decodeIfPresent(Int64.self, forKey: .cachedInputTokens) ?? 0
        cacheWriteInputTokens = try values.decodeIfPresent(Int64.self, forKey: .cacheWriteInputTokens) ?? 0
        nonCachedInputTokens = try values.decodeIfPresent(Int64.self, forKey: .nonCachedInputTokens) ?? 0
        outputTokens = try values.decodeIfPresent(Int64.self, forKey: .outputTokens) ?? 0
        eventCount = try values.decodeIfPresent(Int.self, forKey: .eventCount) ?? 0
    }

    nonisolated mutating func add(_ usage: CodexTokenUsage) {
        inputTokens += usage.inputTokens
        cachedInputTokens += usage.cachedInputTokens
        cacheWriteInputTokens += usage.cacheWriteInputTokens
        nonCachedInputTokens += usage.nonCachedInputTokens
        outputTokens += usage.outputTokens
        eventCount += usage.eventCount
    }

    mutating func merge(_ totals: Self) {
        inputTokens += totals.inputTokens
        cachedInputTokens += totals.cachedInputTokens
        cacheWriteInputTokens += totals.cacheWriteInputTokens
        nonCachedInputTokens += totals.nonCachedInputTokens
        outputTokens += totals.outputTokens
        eventCount += totals.eventCount
    }

    var totalTokens: Int64 {
        inputTokens + outputTokens
    }

    var cacheHitRatio: Double? {
        guard inputTokens > 0 else { return nil }
        return min(max(Double(cachedInputTokens) / Double(inputTokens), 0), 1)
    }
}

nonisolated struct CodexModelUsageSummary: Identifiable, Equatable {
    let model: String
    let usage: CodexModelTokenUsage

    var id: String { model }

    var estimatedAPICostUSD: Double? {
        guard let pricing = CodexAPIPricing.forModel(model) else { return nil }
        return Double(usage.nonCachedInputTokens) * pricing.inputPerMillion / 1_000_000
            + Double(usage.cachedInputTokens) * pricing.cachedInputPerMillion / 1_000_000
            + Double(usage.cacheWriteInputTokens) * pricing.cacheWritePerMillion / 1_000_000
            + Double(usage.outputTokens) * pricing.outputPerMillion / 1_000_000
    }
}

private nonisolated struct CodexAPIPricing {
    let inputPerMillion: Double
    let cachedInputPerMillion: Double
    let cacheWritePerMillion: Double
    let outputPerMillion: Double

    static func forModel(_ model: String) -> CodexAPIPricing? {
        let normalized = model.lowercased()
        if normalized.contains("gpt-6.3-astra") {
            return CodexAPIPricing(inputPerMillion: 8, cachedInputPerMillion: 0.4, cacheWritePerMillion: 10, outputPerMillion: 40)
        }
        if normalized.contains("gpt-6.2-sol") || normalized.contains("gpt-6.1-sol") {
            return CodexAPIPricing(inputPerMillion: 2, cachedInputPerMillion: 0.1, cacheWritePerMillion: 2.5, outputPerMillion: 10)
        }
        if normalized.contains("gpt-6.1-terra") {
            return CodexAPIPricing(inputPerMillion: 1, cachedInputPerMillion: 0.05, cacheWritePerMillion: 1.25, outputPerMillion: 5)
        }
        if normalized.contains("gpt-6-luna") {
            return CodexAPIPricing(inputPerMillion: 0.1, cachedInputPerMillion: 0.01, cacheWritePerMillion: 0.125, outputPerMillion: 0.5)
        }
        return nil
    }
}

/// Observe just the metadata of one file, including the inode so that an
/// atomic replacement is detected even with identical size and modification time.
nonisolated struct CodexFileStamp: Equatable {
    let number: UInt64
    let size: UInt64
    let modified: Date

    static func read(_ file: URL) -> Self? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let modified = attributes[.modificationDate] as? Date else { return nil }
        return Self(number: (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0,
                    size: (attributes[.size] as? NSNumber)?.uint64Value ?? 0, modified: modified)
    }
}

nonisolated struct CodexTokenScanResult {
    let delta: CodexTokenUsage
    let latestRowID: Int64
    let days: [Date: CodexTokenUsage]
}

private nonisolated struct SessionTotals {
    var total = CodexTokenUsage()
    var days: [Date: CodexTokenUsage] = [:]
}

/// Only aggregate counts are cached. No JSONL lines, prompts or assistant text.
nonisolated struct CodexTokenCache {
    fileprivate var entries: [URL: (stamp: CodexFileStamp, totals: SessionTotals)] = [:]
    fileprivate var calendar: Calendar?
    private(set) var filesRead = 0
    fileprivate mutating func didReadFile() { filesRead += 1 }
}

actor CodexTokenIndex {
    private let reader: CodexTokenUsageReader
    private var cache = CodexTokenCache()

    init(reader: CodexTokenUsageReader = CodexTokenUsageReader()) { self.reader = reader }

    func scan(since rowID: Int64) -> CodexTokenScanResult? {
        reader.scan(since: rowID, calendar: .current, cache: &cache)
    }
}

nonisolated struct CodexTokenUsageReader {
    private let sessionsDirectories: [URL]

    nonisolated init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let codexDirectory = homeDirectory.appendingPathComponent(".codex", isDirectory: true)
        sessionsDirectories = [
            codexDirectory.appendingPathComponent("sessions", isDirectory: true),
            codexDirectory.appendingPathComponent("archived_sessions", isDirectory: true)
        ]
    }

    func scan(since rowID: Int64, calendar: Calendar = .current) -> CodexTokenScanResult? {
        var cache = CodexTokenCache()
        return scan(since: rowID, calendar: calendar, cache: &cache)
    }

    func scan(since rowID: Int64, calendar: Calendar, cache: inout CodexTokenCache) -> CodexTokenScanResult? {
        // A time-zone change can move an event to another local day.
        if cache.calendar != calendar {
            cache.entries.removeAll()
            cache.calendar = calendar
        }
        let files = sessionFiles()
        let present = Set(files)
        cache.entries = cache.entries.filter { present.contains($0.key) }
        guard !files.isEmpty else { return nil }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        var total = CodexTokenUsage()
        var days: [Date: CodexTokenUsage] = [:]
        for file in files {
            guard let stamp = CodexFileStamp.read(file) else { continue }
            let totals: SessionTotals
            if let saved = cache.entries[file], saved.stamp == stamp {
                totals = saved.totals
            } else {
                cache.didReadFile()
                guard let parsed = parse(file, calendar: calendar, fractional: fractional, plain: plain) else { continue }
                totals = parsed
                cache.entries[file] = (stamp, parsed)
            }
            total.add(totals.total)
            for (day, usage) in totals.days { days[day, default: CodexTokenUsage()].add(usage) }
        }
        return CodexTokenScanResult(delta: total, latestRowID: rowID, days: days)
    }

    private func parse(_ file: URL, calendar: Calendar, fractional: ISO8601DateFormatter,
                       plain: ISO8601DateFormatter) -> SessionTotals? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let lines = data.split(separator: 10)
        // Only root sessions have a reliable user-thread marker.
        guard let firstLine = lines.first,
              let firstObject = jsonObject(from: firstLine),
              let meta = firstObject["payload"] as? [String: Any],
              meta["thread_source"] as? String == "user"
        else { return SessionTotals() }

        var result = SessionTotals()
        var turnOutputTokens: [String: Int64] = [:]
        var timingByTurn: [String: (ttft: Double, duration: Double)] = [:]

        for line in lines.dropFirst() {
            guard let object = jsonObject(from: line),
                  let type = object["type"] as? String,
                  let payload = object["payload"] as? [String: Any]
            else { continue }

            if type == "token_usage_record" {
                guard let usage = payload["usage"] as? [String: Any] else { continue }
                var event = CodexTokenUsage()
                event.inputTokens = integerValue(usage["input_tokens"])
                event.cachedInputTokens = integerValue(usage["cached_input_tokens"])
                event.cacheWriteInputTokens = integerValue(usage["cache_write_input_tokens"])
                event.nonCachedInputTokens = max(0, event.inputTokens - event.cachedInputTokens - event.cacheWriteInputTokens)
                event.outputTokens = integerValue(usage["output_tokens"])
                event.reasoningOutputTokens = integerValue(usage["reasoning_output_tokens"])
                event.totalTokens = usage["total_tokens"] == nil
                    ? event.inputTokens + event.outputTokens : integerValue(usage["total_tokens"])
                event.lastModel = payload["model"] as? String
                event.eventCount = 1
                if let text = object["timestamp"] as? String,
                   let date = fractional.date(from: text) ?? plain.date(from: text) {
                    event.lastEventAt = date
                    result.days[calendar.startOfDay(for: date), default: CodexTokenUsage()].add(event)
                }
                result.total.add(event)

                if let turnID = payload["turn_id"] as? String {
                    turnOutputTokens[turnID, default: 0] += event.outputTokens
                }
            } else if type == "event_msg",
                      payload["type"] as? String == "task_complete",
                      let turnID = payload["turn_id"] as? String,
                      let ttft = doubleValue(payload["time_to_first_token_ms"]),
                      let duration = doubleValue(payload["duration_ms"]),
                      turnOutputTokens[turnID, default: 0] > 0 {
                timingByTurn[turnID] = (ttft: ttft, duration: duration)
            }
        }

        // A task_complete record is emitted after its token_usage_record entries.
        // Apply completed-turn timings after the first pass so the scanner remains
        // correct even when the app starts while a turn is being written.
        var ttftTotal = 0.0
        var durationTotal = 0.0
        for timing in timingByTurn.values {
            ttftTotal += timing.ttft
            durationTotal += timing.duration
        }
        if !timingByTurn.isEmpty {
            result.total.firstTokenLatencyMilliseconds = ttftTotal / Double(timingByTurn.count)
            result.total.firstTokenLatencySampleCount = timingByTurn.count
            result.total.generationDurationMilliseconds = durationTotal
        }

        return result
    }

    nonisolated private func sessionFiles() -> [URL] {
        let manager = FileManager.default
        var result: [URL] = []
        for directory in sessionsDirectories {
            guard let enumerator = manager.enumerator(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "jsonl" {
                result.append(url)
            }
        }
        return result.sorted { $0.path < $1.path }
    }

    private func jsonObject(from line: Data) -> [String: Any]? {
        guard let object = try? JSONSerialization.jsonObject(with: line),
              let dictionary = object as? [String: Any]
        else { return nil }
        return dictionary
    }

    nonisolated private func integerValue(_ value: Any?) -> Int64 {
        if let value = value as? Int64 { return value }
        if let value = value as? Int { return Int64(value) }
        if let value = value as? NSNumber { return value.int64Value }
        if let value = value as? String { return Int64(value) ?? 0 }
        return 0
    }

    nonisolated private func doubleValue(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }
}
