import Combine
import Foundation

enum UsageWindowKind: String, Codable, CaseIterable {
    case fiveHour
    case weekly
}

struct ResetOpportunitySnapshot: Codable, Equatable {
    var availableCount: Int?
    var coveredWindows: [UsageWindowKind]
    var expiresAt: Date?
    var lastChecked: Date?
    var source: String
    var message: String?

    static let unavailable = ResetOpportunitySnapshot(
        availableCount: nil,
        coveredWindows: [],
        expiresAt: nil,
        lastChecked: nil,
        source: "official-usage",
        message: "官方 Usage 未提供可读取的重置机会数据"
    )

    var isKnown: Bool { availableCount != nil }
    var hasAvailableReset: Bool { (availableCount ?? 0) > 0 }
}

struct UsageHistoryPoint: Identifiable, Codable, Equatable {
    let id: UUID
    let timestamp: Date
    let fiveHourUsed: Double
    let weeklyUsed: Double
    let fiveHourWindowID: String?
    let weeklyWindowID: String?
    let fiveHourResetDate: Date?
    let weeklyResetDate: Date?

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        fiveHourUsed: Double,
        weeklyUsed: Double,
        fiveHourWindowID: String? = nil,
        weeklyWindowID: String? = nil,
        fiveHourResetDate: Date? = nil,
        weeklyResetDate: Date? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.fiveHourUsed = fiveHourUsed
        self.weeklyUsed = weeklyUsed
        self.fiveHourWindowID = fiveHourWindowID
        self.weeklyWindowID = weeklyWindowID
        self.fiveHourResetDate = fiveHourResetDate
        self.weeklyResetDate = weeklyResetDate
    }
}

struct UsageAccount: Identifiable, Codable, Equatable {
    let id: UUID
    var displayName: String
    var email: String
    var plan: String
    var fiveHourUsed: Double
    var fiveHourLimit: Double
    var resetDate: Date
    var weeklyUsed: Double
    var weeklyLimit: Double
    var weeklyResetDate: Date?
    var hasFiveHourWindow: Bool
    var primaryWindowSeconds: Double
    var lastUpdated: Date
    var history: [UsageHistoryPoint]
    var resetOpportunity: ResetOpportunitySnapshot
    var rotationIncluded: Bool
    var prewarmIncluded: Bool
    var resetPolicyEnabled: Bool

    private enum CodingKeys: String, CodingKey {
        case id
        case displayName
        case email
        case plan
        case fiveHourUsed
        case fiveHourLimit
        case resetDate
        case weeklyUsed
        case weeklyLimit
        case weeklyResetDate
        case hasFiveHourWindow
        case primaryWindowSeconds
        case lastUpdated
        case history
        case resetOpportunity
        case rotationIncluded
        case prewarmIncluded
        case resetPolicyEnabled
    }

