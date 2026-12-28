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

/// The only connection metadata stored alongside a usage snapshot. The keys
/// refer to a Keychain account name or a Codex account ID, never a token.
struct AccountLink: Codable, Equatable {
    var accountID: String?
    var oauthKey: String?
    var codexKey: String?

    func label(chinese: Bool) -> String {
        switch (oauthKey != nil, codexKey != nil) {
        case (true, true): return "OAuth + Codex"
        case (true, false): return "OAuth · Keychain"
        case (false, true): return chinese ? "本机 Codex · 只读" : "Local Codex · Read-only"
        case (false, false): return chinese ? "等待同步" : "Awaiting sync"
        }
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
    var link: AccountLink?
    var reportedWindows: Set<UsageWindowKind>?
    var hasPrimaryReset: Bool?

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
        case link
        case reportedWindows
        case hasPrimaryReset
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
        link = try values.decodeIfPresent(AccountLink.self, forKey: .link)
        reportedWindows = try values.decodeIfPresent(Set<UsageWindowKind>.self, forKey: .reportedWindows)
        hasPrimaryReset = try values.decodeIfPresent(Bool.self, forKey: .hasPrimaryReset)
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
        guard hasPrimaryReset != false else { return "—" }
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
        didSet {
            save()
            if rotationEnabled && oldValue.filter(\.rotationIncluded).map(\.id) != accounts.filter(\.rotationIncluded).map(\.id) {
                startRotationIfNeeded()
            }
        }
    }

    @Published var selectedAccountID: UUID? {
        didSet { save() }
    }

    @Published var rotationEnabled: Bool {
        didSet {
            save()
            startRotationIfNeeded()
        }
    }

