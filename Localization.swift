import Foundation
import SwiftUI

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system
    case chinese
    case english

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system:
            return "跟随 macOS / System"
        case .chinese:
            return "中文"
        case .english:
            return "English"
        }
    }

    var usesChinese: Bool {
        switch self {
        case .chinese:
            return true
        case .english:
            return false
        case .system:
            return Locale.current.language.languageCode?.identifier == "zh"
        }
    }
}

private struct AppLanguageKey: EnvironmentKey {
    static let defaultValue = AppLanguage.system
}

extension EnvironmentValues {
    var appLanguage: AppLanguage {
        get { self[AppLanguageKey.self] }
        set { self[AppLanguageKey.self] = newValue }
    }
}

enum AppTextKey: String {
    case appTitle
    case noAccount
    case fiveHourWindow
    case weeklyWindow
    case resets
    case showing
    case refreshUsage
    case liveFromChatGPT
    case localSnapshot
    case addAccountInDashboard
    case openDashboard
    case connect
    case openChatGPT
    case quit
    case accounts
    case remove
    case addAccount
    case oauthAddAccountDescription
    case oauthLogin
    case noAccounts
    case addAccountToStart
    case displayName
    case emailAddress
    case plan
    case cancel
    case add
    case fiveHourUsage
    case remaining
    case pace
    case underExpected
    case overExpected
    case weeklyUsage
    case weeklyOnlyNote
    case planSnapshot
    case reset
    case used
    case usedLabel
    case lastChecked
    case usageSnapshot
    case liveManualOverride
    case manual
    case fiveHourUsed
    case weeklyUsed
    case resetAt
    case adjustSnapshot
    case rotation
    case rotateMenuBar
    case every
    case seconds10
    case seconds15
    case seconds30
    case minute1
    case menuBar
    case rotateAutomatically
    case rotationInterval
    case rotationDescription
    case liveSync
    case connectChatGPT
    case automaticSyncNote
    case localStorageNote
    case history
    case usageHistory
    case noHistory
    case tokenStatistics
    case tokenStatisticsNote
    case tokenStatisticsUnavailable
    case tokenOverview
    case tokenBreakdown
    case modelBreakdown
    case modelSource
    case modelCount
    case modelEvents
    case unknownModel
    case tokenPerformance
    case totalTokens
    case telemetryEvents
    case inputTokens
    case outputTokens
    case cachedInputTokens
    case cacheHitRate
    case apiEquivalentCost
    case firstTokenLatency
    case tokenRate
    case unavailableFromTelemetry
    case model
    case prewarm
    case prewarmEnabled
    case prewarmWarning
    case prewarmTimeOne
    case prewarmTimeTwo
    case prewarmTimeThree
    case prewarmModel
    case prewarmStatus
    case autoRefresh
    case historyRecording
    case apiCostEstimate
    case lastTokenEvent
    case language
    case selectLanguage
    case liveData
    case secondsAgo
}

enum AppCopy {
    static func text(_ key: AppTextKey, language: AppLanguage) -> String {
        language.usesChinese ? chinese[key] ?? key.rawValue : english[key] ?? key.rawValue
    }

    static func format(_ key: AppTextKey, language: AppLanguage, _ arguments: CVarArg...) -> String {
        String(format: text(key, language: language), arguments: arguments)
    }