    init(
        id: UUID = UUID(),
        displayName: String,
        email: String,
        plan: String = "Plus",
        fiveHourUsed: Double,
        fiveHourLimit: Double = 100,
        resetDate: Date,
        weeklyUsed: Double = 0,
        weeklyLimit: Double = 100,
        weeklyResetDate: Date? = nil,
        hasFiveHourWindow: Bool = true,
        primaryWindowSeconds: Double = 5 * 60 * 60,
        lastUpdated: Date = .now,
        history: [UsageHistoryPoint] = [],
        resetOpportunity: ResetOpportunitySnapshot = .unavailable,
        rotationIncluded: Bool = true,
        prewarmIncluded: Bool = false,
        resetPolicyEnabled: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.email = email
        self.plan = plan
        self.fiveHourUsed = fiveHourUsed
        self.fiveHourLimit = fiveHourLimit
        self.resetDate = resetDate
        self.weeklyUsed = weeklyUsed
        self.weeklyLimit = weeklyLimit
        self.weeklyResetDate = weeklyResetDate
        self.hasFiveHourWindow = hasFiveHourWindow
        self.primaryWindowSeconds = primaryWindowSeconds
        self.lastUpdated = lastUpdated
        self.history = history
        self.resetOpportunity = resetOpportunity
        self.rotationIncluded = rotationIncluded
        self.prewarmIncluded = prewarmIncluded
        self.resetPolicyEnabled = resetPolicyEnabled
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        displayName = try values.decode(String.self, forKey: .displayName)
        email = try values.decode(String.self, forKey: .email)
        plan = try values.decode(String.self, forKey: .plan)
        fiveHourUsed = try values.decode(Double.self, forKey: .fiveHourUsed)
        fiveHourLimit = try values.decode(Double.self, forKey: .fiveHourLimit)
        resetDate = try values.decode(Date.self, forKey: .resetDate)
        weeklyUsed = try values.decode(Double.self, forKey: .weeklyUsed)
        weeklyLimit = try values.decode(Double.self, forKey: .weeklyLimit)
        weeklyResetDate = try values.decodeIfPresent(Date.self, forKey: .weeklyResetDate)
        hasFiveHourWindow = try values.decodeIfPresent(Bool.self, forKey: .hasFiveHourWindow) ?? true
        primaryWindowSeconds = try values.decodeIfPresent(Double.self, forKey: .primaryWindowSeconds) ?? (5 * 60 * 60)
        lastUpdated = try values.decode(Date.self, forKey: .lastUpdated)
        history = try values.decodeIfPresent([UsageHistoryPoint].self, forKey: .history) ?? []
        resetOpportunity = try values.decodeIfPresent(ResetOpportunitySnapshot.self, forKey: .resetOpportunity) ?? .unavailable
        rotationIncluded = try values.decodeIfPresent(Bool.self, forKey: .rotationIncluded) ?? true
        prewarmIncluded = try values.decodeIfPresent(Bool.self, forKey: .prewarmIncluded) ?? false
        resetPolicyEnabled = try values.decodeIfPresent(Bool.self, forKey: .resetPolicyEnabled) ?? false
    }

    var usedPercent: Double {
        if hasFiveHourWindow {
            return min(max(fiveHourUsed / max(fiveHourLimit, 1) * 100, 0), 100)
        }
        return weeklyUsedPercent
    }

    var remainingPercent: Double {
        max(0, 100 - usedPercent)
    }

    var weeklyUsedPercent: Double {
        min(max(weeklyUsed / max(weeklyLimit, 1) * 100, 0), 100)
    }

    var primaryResetDate: Date { resetDate }

    var primaryWindowKind: UsageWindowKind {
        hasFiveHourWindow ? .fiveHour : .weekly
    }

    var resetCandidateReason: String? {
        guard resetOpportunity.hasAvailableReset else { return nil }
        let weeklyRemaining = max(0, 100 - weeklyUsedPercent)
        if weeklyRemaining <= 0, resetOpportunity.coveredWindows.contains(.weekly) {
            return "周额度已用完"
        }
        if let expiresAt = resetOpportunity.expiresAt,
           expiresAt.timeIntervalSinceNow <= 30 * 60,
           weeklyRemaining < 100,
           !resetOpportunity.coveredWindows.isEmpty {
            return "重置机会将在 30 分钟内到期"
        }
        return nil
    }

    var pacePercent: Double {
        let window = max(primaryWindowSeconds, 60)
        let start = resetDate.addingTimeInterval(-window)
        let elapsed = min(max(Date.now.timeIntervalSince(start) / window, 0), 1)
        return elapsed * 100
    }

    /// Positive values mean the account is below the expected pace.
    var paceDelta: Double {
        pacePercent - usedPercent
    }

    var timeUntilReset: String {
        timeUntilReset(language: .system)
    }

    func timeUntilReset(language: AppLanguage) -> String {
        let seconds = max(0, Int(resetDate.timeIntervalSinceNow))
        guard seconds > 0 else {
            return language.usesChinese ? "现在" : "now"
        }

        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let days = hours / 24
        let remainingHours = hours % 24
        if language.usesChinese {
            if days > 0 {
                return remainingHours > 0
                    ? "\(days)天\(remainingHours)小时后"
                    : "\(days)天后"
            }
            if hours > 0 {
                return "\(hours)小时\(minutes)分钟后"
            }
            return "\(minutes)分钟后"
        }

        if days > 0 {
            return remainingHours > 0 ? "in \(days)d \(remainingHours)h" : "in \(days)d"
        }
        if hours > 0 {
            return "in \(hours)h \(minutes)m"
        }
        return "in \(minutes)m"
    }