    @Published var rotationInterval: Int {
        didSet {
            save()
            startRotationIfNeeded()
        }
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
    let signIn = SignInController()
    let alerts: QuotaAlerts
    @Published private(set) var pendingAccounts: [PendingAccount] = []
    @Published private(set) var clock = Date.now
    @Published private(set) var syncState: LiveSyncState = .idle
    @Published private(set) var isRefreshing = false
    @Published private(set) var accountStates: [UUID: LiveSyncState] = [:]
    @Published private(set) var codexStatus: CodexLoginStatus = .missing
    var codexHidden: Bool { codexStatus == .hidden }
    private let codexWatcher = CodexLoginWatcher()
    @Published var accountIssue: String?
    private var refreshRequested = false
    @Published private(set) var codexTokenUsage = CodexTokenUsage()
    @Published private(set) var calendarDays: [Date: CodexTokenUsage] = [:]
    @Published private(set) var isScanningSessions = false
    private var hasScannedSessions = false
    @Published private(set) var prewarmStatus = ""
    @Published private(set) var resetStatus = ""
    @Published private(set) var resetCandidateAccountID: UUID? = nil

    private let defaults: UserDefaults?
    private let defaultsKey = "usageStore.v2"
    let sessions: AccountSessions
    private let prewarmClient = ChatGPTPrewarmClient()
    private let codexTokenIndex = CodexTokenIndex()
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
    init(defaults: UserDefaults? = .standard, sessions: AccountSessions? = nil) {
        self.defaults = defaults
        self.alerts = QuotaAlerts(defaults: defaults, sender: MacQuotaNotifications())
        self.sessions = sessions ?? AccountSessions(
            vault: ChatGPTCredentialStore(), client: ChatGPTUsageClient(), reader: CodexAuthReader(), defaults: defaults
        )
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

        updateCodexVisibility()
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
        if rotationEnabled { startRotationIfNeeded() }
    }

    func state(for account: UsageAccount) -> LiveSyncState {
        accountStates[account.id] ?? .idle
    }

    private func updateCodexVisibility() {
        do {
            let local = try sessions.reader.read()
            codexStatus = sessions.isHidden(local) ? .hidden : .available
        } catch ChatGPTCredentialError.authFileMissing {
            codexStatus = .missing
        } catch {
            codexStatus = .unreadable
        }
    }

    func restoreCodex() {
        do {
            try sessions.restoreCodex()
            updateCodexVisibility()
            sync()
        } catch { accountIssue = describe(error) }
    }

    func remove(_ account: UsageAccount) {
        guard let current = accounts.first(where: { $0.id == account.id }) else { return }
        do {
            try sessions.remove(current)
        } catch {
            accountIssue = describe(error)
            return
        }
        signIn.didRemove(id: current.id, key: current.link?.oauthKey, chinese: language.usesChinese)
        accounts.removeAll { $0.id == account.id }
        accountStates[account.id] = nil
        alerts.remove(account.id)
        if selectedAccountID == account.id { selectedAccountID = accounts.first?.id }
        if resetCandidateAccountID == account.id {
            resetCandidateAccountID = nil
            resetStatus = ""
        }
        prewarmLastRun = prewarmLastRun.filter { !$0.key.hasSuffix(account.id.uuidString) }
        updateCodexVisibility()
        if accounts.isEmpty { syncState = .needsLogin }
        if isRefreshing { refreshRequested = true }
        save()
    }

    func describe(_ error: Error) -> String {
        let zh = language.usesChinese
        if let issue = error as? ChatGPTCredentialError { return issue.message(chinese: zh) }
        if let issue = error as? ChatGPTUsageError {
            switch issue {
            case .httpStatus(401), .httpStatus(403):
                return zh ? "登录已失效，请重新授权。" : "Sign-in expired. Reconnect this account."
            case let .httpStatus(code):
                return zh ? "用量服务返回 HTTP \(code)。" : "Usage service returned HTTP \(code)."
            case .noUsageWindows:
                return zh ? "没有可用的额度窗口。" : "No quota window was returned."
            case .invalidResponse:
                return zh ? "无法读取用量数据。" : "Could not read usage data."
            }
        }
        return zh ? "连接失败，请检查网络后重试。" : "Connection failed. Check your network and try again."
    }

    func setRotationIncluded(_ included: Bool, for account: UsageAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index].rotationIncluded = included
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

    func recordPending(_ session: AccountSession) {
        guard let key = session.link.oauthKey else { return }
        if let index = accounts.firstIndex(where: session.matches) {
            // A migrated Keychain item must still be removable if the first
            // fetch after authorization fails.
            var link = session.link
            link.accountID = link.accountID ?? accounts[index].link?.accountID
            if accounts[index].link != link { accounts[index].link = link }
            return
        }
        guard !pendingAccounts.contains(where: { $0.id == key }) else { return }
        let label = session.credential.email?.nonBlank ?? "ChatGPT · …\(key.suffix(6))"
        pendingAccounts.append(PendingAccount(id: key, label: label))
    }

    func removePending(_ account: PendingAccount) {
        guard pendingAccounts.contains(account) else { return }
        do { try sessions.removePending(key: account.id) }
        catch { accountIssue = describe(error); return }
        signIn.didRemove(id: nil, key: account.id, chinese: language.usesChinese)
        pendingAccounts.removeAll { $0.id == account.id }
        if isRefreshing { refreshRequested = true }
        if accounts.isEmpty && pendingAccounts.isEmpty { syncState = .needsLogin }
    }

    func recordSignInFailure(key: String, error: Error) {
        let failure = LiveSyncState.failed(describe(error))
        if let account = accounts.first(where: { $0.link?.oauthKey == key }) {
            accountStates[account.id] = stateForError(error)
        }
        syncState = failure
    }

    private func stateForError(_ error: Error) -> LiveSyncState {
        switch error {
        case ChatGPTUsageError.httpStatus(401), ChatGPTUsageError.httpStatus(403): return .needsLogin
        default: return .failed(describe(error))
        }
    }

    func acceptSignIn(_ snapshot: ChatGPTUsageSnapshot, session: AccountSession) -> UsageAccount {
        let account = apply(snapshot, session: session)
        select(account)
        lastSync = .now
        syncState = .live
        if isRefreshing { refreshRequested = true }
        return account
    }

    func refreshLiveUsage(scanTelemetry: Bool = true) async {
        guard defaults != nil else { return }
        guard !isRefreshing else {
            refreshRequested = true
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            if refreshRequested {
                refreshRequested = false
                sync()
            }
        }
        syncState = .loading
        if scanTelemetry { await scanCodexTokenUsage() }
        guard !Task.isCancelled else { syncState = .idle; return }
        await refreshAccounts()
    }

    func refreshAccounts() async {
        updateCodexVisibility()
        let available: [AccountSession]
        do {
            available = try sessions.load()
        } catch {
            syncState = .failed(describe(error))
            for account in accounts { accountStates[account.id] = syncState }
            return
        }

        let version = sessions.revision
        let newCodexKey = available.compactMap(\.link.codexKey).first
        let followedCodex = selectedAccount?.link?.codexKey != nil && selectedAccount?.link?.oauthKey == nil
        let originalSelection = selectedAccountID
        pendingAccounts.removeAll { pending in !available.contains { $0.link.oauthKey == pending.id } }
        for index in accounts.indices {
            let account = accounts[index]
            // Keep historical rows for signed-out local accounts. A linked OAuth
            // account remains usable when the local Codex user changes.
            if let link = account.link, link.oauthKey != nil, link.codexKey != nil, link.codexKey != newCodexKey {
                accounts[index].link?.codexKey = nil
            }
            accountStates[account.id] = available.contains(where: { $0.matches(account) }) ? .loading : .needsLogin
        }
        guard !available.isEmpty else {
            syncState = .needsLogin
            return
        }

        var didSync = false
        var lastError: Error?
        for session in available {
            do {
                guard version == sessions.revision else { throw CancellationError() }
                let snapshot = try await sessions.fetch(session)
                guard version == sessions.revision, !Task.isCancelled else { throw CancellationError() }
                let account = apply(snapshot, session: session)
                if followedCodex, session.link.codexKey != nil, selectedAccountID == originalSelection {
                    selectedAccountID = account.id
                }
                didSync = true
            } catch {
                if version != sessions.revision || Task.isCancelled {
                    for account in accounts where state(for: account) == .loading { accountStates[account.id] = .idle }
                    if syncState == .loading { syncState = .idle }
                    return
                }
                lastError = error
                recordPending(session)
                if let match = accounts.first(where: session.matches) {
                    accountStates[match.id] = stateForError(error)
                }
            }
        }
        if didSync { lastSync = .now }
        if let lastError { syncState = .failed(describe(lastError)) }
        else { syncState = .live }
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
        codexWatcher.stop()
        guard defaults != nil, automaticRefreshEnabled else { return }
        codexWatcher.start(file: sessions.reader.fileURL) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.automaticRefreshEnabled else { return }
                await self.refreshLiveUsage(scanTelemetry: false)
            }
        }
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
        let available: [AccountSession]
        do { available = try sessions.load() }
        catch { prewarmStatus = describe(error); return }
        let version = sessions.revision
        let targets = accounts.filter {
            $0.prewarmIncluded && !$0.isWeeklyOnly && prewarmLastRun["\(slotKey)-\($0.id.uuidString)"] == nil
        }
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
            guard version == sessions.revision, !Task.isCancelled else { return }
            guard let session = available.first(where: { $0.matches(account) }) else {
                lastError = "未找到 \(account.email) 的登录凭据"
                continue
            }