    private static let english: [AppTextKey: String] = [
        .appTitle: "GPT Usage",
        .noAccount: "No account",
        .fiveHourWindow: "5-hour window",
        .weeklyWindow: "Weekly window",
        .resets: "Reset %@",
        .showing: "Showing %d of %d",
        .refreshUsage: "Refresh usage",
        .liveFromChatGPT: "Live from ChatGPT",
        .localSnapshot: "Local snapshot",
        .addAccountInDashboard: "Add an account in the dashboard.",
        .openDashboard: "Open dashboard",
        .connect: "Connect",
        .openChatGPT: "Open ChatGPT",
        .quit: "Quit",
        .accounts: "Accounts",
        .remove: "Remove",
        .addAccount: "Add account",
        .oauthAddAccountDescription: "Sign in with the official ChatGPT OAuth flow. The account email, plan, and usage are read from the returned session.",
        .oauthLogin: "Sign in with ChatGPT",
        .noAccounts: "No accounts",
        .addAccountToStart: "Add an account to start tracking usage.",
        .displayName: "Display name",
        .emailAddress: "Email address",
        .plan: "Plan",
        .cancel: "Cancel",
        .add: "Add",
        .fiveHourUsage: "5-hour usage",
        .remaining: "%d%% remaining",
        .pace: "Pace",
        .underExpected: "under expected usage",
        .overExpected: "over expected usage",
        .weeklyUsage: "Weekly usage",
        .weeklyOnlyNote: "This account is measured on the weekly window only.",
        .planSnapshot: "plan usage snapshot",
        .reset: "Reset",
        .used: "%d%% used",
        .usedLabel: "used",
        .lastChecked: "Last checked %@",
        .usageSnapshot: "Usage snapshot",
        .liveManualOverride: "live + manual override",
        .manual: "manual",
        .fiveHourUsed: "5-hour used",
        .weeklyUsed: "Weekly used",
        .resetAt: "Reset at",
        .adjustSnapshot: "Adjust these values after checking the usage page in ChatGPT. The snapshot stays on this Mac.",
        .rotation: "Rotation",
        .rotateMenuBar: "Enable menu bar account rotation",
        .every: "Every",
        .seconds10: "10 seconds",
        .seconds15: "15 seconds",
        .seconds30: "30 seconds",
        .minute1: "1 minute",
        .menuBar: "Menu bar",
        .rotateAutomatically: "Rotate accounts automatically",
        .rotationInterval: "Rotation interval",
        .rotationDescription: "When enabled, the menu bar rotates through all added accounts.",
        .liveSync: "Live sync",
        .connectChatGPT: "Connect ChatGPT",
        .automaticSyncNote: "GPT Usage checks the ChatGPT usage endpoint automatically every 60 seconds. It only reads usage data and never changes Codex requests. Tokens stay in Keychain or the existing Codex login cache.",
        .localStorageNote: "GPT Usage keeps your account list and usage snapshots on this Mac.",
        .history: "History",
        .usageHistory: "Usage history",
        .noHistory: "A curve will appear after the first live refresh.",
        .tokenStatistics: "Local Codex token statistics",
        .tokenStatisticsNote: "Read-only statistics from Codex's local telemetry. GPT Usage never changes Codex requests or writes to its database.",
        .tokenStatisticsUnavailable: "No token usage events have been recorded by Codex yet.",
        .tokenOverview: "Overview",
        .tokenBreakdown: "Token breakdown",
        .modelBreakdown: "By model",
        .modelSource: "Read from Codex JSONL sessions with thread_source=user. Child-agent telemetry is excluded, then totals are grouped by request model.",
        .modelCount: "Models",
        .modelEvents: "%d events",
        .unknownModel: "Unknown model",
        .tokenPerformance: "Performance",
        .totalTokens: "Total",
        .telemetryEvents: "Telemetry events",
        .inputTokens: "Input",
        .outputTokens: "Output",
        .cachedInputTokens: "Cached input",
        .cacheHitRate: "Cache hit rate",
        .apiEquivalentCost: "API-equivalent estimate",
        .firstTokenLatency: "First-token latency",
        .tokenRate: "Output rate",
        .unavailableFromTelemetry: "Timing appears after Codex completes a turn",
        .model: "Model",
        .prewarm: "Quota prewarm",
        .prewarmEnabled: "Send a tiny request at the scheduled times",
        .prewarmWarning: "This sends up to three real requests per day and consumes ChatGPT allowance. It is disabled by default and only runs while GPT Usage is open.",
        .prewarmTimeOne: "Time 1",
        .prewarmTimeTwo: "Time 2",
        .prewarmTimeThree: "Time 3",
        .prewarmModel: "Use an available account model",
        .prewarmStatus: "Last prewarm",
        .autoRefresh: "Refresh usage automatically",
        .historyRecording: "Record usage history",
        .apiCostEstimate: "Show API-equivalent cost estimate",
        .lastTokenEvent: "Last event %@",
        .language: "Language",
        .selectLanguage: "Display language",
        .liveData: "live",
        .secondsAgo: "%d seconds ago"
    ]