    var isWeeklyOnly: Bool {
        !hasFiveHourWindow
    }
}

private func accountName(for email: String?) -> String {
    guard let email, let name = email.split(separator: "@").first, !name.isEmpty else {
        return "ChatGPT account"
    }
    return String(name)
}

private func displayPlan(_ plan: String?) -> String {
    switch plan?.lowercased() {
    case "plus":
        return "Plus"
    case "pro", "prolite":
        return "Pro"
    case "team", "business":
        return "Business"
    default:
        return plan?.capitalized ?? "ChatGPT"
    }
}

enum LiveSyncState: Equatable {
    case idle
    case loading
    case live
    case needsLogin
    case failed(String)

    var label: String {
        switch self {
        case .idle:
            return "等待同步"
        case .loading:
            return "同步中"
        case .live:
            return "实时数据"
        case .needsLogin:
            return "需要登录"
        case .failed:
            return "同步失败"
        }
    }

    func localizedLabel(language: AppLanguage) -> String {
        switch self {
        case .idle:
            return language.usesChinese ? "等待同步" : "Waiting"
        case .loading:
            return language.usesChinese ? "同步中" : "Syncing"
        case .live:
            return language.usesChinese ? "实时数据" : "Live"
        case .needsLogin:
            return language.usesChinese ? "需要登录" : "Needs login"
        case .failed:
            return language.usesChinese ? "同步失败" : "Failed"
        }
    }
}

@MainActor
final class UsageStore: ObservableObject {
    @Published var accounts: [UsageAccount] {
        didSet { save() }
    }

    @Published var selectedAccountID: UUID? {
        didSet { save() }
    }

    @Published var rotationEnabled: Bool {
        didSet { save() }
    }

    @Published var rotationInterval: Int {
        didSet { save() }
    }

    @Published var prewarmEnabled: Bool {
        didSet { save() }
    }

    @Published var prewarmFirstTime: Date {
        didSet { save() }
    }

    @Published var prewarmSecondTime: Date {
        didSet { save() }
    }

    @Published var prewarmThirdTime: Date {
        didSet { save() }
    }

    /// Daily prewarm slots. An empty list means prewarming is inactive.
    @Published var prewarmTimes: [Date] {
        didSet {
            save()
            startPrewarmScheduler()
        }
    }

    @Published var automaticRefreshEnabled: Bool {
        didSet {
            save()
            startAutomaticRefresh()
        }
    }

    @Published var historyRecordingEnabled: Bool {
        didSet { save() }
    }

    @Published var showAPICostEstimate: Bool {
        didSet { save() }
    }

    @Published var language: AppLanguage {
        didSet {
            defaults?.set(language.rawValue, forKey: "usageStore.language")
        }
    }

    @Published var lastSync: Date?
    @Published var showingAddAccount = false
    @Published private(set) var clock = Date.now
    @Published private(set) var syncState: LiveSyncState = .idle
    @Published private(set) var isRefreshing = false
    @Published private(set) var codexTokenUsage = CodexTokenUsage()
    @Published private(set) var prewarmStatus = ""
    @Published private(set) var resetStatus = ""
    @Published private(set) var resetCandidateAccountID: UUID? = nil

    private let defaults: UserDefaults?
    private let defaultsKey = "usageStore.v2"
    private let usageClient = ChatGPTUsageClient()
    private let prewarmClient = ChatGPTPrewarmClient()
    private let credentialStore = ChatGPTCredentialStore()
    private let codexTokenReader = CodexTokenUsageReader()
    private var codexLastRowID: Int64 = 0
    private var rotationTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var prewarmTask: Task<Void, Never>?
    private var prewarmLastRun: [String: Date] = [:]

    private struct Persisted: Codable {
        var accounts: [UsageAccount]
        var selectedAccountID: UUID?
        var rotationEnabled: Bool
        var rotationInterval: Int
        var codexTokenUsage: CodexTokenUsage
        var codexLastRowID: Int64
        var codexTelemetrySourceVersion: Int
        var prewarmEnabled: Bool
        var prewarmFirstTime: Date
        var prewarmSecondTime: Date
        var prewarmThirdTime: Date
        var prewarmTimes: [Date]?
        var prewarmLastRun: [String: Date]
        var automaticRefreshEnabled: Bool
        var historyRecordingEnabled: Bool
        var showAPICostEstimate: Bool