            do {
                let freshCredential = try await sessions.credential(for: session)
                guard version == sessions.revision, !Task.isCancelled,
                      accounts.contains(where: { $0.id == account.id && $0.prewarmIncluded }) else { continue }
                let result = try await prewarmClient.send(using: freshCredential, model: model)
                guard version == sessions.revision else { return }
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

    @discardableResult
    func apply(_ snapshot: ChatGPTUsageSnapshot, session: AccountSession) -> UsageAccount {
        let email = snapshot.email?.nonBlank ?? session.credential.email?.nonBlank
        var link = session.link
        link.accountID = snapshot.accountID?.nonBlank ?? link.accountID
        let identity = AccountIdentity(id: link.accountID, email: email)
        let exact = link.accountID.flatMap { id in accounts.firstIndex { $0.link?.accountID == id } }
        let matchingIndex = exact ?? accounts.firstIndex {
            $0.identity.matches(identity) || (link.accountID == nil && session.matches($0))
        }
        var account = matchingIndex.map { accounts[$0] } ?? UsageAccount(
            displayName: accountName(for: email),
            email: email ?? "ChatGPT account",
            plan: displayPlan(snapshot.planType),
            fiveHourUsed: snapshot.fiveHourUsed ?? 0,
            resetDate: snapshot.primaryResetDate ?? .now,
            weeklyUsed: snapshot.weeklyUsed ?? 0,
            weeklyResetDate: snapshot.weeklyResetDate,
            hasFiveHourWindow: snapshot.hasFiveHourWindow,
            primaryWindowSeconds: snapshot.primaryWindowSeconds ?? (snapshot.hasFiveHourWindow ? 18_000 : 604_800)
        )
        if let email {
            account.email = email
            account.displayName = accountName(for: email)
        }
        link.accountID = link.accountID ?? account.link?.accountID
        account.link = link
        var reported = Set<UsageWindowKind>()
        if snapshot.hasFiveHourWindow, snapshot.fiveHourUsed != nil { reported.insert(.fiveHour) }
        if snapshot.weeklyUsed != nil { reported.insert(.weekly) }
        account.reportedWindows = reported
        account.hasPrimaryReset = snapshot.primaryResetDate != nil
        if let plan = snapshot.planType?.nonBlank { account.plan = displayPlan(plan) }
        if let used = snapshot.fiveHourUsed { account.fiveHourUsed = used }
        if let used = snapshot.weeklyUsed { account.weeklyUsed = used }
        if let reset = snapshot.primaryResetDate { account.resetDate = reset }
        account.weeklyResetDate = snapshot.weeklyResetDate
        account.hasFiveHourWindow = snapshot.hasFiveHourWindow
        if let seconds = snapshot.primaryWindowSeconds, seconds > 0 { account.primaryWindowSeconds = seconds }
        account.lastUpdated = .now
        account.resetOpportunity.lastChecked = .now
        if !account.resetOpportunity.isKnown {
            account.resetOpportunity.message = "官方 Usage 未提供可读取的重置机会数据"
        }
        let index: Int
        if let matchingIndex {
            index = matchingIndex
            accounts[index] = account
        } else {
            let selectNew = selectedAccount == nil || selectedAccount?.link?.oauthKey == nil
            accounts.append(account)
            if selectNew { selectedAccountID = account.id }
            index = accounts.count - 1
        }
        pendingAccounts.removeAll { $0.id == link.oauthKey }
        accountStates[account.id] = .live
        alerts.observe(snapshot, account: account, language: language)
        recordHistory(for: index)
        evaluateResetCandidate(for: index)
        return accounts[index]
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
        guard account.hasPrimaryReset != false else { return }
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

    func loadCalendarIfNeeded() async {
        guard defaults != nil, !hasScannedSessions else { return }
        await scanCodexTokenUsage()
    }

    private func scanCodexTokenUsage() async {
        guard !isScanningSessions else { return }
        isScanningSessions = true
        defer { isScanningSessions = false }
        let result = await codexTokenIndex.scan(since: codexLastRowID)
        hasScannedSessions = true
        // Rebuild from current files, never append another copy of a previous scan.
        calendarDays = result?.days ?? [:]
        codexLastRowID = result?.latestRowID ?? 0
        let current = result?.delta ?? CodexTokenUsage()
        if current != codexTokenUsage {
            codexTokenUsage = current
            save()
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
                let current = eligible.firstIndex(where: { $0.id == self.selectedAccountID }) ?? -1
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
    }
}