    private static let chinese: [AppTextKey: String] = [
        .appTitle: "GPT 用量",
        .noAccount: "暂无账号",
        .fiveHourWindow: "五小时窗口",
        .weeklyWindow: "每周窗口",
        .resets: "重置：%@",
        .showing: "显示第 %d 个，共 %d 个",
        .refreshUsage: "刷新用量",
        .liveFromChatGPT: "ChatGPT 实时数据",
        .localSnapshot: "本机快照",
        .addAccountInDashboard: "请在控制面板添加账号。",
        .openDashboard: "打开控制面板",
        .connect: "连接",
        .openChatGPT: "打开 ChatGPT",
        .quit: "退出",
        .accounts: "账号",
        .remove: "移除",
        .addAccount: "添加账号",
        .oauthAddAccountDescription: "使用 ChatGPT 官方 OAuth 登录。账号邮箱、套餐和用量会从登录会话中读取，不需要手动填写。",
        .oauthLogin: "使用 ChatGPT 登录",
        .noAccounts: "暂无账号",
        .addAccountToStart: "添加账号后开始记录用量。",
        .displayName: "显示名称",
        .emailAddress: "邮箱地址",
        .plan: "套餐",
        .cancel: "取消",
        .add: "添加",
        .fiveHourUsage: "五小时用量",
        .remaining: "剩余 %d%%",
        .pace: "配速",
        .underExpected: "低于预期用量",
        .overExpected: "高于预期用量",
        .weeklyUsage: "每周用量",
        .weeklyOnlyNote: "此账号按每周窗口计算，Pro 不显示五小时额度。",
        .planSnapshot: "套餐用量快照",
        .reset: "重置",
        .used: "已使用 %d%%",
        .usedLabel: "已使用",
        .lastChecked: "上次检查 %@",
        .usageSnapshot: "用量快照",
        .liveManualOverride: "实时数据 + 手动调整",
        .manual: "手动",
        .fiveHourUsed: "五小时已用",
        .weeklyUsed: "每周已用",
        .resetAt: "重置时间",
        .adjustSnapshot: "可参考 ChatGPT 用量页面手动调整，快照只保存在本机。",
        .rotation: "轮换显示",
        .rotateMenuBar: "启用状态栏账号轮换",
        .every: "间隔",
        .seconds10: "10 秒",
        .seconds15: "15 秒",
        .seconds30: "30 秒",
        .minute1: "1 分钟",
        .menuBar: "状态栏",
        .rotateAutomatically: "自动轮换账号",
        .rotationInterval: "轮换间隔",
        .rotationDescription: "启用后，状态栏会按设定间隔轮换所有已添加账号。",
        .liveSync: "实时同步",
        .connectChatGPT: "连接 ChatGPT",
        .automaticSyncNote: "GPT 用量每 60 秒只读 ChatGPT 用量接口，不拦截或修改 Codex 请求。凭据保存在 Keychain 或现有 Codex 登录缓存中。",
        .localStorageNote: "账号列表和用量快照只保存在本机。",
        .history: "历史记录",
        .usageHistory: "用量曲线",
        .noHistory: "完成第一次实时刷新后会显示曲线。",
        .tokenStatistics: "本机 Codex Token 统计",
        .tokenStatisticsNote: "只读 Codex 本机 telemetry。GPT 用量不会修改 Codex 请求，也不会写入它的数据库。",
        .tokenStatisticsUnavailable: "Codex 还没有记录 Token 用量事件。",
        .tokenOverview: "概览",
        .tokenBreakdown: "Token 构成",
        .modelBreakdown: "按模型统计",
        .modelSource: "读取 Codex JSONL 中 thread_source=user 的根会话，排除子代理记录，再按每次请求的 model 字段分组。",
        .modelCount: "模型数",
        .modelEvents: "%d 次事件",
        .unknownModel: "未标注模型",
        .tokenPerformance: "性能",
        .totalTokens: "总计",
        .telemetryEvents: "Telemetry 事件",
        .inputTokens: "输入",
        .outputTokens: "输出",
        .cachedInputTokens: "缓存输入",
        .cacheHitRate: "缓存命中率",
        .apiEquivalentCost: "API 等效费用估算",
        .firstTokenLatency: "首 Token 延迟",
        .tokenRate: "输出速率",
        .unavailableFromTelemetry: "回合完成后才会出现首 Token 延迟和输出速率",
        .model: "模型",
        .prewarm: "额度预热",
        .prewarmEnabled: "在设定时间发送极小请求",
        .prewarmWarning: "每天最多发送三次真实请求，会消耗 ChatGPT 额度。默认关闭，且只在 GPT 用量保持打开时运行。",
        .prewarmTimeOne: "时间 1",
        .prewarmTimeTwo: "时间 2",
        .prewarmTimeThree: "时间 3",
        .prewarmModel: "使用账号可用模型",
        .prewarmStatus: "最近预热",
        .autoRefresh: "自动刷新用量",
        .historyRecording: "记录用量历史",
        .apiCostEstimate: "显示 API 等效费用估算",
        .lastTokenEvent: "最后事件 %@",
        .language: "语言",
        .selectLanguage: "界面语言",
        .liveData: "实时",
        .secondsAgo: "%d 秒前"
    ]
}