        init(
            accounts: [UsageAccount],
            selectedAccountID: UUID?,
            rotationEnabled: Bool,
            rotationInterval: Int,
            codexTokenUsage: CodexTokenUsage,
            codexLastRowID: Int64,
            codexTelemetrySourceVersion: Int,
            prewarmEnabled: Bool,
            prewarmFirstTime: Date,
            prewarmSecondTime: Date,
            prewarmThirdTime: Date,
            prewarmTimes: [Date],
            prewarmLastRun: [String: Date],
            automaticRefreshEnabled: Bool,
            historyRecordingEnabled: Bool,
            showAPICostEstimate: Bool
        ) {
            self.accounts = accounts
            self.selectedAccountID = selectedAccountID
            self.rotationEnabled = rotationEnabled
            self.rotationInterval = rotationInterval
            self.codexTokenUsage = codexTokenUsage
            self.codexLastRowID = codexLastRowID
            self.codexTelemetrySourceVersion = codexTelemetrySourceVersion
            self.prewarmEnabled = prewarmEnabled
            self.prewarmFirstTime = prewarmFirstTime
            self.prewarmSecondTime = prewarmSecondTime
            self.prewarmThirdTime = prewarmThirdTime
            self.prewarmTimes = prewarmTimes
            self.prewarmLastRun = prewarmLastRun
            self.automaticRefreshEnabled = automaticRefreshEnabled
            self.historyRecordingEnabled = historyRecordingEnabled
            self.showAPICostEstimate = showAPICostEstimate
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            accounts = try values.decode([UsageAccount].self, forKey: .accounts)
            selectedAccountID = try values.decodeIfPresent(UUID.self, forKey: .selectedAccountID)
            rotationEnabled = try values.decodeIfPresent(Bool.self, forKey: .rotationEnabled) ?? false
            rotationInterval = try values.decodeIfPresent(Int.self, forKey: .rotationInterval) ?? 15
            codexTokenUsage = try values.decodeIfPresent(CodexTokenUsage.self, forKey: .codexTokenUsage) ?? CodexTokenUsage()
            codexLastRowID = try values.decodeIfPresent(Int64.self, forKey: .codexLastRowID) ?? 0
            codexTelemetrySourceVersion = try values.decodeIfPresent(Int.self, forKey: .codexTelemetrySourceVersion) ?? 0
            prewarmEnabled = try values.decodeIfPresent(Bool.self, forKey: .prewarmEnabled) ?? false
            prewarmFirstTime = try values.decodeIfPresent(Date.self, forKey: .prewarmFirstTime) ?? UsageStore.defaultPrewarmDate(hour: 8)
            prewarmSecondTime = try values.decodeIfPresent(Date.self, forKey: .prewarmSecondTime) ?? UsageStore.defaultPrewarmDate(hour: 13)
            prewarmThirdTime = try values.decodeIfPresent(Date.self, forKey: .prewarmThirdTime) ?? UsageStore.defaultPrewarmDate(hour: 18)
            prewarmTimes = try values.decodeIfPresent([Date].self, forKey: .prewarmTimes)
            prewarmLastRun = try values.decodeIfPresent([String: Date].self, forKey: .prewarmLastRun) ?? [:]
            automaticRefreshEnabled = try values.decodeIfPresent(Bool.self, forKey: .automaticRefreshEnabled) ?? true
            historyRecordingEnabled = try values.decodeIfPresent(Bool.self, forKey: .historyRecordingEnabled) ?? true
            showAPICostEstimate = try values.decodeIfPresent(Bool.self, forKey: .showAPICostEstimate) ?? true
        }
    }

    private static func defaultPrewarmDate(hour: Int) -> Date {
        Calendar.current.date(from: DateComponents(hour: hour, minute: 0)) ?? .now
    }

    /// A nil store keeps the test host offline and independent of the user's preferences.
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        if
            let data = defaults?.data(forKey: defaultsKey),
            let persisted = try? JSONDecoder().decode(Persisted.self, from: data)
        {
            // Remove placeholder accounts written by early development builds.
            // Real accounts are never seeded into UserDefaults.
            var loadedAccounts = persisted.accounts.filter {
                !$0.email.lowercased().hasSuffix("@example.com")
            }
            for index in loadedAccounts.indices where loadedAccounts[index].plan.lowercased() == "pro" {
                if loadedAccounts[index].hasFiveHourWindow && loadedAccounts[index].weeklyResetDate == nil {
                    loadedAccounts[index].hasFiveHourWindow = false
                    loadedAccounts[index].primaryWindowSeconds = 7 * 24 * 60 * 60
                    loadedAccounts[index].resetDate = .now
                }
            }
            accounts = loadedAccounts
            selectedAccountID = persisted.selectedAccountID
            rotationEnabled = persisted.rotationEnabled
            rotationInterval = persisted.rotationInterval
            // v1 read SQLite rows without a root-thread marker. It could show a
            // child-agent model (such as gpt-6-luna) for the user's Astra session.
            // Start the new JSONL-backed reader cleanly and repopulate on refresh.
            codexTokenUsage = persisted.codexTelemetrySourceVersion >= 2
                ? persisted.codexTokenUsage
                : CodexTokenUsage()
            codexLastRowID = persisted.codexLastRowID
            prewarmEnabled = persisted.prewarmEnabled
            prewarmFirstTime = persisted.prewarmFirstTime
            prewarmSecondTime = persisted.prewarmSecondTime
            prewarmThirdTime = persisted.prewarmThirdTime
            prewarmTimes = persisted.prewarmTimes ?? (persisted.prewarmEnabled ? [persisted.prewarmFirstTime, persisted.prewarmSecondTime, persisted.prewarmThirdTime] : [])
            prewarmLastRun = persisted.prewarmLastRun
            automaticRefreshEnabled = persisted.automaticRefreshEnabled
            historyRecordingEnabled = persisted.historyRecordingEnabled
            showAPICostEstimate = persisted.showAPICostEstimate
        } else {
            accounts = []
            selectedAccountID = nil
            rotationEnabled = false
            rotationInterval = 15
            codexTokenUsage = CodexTokenUsage()
            prewarmEnabled = false
            prewarmFirstTime = Self.defaultPrewarmDate(hour: 8)
            prewarmSecondTime = Self.defaultPrewarmDate(hour: 13)
            prewarmThirdTime = Self.defaultPrewarmDate(hour: 18)
            prewarmTimes = []
            automaticRefreshEnabled = defaults != nil
            historyRecordingEnabled = true
            showAPICostEstimate = true
        }

        language = AppLanguage(
            rawValue: defaults?.string(forKey: "usageStore.language") ?? "chinese"
        ) ?? .chinese

        guard defaults != nil else { return }
        if selectedAccountID == nil {
            selectedAccountID = accounts.first?.id
        }

        startRotationIfNeeded()
        startClock()
        startAutomaticRefresh()
        startPrewarmScheduler()
    }

    var selectedAccount: UsageAccount? {
        guard let selectedAccountID else { return accounts.first }
        return accounts.first { $0.id == selectedAccountID } ?? accounts.first
    }

    var selectedIndex: Int {
        accounts.firstIndex { $0.id == selectedAccount?.id } ?? 0
    }

    func select(_ account: UsageAccount) {
        selectedAccountID = account.id
    }

    func remove(_ account: UsageAccount) {
        accounts.removeAll { $0.id == account.id }
        if selectedAccountID == account.id {
            selectedAccountID = accounts.first?.id
        }
    }

    func setRotationIncluded(_ included: Bool, for account: UsageAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index].rotationIncluded = included
        if rotationEnabled { startRotationIfNeeded() }
    }

    func setPrewarmIncluded(_ included: Bool, for account: UsageAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index].prewarmIncluded = included
    }

    func setPrewarmTime(_ time: Date, at index: Int) {
        guard prewarmTimes.indices.contains(index) else { return }
        var updated = prewarmTimes
        updated[index] = time
        prewarmTimes = updated.sorted()
    }

    func addPrewarmTime() {
        let calendar = Calendar.current
        let nextHour = (calendar.component(.hour, from: .now) + 1) % 24
        let time = calendar.date(from: DateComponents(hour: nextHour, minute: 0)) ?? .now
        prewarmTimes = (prewarmTimes + [time]).sorted()
    }

    func removePrewarmTime(at index: Int) {
        guard prewarmTimes.indices.contains(index) else { return }
        var updated = prewarmTimes
        updated.remove(at: index)
        prewarmTimes = updated
    }

    func setResetPolicyEnabled(_ enabled: Bool, for account: UsageAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index].resetPolicyEnabled = enabled
        if enabled { evaluateResetCandidate(for: index) }
    }

    func sync() {
        Task { @MainActor [weak self] in
            await self?.refreshLiveUsage()
        }
    }

    func connectChatGPT() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            syncState = .loading
            do {
                let credential = try await ChatGPTOAuthAuthenticator().authenticate()
                try credentialStore.save(credential)
                await refreshLiveUsage()
            } catch {
                syncState = .failed(error.localizedDescription)
            }
        }
    }

    func refreshLiveUsage() async {
        guard defaults != nil, !isRefreshing else { return }
        isRefreshing = true
        syncState = .loading
        defer { isRefreshing = false }

        await scanCodexTokenUsage()

        var credentials = credentialStore.loadAll()
        if let managedCredential = try? CodexAuthReader().read() {
            credentials.append(managedCredential)
        }
        credentials = uniqueCredentials(credentials)

        guard !credentials.isEmpty else {
            syncState = .needsLogin
            return
        }

        var didSync = false
        var lastError: Error?
        let keychainCredentials = credentialStore.loadAll()

        for credential in credentials {
            do {
                let freshCredential = try await usageClient.refreshIfNeeded(credential)
                let snapshot = try await usageClient.fetch(using: freshCredential)
                apply(snapshot)
                didSync = true

                if keychainCredentials.contains(where: { $0.accountKey == credential.accountKey }) {
                    try? credentialStore.save(freshCredential)
                }
            } catch {
                lastError = error
            }
        }

        if didSync {
            lastSync = .now
            syncState = .live
        } else {
            syncState = .failed(lastError?.localizedDescription ?? "无法读取 ChatGPT 用量")
        }
    }

    private func startClock() {
        clockTask?.cancel()
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self else { return }
                self.clock = .now
            }
        }
    }

    private func startAutomaticRefresh() {
        refreshTask?.cancel()
        guard defaults != nil, automaticRefreshEnabled else { return }
        refreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await refreshLiveUsage()

            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                await refreshLiveUsage()
            }
        }
    }

    private func startPrewarmScheduler() {
        prewarmTask?.cancel()
        guard defaults != nil else { return }
        prewarmTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await runDuePrewarmIfNeeded()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func runDuePrewarmIfNeeded() async {
        guard !prewarmTimes.isEmpty else { return }
        let calendar = Calendar.current
        let now = Date.now
        let currentMinutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let slots = prewarmTimes
        let targets = accounts.filter { $0.prewarmIncluded && !$0.isWeeklyOnly }
        guard !targets.isEmpty else { return }

        for (index, slot) in slots.enumerated() {
            let minute = calendar.component(.hour, from: slot) * 60 + calendar.component(.minute, from: slot)
            let key = "\(calendar.startOfDay(for: now).timeIntervalSince1970)-\(index)"
            let pending = targets.contains { prewarmLastRun["\(key)-\($0.id.uuidString)"] == nil }
            guard abs(currentMinutes - minute) <= 1, pending else { continue }
            await sendPrewarm(slotKey: key)
        }
    }

    private func sendPrewarm(slotKey: String) async {
        var credentials = credentialStore.loadAll()
        if let managedCredential = try? CodexAuthReader().read() {
            credentials.append(managedCredential)
        }
        let unique = uniqueCredentials(credentials)
        let targets = accounts.filter { $0.prewarmIncluded && !$0.isWeeklyOnly }
        guard !targets.isEmpty else {
            prewarmStatus = "没有启用预热的五小时账号"
            return
        }

        var successCount = 0
        var lastError: String?
        guard let model = prewarmModelName else {
            prewarmStatus = "无法确认账号可用模型，未发送预热请求"
            return
        }
        for account in targets {
            guard let credential = unique.first(where: {
                $0.email?.caseInsensitiveCompare(account.email) == .orderedSame
            }) else {
                lastError = "未找到 \(account.email) 的登录凭据"
                continue
            }

            do {
                let freshCredential = try await usageClient.refreshIfNeeded(credential)
                if credentialStore.loadAll().contains(where: { $0.accountKey == credential.accountKey }) {
                    try? credentialStore.save(freshCredential)
                }
                let result = try await prewarmClient.send(using: freshCredential, model: model)
                prewarmLastRun["\(slotKey)-\(account.id.uuidString)"] = .now
                successCount += 1
                prewarmStatus = "已发送 \(successCount)/\(targets.count) 个账号 · \(result.outputTokens.map(String.init) ?? "—") output token"
            } catch {
                lastError = error.localizedDescription
            }
        }

        if successCount == 0, let lastError {
            prewarmStatus = "预热失败 · \(lastError)"
        }
        save()
        await refreshLiveUsage()
    }

    private var prewarmModelName: String? {
        guard let model = codexTokenUsage.lastModel,
              !model.isEmpty,
              model.lowercased() != "unknown"
        else { return nil }
        return model
    }

    private func apply(_ snapshot: ChatGPTUsageSnapshot) {
        let email = snapshot.email?.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchingIndex = email.flatMap { value in
            accounts.firstIndex { $0.email.caseInsensitiveCompare(value) == .orderedSame }
        }

        let index: Int
        if let matchingIndex {
            index = matchingIndex
        } else {
            let newAccount = UsageAccount(
                displayName: accountName(for: email),
                // The usage endpoint can omit the email for a valid session.
                // Keep a neutral local label instead of inventing an address.
                email: email ?? "ChatGPT account",
                plan: displayPlan(snapshot.planType),
                fiveHourUsed: snapshot.fiveHourUsed ?? 0,
                resetDate: snapshot.primaryResetDate ?? Date.now,
                weeklyUsed: snapshot.weeklyUsed ?? 0,
                weeklyResetDate: snapshot.weeklyResetDate,
                hasFiveHourWindow: snapshot.hasFiveHourWindow,
                primaryWindowSeconds: snapshot.primaryWindowSeconds ?? (snapshot.hasFiveHourWindow ? 5 * 60 * 60 : 7 * 24 * 60 * 60)
            )
            accounts.append(newAccount)
            selectedAccountID = newAccount.id
            index = accounts.count - 1
        }

        if let planType = snapshot.planType, !planType.isEmpty {
            accounts[index].plan = displayPlan(planType)
        }
        if let fiveHourUsed = snapshot.fiveHourUsed {
            accounts[index].fiveHourUsed = fiveHourUsed
        }
        if let resetDate = snapshot.fiveHourResetDate {
            if snapshot.hasFiveHourWindow {
                accounts[index].resetDate = resetDate
            }
        }
        if let weeklyUsed = snapshot.weeklyUsed {
            accounts[index].weeklyUsed = weeklyUsed
        }
        if let primaryResetDate = snapshot.primaryResetDate {
            accounts[index].resetDate = primaryResetDate
        }
        accounts[index].weeklyResetDate = snapshot.weeklyResetDate
        accounts[index].hasFiveHourWindow = snapshot.hasFiveHourWindow
        if let primaryWindowSeconds = snapshot.primaryWindowSeconds, primaryWindowSeconds > 0 {
            accounts[index].primaryWindowSeconds = primaryWindowSeconds
        }
        accounts[index].lastUpdated = .now
        var opportunity = accounts[index].resetOpportunity
        opportunity.lastChecked = .now
        if !opportunity.isKnown {
            opportunity.message = "官方 Usage 未提供可读取的重置机会数据"
        }
        accounts[index].resetOpportunity = opportunity
        recordHistory(for: index)
        evaluateResetCandidate(for: index)
    }

    private func evaluateResetCandidate(for index: Int) {
        guard accounts.indices.contains(index) else { return }
        let account = accounts[index]
        guard account.resetPolicyEnabled, let reason = account.resetCandidateReason else { return }
        resetStatus = "\(account.email) · \(reason)"
        if resetCandidateAccountID == nil {
            resetCandidateAccountID = account.id
        }
    }

    private func recordHistory(for index: Int) {
        guard historyRecordingEnabled else { return }
        guard accounts.indices.contains(index) else { return }
        let account = accounts[index]
        let point = UsageHistoryPoint(
            fiveHourUsed: account.usedPercent,
            weeklyUsed: account.weeklyUsedPercent,
            fiveHourWindowID: account.hasFiveHourWindow ? windowID(resetDate: account.resetDate, seconds: 5 * 60 * 60) : nil,
            weeklyWindowID: account.weeklyResetDate.map { windowID(resetDate: $0, seconds: 7 * 24 * 60 * 60) },
            fiveHourResetDate: account.hasFiveHourWindow ? account.resetDate : nil,
            weeklyResetDate: account.weeklyResetDate
        )

        if let last = account.history.last,
           point.timestamp.timeIntervalSince(last.timestamp) < 45,
           abs(point.fiveHourUsed - last.fiveHourUsed) < 0.01,
           abs(point.weeklyUsed - last.weeklyUsed) < 0.01,
           point.fiveHourWindowID == last.fiveHourWindowID,
           point.weeklyWindowID == last.weeklyWindowID {
            return
        }

        accounts[index].history.append(point)
        if accounts[index].history.count > 720 {
            accounts[index].history.removeFirst(accounts[index].history.count - 720)
        }
    }

    private func scanCodexTokenUsage() async {
        let reader = codexTokenReader
        let rowID = codexLastRowID
        let result = await Task.detached(priority: .utility) {
            reader.scan(since: rowID)
        }.value
        guard let result else { return }
        codexLastRowID = result.latestRowID
        // The JSONL reader returns an idempotent snapshot. Assigning it avoids
        // double-counting when automatic refresh runs every minute.
        codexTokenUsage = result.delta
        save()
    }

    private func uniqueCredentials(_ values: [ChatGPTCredential]) -> [ChatGPTCredential] {
        var seen = Set<String>()
        return values.filter { credential in
            let key = credential.accountKey
            guard seen.insert(key).inserted else { return false }
            return true
        }
    }

    private func windowID(resetDate: Date, seconds: Double) -> String {
        String(format: "%.0f-%.0f", resetDate.timeIntervalSince1970, seconds)
    }

    private func startRotationIfNeeded() {
        rotationTask?.cancel()
        let eligible = accounts.filter(\.rotationIncluded)
        guard rotationEnabled, eligible.count > 1 else { return }

        let interval = max(5, rotationInterval)
        rotationTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { return }

                let eligible = self.accounts.filter(\.rotationIncluded)
                guard eligible.count > 1 else { continue }
                let current = eligible.firstIndex(where: { $0.id == self.selectedAccountID }) ?? 0
                self.selectedAccountID = eligible[(current + 1) % eligible.count].id
            }
        }
    }

    private func save() {
        guard let defaults else { return }
        let persisted = Persisted(
            accounts: accounts,
            selectedAccountID: selectedAccountID,
            rotationEnabled: rotationEnabled,
            rotationInterval: rotationInterval,
            codexTokenUsage: codexTokenUsage,
            codexLastRowID: codexLastRowID,
            codexTelemetrySourceVersion: 2,
            prewarmEnabled: prewarmEnabled,
            prewarmFirstTime: prewarmFirstTime,
            prewarmSecondTime: prewarmSecondTime,
            prewarmThirdTime: prewarmThirdTime,
            prewarmTimes: prewarmTimes,
            prewarmLastRun: prewarmLastRun,
            automaticRefreshEnabled: automaticRefreshEnabled,
            historyRecordingEnabled: historyRecordingEnabled,
            showAPICostEstimate: showAPICostEstimate
        )

        if let data = try? JSONEncoder().encode(persisted) {
            defaults.set(data, forKey: defaultsKey)
        }

        if rotationEnabled {
            startRotationIfNeeded()
        } else {
            rotationTask?.cancel()
        }
    }
}
