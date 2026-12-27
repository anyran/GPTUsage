import AppKit
import SwiftUI

private func uiText(_ chinese: String, _ english: String, _ language: AppLanguage) -> String {
    language.usesChinese ? chinese : english
}

struct StatusItemLabel: View {
    let account: UsageAccount?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "chart.bar.fill")
            if let account {
                Text("\(Int(account.remainingPercent.rounded()))%")
            }
        }
    }
}

struct MenuBarPopover: View {
    @ObservedObject var store: UsageStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.appLanguage) private var language

    private var account: UsageAccount? { store.selectedAccount }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("GPT Usage")
                        .font(.headline)
                    Text(account?.email ?? uiText("尚未登录 ChatGPT", "No ChatGPT account", language))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let account { PaceBadge(value: account.paceDelta) }
            }

            if let account {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Int(account.remainingPercent.rounded()))%")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .foregroundStyle(usageColor(account.usedPercent))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(uiText("剩余额度", "remaining", language))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(uiText(account.isWeeklyOnly ? "每周窗口" : "五小时窗口", account.isWeeklyOnly ? "weekly window" : "5-hour window", language))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(uiText("重置", "reset", language))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(account.timeUntilReset(language: language))
                            .font(.subheadline.weight(.semibold))
                    }
                }

                UsageHistoryChart(
                    account: account,
                    scope: .current,
                    showForecast: !account.history.isEmpty
                )
                .frame(height: 76)

                HStack {
                    Text(uiText("配速", "pace", language))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    PaceBadge(value: account.paceDelta)
                    Spacer()
                    SyncStatusBadge(state: store.syncState)
                    Button {
                        store.sync()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help(uiText("刷新用量", "Refresh usage", language))
                }
            } else {
                ContentUnavailableView(
                    uiText("没有账号", "No account", language),
                    systemImage: "person.crop.circle.badge.plus",
                    description: Text(uiText("在控制面板中使用 OAuth 添加 ChatGPT 账号。", "Add a ChatGPT account with OAuth in the dashboard.", language))
                )
            }

            Divider()
            HStack {
                Button(uiText("打开用量概览", "Open usage overview", language)) {
                    openWindowAndActivate("dashboard")
                }
                Button(uiText("打开设置", "Open Settings", language)) {
                    openWindowAndActivate("settings")
                }
                if account == nil {
                    Button(uiText("使用 OAuth 登录", "Sign in with OAuth", language)) {
                        store.connectChatGPT()
                    }
                }
                Spacer()
                Button(uiText("退出", "Quit", language)) {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    private func openWindowAndActivate(_ id: String) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        openWindow(id: id)
        DispatchQueue.main.async {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }
}

struct DashboardView: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language
    @Environment(\.openWindow) private var openWindow
    @State private var scope: UsageChartScope = .current

    var body: some View {
        Group {
            if let account = store.selectedAccount {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(uiText("用量概览", "Usage overview", language))
                                    .font(.title2.bold())
                                Text(uiText("快速查看当前账号的额度和使用趋势", "A focused view of the selected account's allowance and trend", language))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            AccountSwitcher(store: store)
                            Button {
                                store.sync()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered)
                            .help(uiText("刷新用量", "Refresh usage", language))
                            Button {
                                openWindow(id: "settings")
                            } label: {
                                Label(uiText("设置", "Settings", language), systemImage: "gearshape")
                            }
                            .buttonStyle(.bordered)
                        }

                        UsageSummaryHero(account: account, store: store)

                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(uiText("额度走势", "Quota trend", language))
                                        .font(.headline)
                                    Text(uiText("当前窗口的实测用量和配速", "Observed usage and expected pace for the current window", language))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let forecast = usageForecast(account: account, scope: scope) {
                                    Text(forecast.summary(language: language))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(forecast.exhaustsBeforeReset ? Color.orange : Color.secondary)
                                }
                                Picker("", selection: $scope) {
                                    Text(uiText("当前窗口", "Current", language)).tag(UsageChartScope.current)
                                    Text(uiText("历史", "History", language)).tag(UsageChartScope.history)
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 150)
                            }
                            UsageHistoryChart(account: account, scope: scope, showForecast: !account.history.isEmpty)
                                .frame(height: 200)
                            HStack(spacing: 16) {
                                ChartLegend(color: .blue, label: uiText("实际用量", "Observed", language), dashed: false)
                                ChartLegend(color: .secondary, label: uiText("配速参考", "Expected pace", language), dashed: true)
                                if !account.history.isEmpty {
                                    ChartLegend(color: .purple, label: uiText("预计使用", "Projected usage", language), dashed: true)
                                }
                                Spacer()
                                Text(uiText("样本", "Samples", language) + " \(account.history.count)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))

                        if account.resetOpportunity.isKnown {
                            ResetOpportunityCard(account: account, store: store)
                        }
                        TokenDiagnosticsSection(store: store)
                    }
                    .frame(maxWidth: 860)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 18)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            } else {
                VStack(spacing: 14) {
                    ContentUnavailableView(
                        uiText("暂无账号", "No accounts", language),
                        systemImage: "person.crop.circle.badge.plus",
                        description: Text(uiText("前往设置添加 ChatGPT 账号。", "Open Settings to add a ChatGPT account.", language))
                    )
                    Button(uiText("打开设置", "Open Settings", language)) { openWindow(id: "settings") }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct AccountSwitcher: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Menu {
            ForEach(store.accounts) { account in
                Button {
                    store.select(account)
                } label: {
                    if account.id == store.selectedAccountID {
                        Label(account.displayName, systemImage: "checkmark")
                    } else {
                        Text(account.displayName)
                    }
                }
            }
            Divider()
            Button(uiText("管理账号", "Manage accounts", language)) { openWindow(id: "settings") }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "person.crop.circle")
                Text(store.selectedAccount?.displayName ?? uiText("选择账号", "Choose account", language))
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
        }
        .menuStyle(.borderlessButton)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5), in: Capsule())
    }
}

struct UsageSummaryHero: View {
    let account: UsageAccount
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(account.displayName)
                        .font(.title.bold())
                    Text(account.email)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Text(account.plan)
                        .font(.subheadline.weight(.semibold))
                    SyncStatusBadge(state: store.syncState)
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 9) {
                Text("\(Int(account.remainingPercent.rounded()))%")
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundStyle(usageColor(account.usedPercent))
                Text(uiText("剩余", "remaining", language))
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(uiText(account.isWeeklyOnly ? "每周窗口" : "五小时窗口", account.isWeeklyOnly ? "Weekly window" : "5-hour window", language))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 28) {
                InlineQuotaMetric(title: uiText("配速", "Pace", language), value: paceString(account.paceDelta), tint: account.paceDelta >= 0 ? .green : .orange)
                InlineQuotaMetric(title: uiText("重置", "Reset", language), value: account.timeUntilReset(language: language), tint: .blue)
                Spacer()
            }
        }
        .padding(22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
    }
}

struct AccountSidebar: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(uiText("账户", "Accounts", language))
                    .font(.title3.bold())
                Spacer()
                Button {
                    store.showingAddAccount = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .buttonStyle(.borderless)
                .help(uiText("使用 OAuth 添加账号", "Add account with OAuth", language))
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 10)

            if store.accounts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(uiText("添加 ChatGPT 账号后开始显示用量。", "Add a ChatGPT account to start tracking usage.", language))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button(uiText("使用 OAuth 登录", "Sign in with OAuth", language)) {
                        store.connectChatGPT()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(16)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(store.accounts) { account in
                            AccountSidebarRow(
                                account: account,
                                isSelected: account.id == store.selectedAccountID,
                                rotationBinding: Binding(
                                    get: { account.rotationIncluded },
                                    set: { store.setRotationIncluded($0, for: account) }
                                ),
                                onSelect: { store.select(account) },
                                onRemove: { store.remove(account) }
                            )
                        }
                    }
                    .padding(.horizontal, 10)
                }
            }

            Spacer(minLength: 12)
        }
    }
}

struct AccountSidebarRow: View {
    let account: UsageAccount
    let isSelected: Bool
    @Binding var rotationBinding: Bool
    let onSelect: () -> Void
    let onRemove: () -> Void
    @Environment(\.appLanguage) private var language

    var body: some View {
        HStack(spacing: 9) {
            Button(action: onSelect) {
                HStack(spacing: 9) {
                    Circle()
                        .fill(usageColor(account.usedPercent))
                        .frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.displayName)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                        Text("\(account.plan) · \(Int(account.remainingPercent.rounded()))% \(uiText("剩余", "left", language))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 2)
                }
            }
            .buttonStyle(.plain)

            Menu {
                Toggle(uiText("加入状态栏轮换", "Include in menu-bar rotation", language), isOn: $rotationBinding)
                Divider()
                Button(uiText("移除账号", "Remove account", language), role: .destructive, action: onRemove)
            } label: {
                Image(systemName: rotationBinding ? "arrow.triangle.2.circlepath.circle.fill" : "ellipsis.circle")
                    .foregroundStyle(rotationBinding ? .blue : .secondary)
            }
            .menuStyle(.borderlessButton)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(isSelected ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }
}

struct QuotaMonitorColumn: View {
    let account: UsageAccount
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language
    @State private var scope: UsageChartScope = .current

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account.displayName)
                                .font(.title.bold())
                            Text(account.email)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 6) {
                            Text(account.plan)
                                .font(.subheadline.weight(.semibold))
                            SyncStatusBadge(state: store.syncState)
                        }
                    }

                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Text("\(Int(account.remainingPercent.rounded()))%")
                            .font(.system(size: 58, weight: .bold, design: .rounded))
                            .foregroundStyle(usageColor(account.usedPercent))
                        Text(uiText("剩余", "remaining", language))
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(uiText(account.isWeeklyOnly ? "每周窗口" : "五小时窗口", account.isWeeklyOnly ? "Weekly window" : "5-hour window", language))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 24) {
                        InlineQuotaMetric(
                            title: uiText("配速", "Pace", language),
                            value: paceString(account.paceDelta),
                            tint: account.paceDelta >= 0 ? .green : .orange
                        )
                        InlineQuotaMetric(
                            title: uiText("重置", "Reset", language),
                            value: account.timeUntilReset(language: language),
                            tint: .blue
                        )
                        Spacer()
                    }
                }
                .padding(22)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(uiText("额度走势", "Quota trend", language))
                                .font(.headline)
                            Text(uiText("实测用量、配速参考和预测路径", "Observed usage, pace guide and forecast", language))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: $scope) {
                            Text(uiText("当前窗口", "Current", language)).tag(UsageChartScope.current)
                            Text(uiText("历史", "History", language)).tag(UsageChartScope.history)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 150)
                    }

                            UsageHistoryChart(account: account, scope: scope, showForecast: !account.history.isEmpty)
                        .frame(height: 250)

                    HStack(spacing: 16) {
                        ChartLegend(color: .blue, label: uiText("实际用量", "Observed", language), dashed: false)
                        ChartLegend(color: .secondary, label: uiText("配速参考", "Expected pace", language), dashed: true)
                                if !account.history.isEmpty {
                                    ChartLegend(color: .purple, label: uiText("预计结束", "Projected end", language), dashed: true)
                        }
                        Spacer()
                        Text(uiText("样本", "Samples", language) + " \(account.history.count)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))

                ResetOpportunityCard(account: account, store: store)
                TokenDiagnosticsSection(store: store)

                HStack {
                    Text(uiText("上次检查", "Last checked", language) + " " + account.lastUpdated.formatted(date: .abbreviated, time: .shortened))
                    Spacer()
                    Button {
                        store.sync()
                    } label: {
                        Label(uiText("立即刷新", "Refresh now", language), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(24)
        }
    }
}

struct ControlRail: View {
    let account: UsageAccount
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(uiText("控制", "Controls", language))
                    .font(.title3.bold())
                    .padding(.bottom, 6)

                ControlSection(title: uiText("状态栏轮换", "Menu bar rotation", language), systemImage: "arrow.triangle.2.circlepath") {
                    Toggle(uiText("自动轮换已加入账号", "Rotate included accounts", language), isOn: $store.rotationEnabled)
                        .toggleStyle(.switch)
                    Picker(uiText("轮换间隔", "Interval", language), selection: $store.rotationInterval) {
                        Text(uiText("10 秒", "10 sec", language)).tag(10)
                        Text(uiText("15 秒", "15 sec", language)).tag(15)
                        Text(uiText("30 秒", "30 sec", language)).tag(30)
                        Text(uiText("1 分钟", "1 min", language)).tag(60)
                    }
                    .disabled(!store.rotationEnabled)
                    Text(uiText("只切换 GPT Usage 的状态栏账号，不改变 ChatGPT 官方会话。", "Only changes the GPT Usage status-bar account. It does not change the official ChatGPT session.", language))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                ControlSection(title: uiText("实时同步", "Live sync", language), systemImage: "arrow.triangle.2.circlepath") {
                    Toggle(uiText("自动刷新用量", "Refresh usage automatically", language), isOn: $store.automaticRefreshEnabled)
                        .toggleStyle(.switch)
                    Text(uiText("每 60 秒读取一次用量快照，只读，不修改 Codex 请求。", "Reads a usage snapshot every 60 seconds. It is read-only and does not modify Codex requests.", language))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack {
                        SyncStatusBadge(state: store.syncState)
                        Spacer()
                        Button(uiText("刷新", "Refresh", language)) { store.sync() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }

                ControlSection(title: uiText("额度预热", "Quota prewarm", language), systemImage: "flame") {
                    Toggle(uiText("对这个账号启用", "Enable for this account", language), isOn: Binding(
                        get: { account.prewarmIncluded },
                        set: { store.setPrewarmIncluded($0, for: account) }
                    ))
                    .toggleStyle(.switch)
                    .disabled(account.isWeeklyOnly)
                    if account.isWeeklyOnly {
                        Text(uiText("Pro 周窗口账号默认跳过预热。", "Prewarm is skipped for weekly-only Pro accounts.", language))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Toggle(uiText("启用真实小请求", "Allow real tiny requests", language), isOn: $store.prewarmEnabled)
                            .toggleStyle(.switch)
                        DatePicker(uiText("时间 1", "Time 1", language), selection: $store.prewarmFirstTime, displayedComponents: .hourAndMinute)
                        DatePicker(uiText("时间 2", "Time 2", language), selection: $store.prewarmSecondTime, displayedComponents: .hourAndMinute)
                        DatePicker(uiText("时间 3", "Time 3", language), selection: $store.prewarmThirdTime, displayedComponents: .hourAndMinute)
                        Text(uiText("每天最多三个真实请求，可能消耗 ChatGPT 额度。默认关闭。", "Up to three real requests per day. They may consume ChatGPT allowance and are disabled by default.", language))
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    if !store.prewarmStatus.isEmpty {
                        Text(store.prewarmStatus)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                ControlSection(title: uiText("重置机会", "Usage-limit reset", language), systemImage: "arrow.clockwise.circle") {
                    Toggle(uiText("命中条件时提醒我", "Notify when conditions match", language), isOn: Binding(
                        get: { account.resetPolicyEnabled },
                        set: { store.setResetPolicyEnabled($0, for: account) }
                    ))
                    .toggleStyle(.switch)
                    Text(uiText("没有公开执行接口。应用只读判断，命中后打开官方 Usage 设置等待确认。", "No public execution API is available. The app only evaluates read-only data, then opens official Usage for confirmation.", language))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button {
                        openUsageSettings()
                    } label: {
                        Label(uiText("打开官方 Usage", "Open official Usage", language), systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    Text(uiText("周额度耗尽，或重置机会在 30 分钟内到期且周额度已使用时，才会进入候选。", "Candidate rules are weekly exhaustion, or expiry within 30 minutes while weekly usage is below 100%.", language))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                ControlSection(title: uiText("应用侧账号", "App account", language), systemImage: "person.crop.circle") {
                    Text(uiText("当前切换只影响 GPT Usage。它不会改变 ChatGPT 官方网页或桌面端会话。", "Switching here only affects GPT Usage. It does not change the official ChatGPT web or desktop session.", language))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button(uiText("添加另一个 OAuth 账号", "Add another OAuth account", language)) {
                        store.showingAddAccount = true
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
        }
    }
}

struct ControlSection<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    init(title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            content
        }
        .padding(.vertical, 15)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
}

struct OAuthAddAccountSheet: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(uiText("添加 ChatGPT 账号", "Add ChatGPT account", language))
                .font(.title2.bold())
            Label {
                Text(uiText("通过官方 OAuth 登录。应用会读取登录返回的邮箱、套餐和用量，不要求你填写邮箱、套餐或 Token。", "Sign in with official OAuth. The app reads the returned email, plan and usage. No email, plan or token fields are required.", language))
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "person.badge.key.fill")
                    .foregroundStyle(.blue)
            }
            Text(uiText("登录成功后，账号只会加入 GPT Usage 的本地账号列表，不会切换 ChatGPT 官方网页或桌面端会话。", "After sign-in, the account is added only to GPT Usage's local account list. It does not switch the official ChatGPT web or desktop session.", language))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(uiText("取消", "Cancel", language)) { store.showingAddAccount = false }
                Button(uiText("使用 OAuth 登录", "Sign in with OAuth", language)) {
                    store.showingAddAccount = false
                    store.connectChatGPT()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 430)
    }
}

struct QuotaHeroMetric: View {
    let title: String
    let value: String
    let subtitle: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(subtitle).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct InlineQuotaMetric: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

struct ControlCard<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    init(title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
            content
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
    }
}

struct ResetOpportunityCard: View {
    let account: UsageAccount
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(uiText("限额重置机会", "Usage-limit reset", language), systemImage: "arrow.clockwise.circle")
                    .font(.headline)
                Spacer()
            }
            if account.resetOpportunity.isKnown {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(account.resetOpportunity.availableCount ?? 0)")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.blue)
                    Text(uiText("次可用", "available", language))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let expiresAt = account.resetOpportunity.expiresAt {
                        Text(uiText("到期 ", "Expires ", language) + expiresAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(account.resetCandidateReason ?? uiText("当前没有触发自动提醒的条件。", "No automatic reminder condition is active.", language))
                    .font(.caption)
                    .foregroundStyle(account.resetCandidateReason == nil ? Color.secondary : Color.orange)
            } else {
                Text(uiText("暂无可用数据", "No data available", language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
    }
}

struct TokenDiagnosticsSection: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            TokenDiagnosticsContent(store: store)
                .padding(.top, 8)
        } label: {
            HStack {
                Label(uiText("会话 Token 诊断", "Session token diagnostics", language), systemImage: "chart.bar.xaxis")
                    .font(.headline)
                Spacer()
                Text(uiText("本机 Codex telemetry", "Local Codex telemetry", language))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
    }
}

struct TokenDiagnosticsContent: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        let usage = store.codexTokenUsage
        VStack(alignment: .leading, spacing: 12) {
            if usage.eventCount == 0 {
                Text(uiText("还没有可见的根会话 Token 事件。", "No visible root-session token events yet.", language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 10) {
                    TokenMetricCard(title: uiText("总 Token", "Total tokens", language), value: formatTokenCount(usage.totalTokens), tint: .blue)
                    TokenMetricCard(title: uiText("API 等效费用", "API-equivalent", language), value: usage.estimatedAPICostUSD.map(formatCost) ?? "—", tint: .green)
                }
                HStack(spacing: 10) {
                    TokenMetricCard(title: uiText("输入", "Input", language), value: formatTokenCount(usage.inputTokens), tint: .purple)
                    TokenMetricCard(title: uiText("输出", "Output", language), value: formatTokenCount(usage.outputTokens), tint: .green)
                    TokenMetricCard(title: uiText("首 Token", "TTFT", language), value: usage.firstTokenLatencyMilliseconds.map { "\(Int($0.rounded())) ms" } ?? "—", tint: .orange)
                    TokenMetricCard(title: uiText("输出速率", "Output rate", language), value: usage.outputTokensPerSecond.map { "\(Int($0.rounded())) tok/s" } ?? "—", tint: .blue)
                }
                Text(uiText("按实际请求模型分组", "Grouped by the actual request model", language))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(usage.modelBreakdown) { summary in
                    ModelUsageRow(summary: summary, showCost: store.showAPICostEstimate, language: language)
                }
            }
        }
    }
}

struct ModelUsageRow: View {
    let summary: CodexModelUsageSummary
    let showCost: Bool
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.model == "unknown" ? uiText("未标注模型", "Unknown model", language) : summary.model)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text(formatTokenCount(summary.usage.totalTokens))
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .foregroundStyle(.blue)
            }
            HStack(spacing: 12) {
                Text(uiText("输入", "Input", language) + " " + formatTokenCount(summary.usage.inputTokens))
                Text(uiText("输出", "Output", language) + " " + formatTokenCount(summary.usage.outputTokens))
                Text(uiText("请求", "Events", language) + " \(summary.usage.eventCount)")
                Spacer(minLength: 0)
                if showCost, let cost = summary.estimatedAPICostUSD {
                    Text(formatCost(cost)).foregroundStyle(.green)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(11)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }
}

enum UsageChartScope: Hashable {
    case current
    case history
}

struct ChartLegend: View {
    let color: Color
    let label: String
    let dashed: Bool

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 18, height: dashed ? 2 : 4)
                .overlay {
                    if dashed {
                        Rectangle()
                            .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                            .foregroundStyle(color)
                    }
                }
            Text(label)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

struct UsageHistoryChart: View {
    let account: UsageAccount
    let scope: UsageChartScope
    let showForecast: Bool
    @Environment(\.appLanguage) private var language

    private struct SeriesPoint {
        let date: Date
        let value: Double
    }

    private var windowKind: UsageWindowKind { account.primaryWindowKind }
    private var resetDate: Date { account.primaryResetDate }
    private var windowSeconds: Double { max(account.primaryWindowSeconds, 60) }

    private var actualPoints: [SeriesPoint] {
        let points = account.history.compactMap { point -> SeriesPoint? in
            let value = windowKind == .fiveHour ? point.fiveHourUsed : point.weeklyUsed
            let matchesWindow = windowKind == .fiveHour
                ? point.fiveHourWindowID == nil || point.fiveHourWindowID == windowID(resetDate: resetDate, seconds: 5 * 60 * 60)
                : point.weeklyWindowID == nil || point.weeklyWindowID == windowID(resetDate: account.weeklyResetDate ?? resetDate, seconds: 7 * 24 * 60 * 60)
            guard matchesWindow else { return nil }
            return SeriesPoint(date: point.timestamp, value: value)
        }
        if scope == .current {
            let start = resetDate.addingTimeInterval(-windowSeconds)
            return points.filter { $0.date >= start }.sorted { $0.date < $1.date }
        }
        return points.sorted { $0.date < $1.date }
    }

    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = 24
            let chartRect = CGRect(
                x: inset,
                y: 10,
                width: max(1, proxy.size.width - inset * 2),
                height: max(1, proxy.size.height - 34)
            )
            let firstDate = scope == .current ? resetDate.addingTimeInterval(-windowSeconds) : (actualPoints.first?.date ?? resetDate.addingTimeInterval(-windowSeconds))
            let lastDate = max(resetDate, actualPoints.last?.date ?? resetDate)
            let totalInterval = max(lastDate.timeIntervalSince(firstDate), 1)

            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    for fraction in [0.0, 0.5, 1.0] {
                        let y = chartRect.maxY - chartRect.height * fraction
                        var grid = Path()
                        grid.move(to: CGPoint(x: chartRect.minX, y: y))
                        grid.addLine(to: CGPoint(x: chartRect.maxX, y: y))
                        context.stroke(grid, with: .color(.secondary.opacity(0.16)), lineWidth: 1)
                    }

                    func point(_ seriesPoint: SeriesPoint) -> CGPoint {
                        let x = chartRect.minX + chartRect.width * CGFloat(seriesPoint.date.timeIntervalSince(firstDate) / totalInterval)
                        let y = chartRect.maxY - chartRect.height * CGFloat(min(max(seriesPoint.value, 0), 100) / 100)
                        return CGPoint(x: min(max(x, chartRect.minX), chartRect.maxX), y: y)
                    }

                    func path(for values: [SeriesPoint]) -> Path {
                        var path = Path()
                        for (index, item) in values.enumerated() {
                            let p = point(item)
                            if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        return path
                    }

                    if actualPoints.count >= 2 {
                        context.stroke(path(for: actualPoints), with: .color(.blue), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    } else if let only = actualPoints.first {
                        let p = point(only)
                        context.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(.blue))
                    }

                    let expectedStart = SeriesPoint(date: firstDate, value: 0)
                    let expectedEnd = SeriesPoint(date: resetDate, value: 100)
                    context.stroke(path(for: [expectedStart, expectedEnd]), with: .color(.secondary.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))

                    if showForecast, let last = actualPoints.last {
                        let recent = Array(actualPoints.suffix(min(actualPoints.count, 12)))
                        let meanTime = recent.map { $0.date.timeIntervalSinceReferenceDate }.reduce(0, +) / Double(recent.count)
                        let meanValue = recent.map(\.value).reduce(0, +) / Double(recent.count)
                        let denominator = recent.reduce(0) { partial, point in
                            partial + pow(point.date.timeIntervalSinceReferenceDate - meanTime, 2)
                        }
                        let numerator = recent.reduce(0) { partial, point in
                            partial + (point.date.timeIntervalSinceReferenceDate - meanTime) * (point.value - meanValue)
                        }
                        let regressionRate = denominator > 0 ? numerator / denominator : 0
                        let elapsed = max(last.date.timeIntervalSince(firstDate), windowSeconds * 0.05)
                        let baselineRate = max(last.value, 0) / elapsed
                        let rate = regressionRate > 0 ? regressionRate : baselineRate
                        let forecastValue = min(max(last.value + rate * max(resetDate.timeIntervalSince(last.date), 0), last.value), 100)
                        let end = SeriesPoint(date: resetDate, value: forecastValue)
                        context.stroke(path(for: [last, end]), with: .color(.purple), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                    }
                }

                VStack(alignment: .leading) {
                    Text("100%")
                    Spacer()
                    Text("50%")
                    Spacer()
                    Text("0%")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(height: chartRect.height)
                .offset(x: 0, y: chartRect.minY - 6)
            }
            .overlay(alignment: .bottomLeading) {
                Text(firstDate.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .overlay(alignment: .bottomTrailing) {
                Text(resetDate.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(uiText("额度用量曲线", "Quota usage chart", language))
    }

    private func windowID(resetDate: Date, seconds: Double) -> String {
        String(format: "%.0f-%.0f", resetDate.timeIntervalSince1970, seconds)
    }
}

struct PaceBadge: View {
    let value: Double
    @Environment(\.appLanguage) private var language

    var body: some View {
        Text("\(value >= 0 ? "+" : "")\(Int(value.rounded()))% \(uiText("配速", "pace", language))")
            .font(.caption.weight(.semibold))
            .foregroundStyle(value >= 0 ? .green : .orange)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background((value >= 0 ? Color.green : Color.orange).opacity(0.14), in: Capsule())
    }
}

struct SyncStatusBadge: View {
    let state: LiveSyncState
    @Environment(\.appLanguage) private var language

    var body: some View {
        HStack(spacing: 4) {
            if state == .loading {
                ProgressView().controlSize(.mini)
            } else {
                Circle()
                    .fill(state == .live ? .green : .secondary)
                    .frame(width: 6, height: 6)
            }
            Text(state.localizedLabel(language: language))
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(state == .live ? .green : .secondary)
    }
}

struct TokenMetricCard: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }
}

enum SettingsTab: Hashable {
    case accounts
    case menuBar
    case automation
    case general
}

struct SettingsView: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language
    @State private var selectedTab: SettingsTab = .accounts

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedTab) {
                Section(uiText("GPT Usage", "GPT Usage", language)) {
                    Label(uiText("账号", "Accounts", language), systemImage: "person.2")
                        .tag(SettingsTab.accounts)
                    Label(uiText("状态栏", "Menu Bar", language), systemImage: "menubar.rectangle")
                        .tag(SettingsTab.menuBar)
                    Label(uiText("自动化", "Automation", language), systemImage: "clock.arrow.circlepath")
                        .tag(SettingsTab.automation)
                    Label(uiText("通用", "General", language), systemImage: "gearshape")
                        .tag(SettingsTab.general)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle(uiText("设置", "Settings", language))
        } detail: {
            Group {
                switch selectedTab {
                case .accounts:
                    AccountSettingsView(store: store)
                case .menuBar:
                    MenuBarSettingsView(store: store)
                case .automation:
                    AutomationSettingsView(store: store)
                case .general:
                    GeneralSettingsView(store: store)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, minHeight: 600)
    }
}

struct AccountSettingsView: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(uiText("ChatGPT 账号", "ChatGPT accounts", language))
                        .font(.title2.bold())
                    Text(uiText("添加、切换和管理 GPT Usage 的本地账号", "Add, switch and manage local GPT Usage accounts", language))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    store.showingAddAccount = true
                } label: {
                    Label(uiText("添加账号", "Add account", language), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }

            if store.accounts.isEmpty {
                ContentUnavailableView(
                    uiText("暂无账号", "No accounts", language),
                    systemImage: "person.crop.circle.badge.plus",
                    description: Text(uiText("使用 OAuth 登录 ChatGPT。", "Sign in to ChatGPT with OAuth.", language))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.accounts) { account in
                        AccountSettingsRow(account: account, store: store)
                    }
                }
                .listStyle(.inset)
                .scrollIndicators(.hidden)
            }
        }
        .sheet(isPresented: $store.showingAddAccount) {
            OAuthAddAccountSheet(store: store)
        }
    }
}

struct AccountSettingsRow: View {
    let account: UsageAccount
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(uiText("加入状态栏轮换", "Include in menu-bar rotation", language), isOn: Binding(
                    get: { account.rotationIncluded },
                    set: { store.setRotationIncluded($0, for: account) }
                ))
                Toggle(uiText("额度预热", "Quota prewarm", language), isOn: Binding(
                    get: { account.prewarmIncluded },
                    set: { store.setPrewarmIncluded($0, for: account) }
                ))
                .disabled(account.isWeeklyOnly)
                Toggle(uiText("重置机会提醒", "Reset opportunity reminder", language), isOn: Binding(
                    get: { account.resetPolicyEnabled },
                    set: { store.setResetPolicyEnabled($0, for: account) }
                ))
                HStack {
                    Button(uiText("设为当前账号", "Use as current account", language)) { store.select(account) }
                        .disabled(store.selectedAccountID == account.id)
                    Spacer()
                    Button(uiText("移除账号", "Remove account", language), role: .destructive) { store.remove(account) }
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 8)
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(usageColor(account.usedPercent))
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.displayName)
                        .font(.body.weight(.medium))
                    Text("\(account.email) · \(account.plan)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if store.selectedAccountID == account.id {
                    Text(uiText("当前", "Current", language))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct MenuBarSettingsView: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        Form {
            Section(uiText("状态栏轮换", "Menu-bar rotation", language)) {
                Toggle(uiText("自动轮换已加入账号", "Rotate included accounts", language), isOn: $store.rotationEnabled)
                Picker(uiText("轮换间隔", "Rotation interval", language), selection: $store.rotationInterval) {
                    Text(uiText("10 秒", "10 seconds", language)).tag(10)
                    Text(uiText("15 秒", "15 seconds", language)).tag(15)
                    Text(uiText("30 秒", "30 seconds", language)).tag(30)
                    Text(uiText("1 分钟", "1 minute", language)).tag(60)
                }
                .disabled(!store.rotationEnabled)
            }
            Section(uiText("状态栏显示", "Status item", language)) {
                Text(uiText("状态栏显示当前选中账号的剩余额度。", "The status item shows the remaining allowance for the selected account.", language))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct AutomationSettingsView: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        Form {
            Section(uiText("实时同步", "Live sync", language)) {
                Toggle(uiText("自动刷新用量", "Refresh usage automatically", language), isOn: $store.automaticRefreshEnabled)
                HStack {
                    SyncStatusBadge(state: store.syncState)
                    Spacer()
                    Button(uiText("立即刷新", "Refresh now", language)) { store.sync() }
                }
            }
            Section(uiText("额度预热", "Quota prewarm", language)) {
                if store.prewarmTimes.isEmpty {
                    Text(uiText("尚未添加预热时间", "No prewarm times added", language))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(store.prewarmTimes.enumerated()), id: \.offset) { index, time in
                        HStack {
                            Text(uiText("时间 \(index + 1)", "Time \(index + 1)", language))
                            Spacer()
                            DatePicker(
                                "",
                                selection: Binding(
                                    get: { store.prewarmTimes[index] },
                                    set: { store.setPrewarmTime($0, at: index) }
                                ),
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                            Button(role: .destructive) {
                                store.removePrewarmTime(at: index)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                Button {
                    store.addPrewarmTime()
                } label: {
                    Label(uiText("添加预热时间", "Add prewarm time", language), systemImage: "plus")
                }
                if !store.prewarmStatus.isEmpty {
                    Text(store.prewarmStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section(uiText("重置机会", "Usage-limit reset", language)) {
                ForEach(store.accounts) { account in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.displayName)
                            Text(account.email).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { account.resetPolicyEnabled },
                            set: { store.setResetPolicyEnabled($0, for: account) }
                        ))
                        .labelsHidden()
                    }
                }
                Button(uiText("打开官方 Usage", "Open official Usage", language)) { openUsageSettings() }
            }
        }
        .formStyle(.grouped)
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language

    var body: some View {
        Form {
            Section(uiText("语言", "Language", language)) {
                Picker(uiText("界面语言", "Display language", language), selection: $store.language) {
                    ForEach(AppLanguage.allCases) { value in Text(value.title).tag(value) }
                }
            }
            Section(uiText("历史与费用", "History and cost", language)) {
                Toggle(uiText("记录用量历史", "Record usage history", language), isOn: $store.historyRecordingEnabled)
                Toggle(uiText("显示 API 等效费用估算", "Show API-equivalent estimate", language), isOn: $store.showAPICostEstimate)
            }
        }
        .formStyle(.grouped)
    }
}

private func formatTokenCount(_ value: Int64) -> String {
    if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
    if value >= 1_000 { return String(format: "%.1fK", Double(value) / 1_000) }
    return NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
}

private func formatCost(_ value: Double) -> String {
    String(format: "$%.4f", value)
}

struct UsageForecastResult {
    let endPercent: Double
    let exhaustionDate: Date?
    let resetDate: Date

    var exhaustsBeforeReset: Bool {
        guard let exhaustionDate else { return false }
        return exhaustionDate < resetDate.addingTimeInterval(-60)
    }

    func summary(language: AppLanguage) -> String {
        if let exhaustionDate, exhaustsBeforeReset {
            let date = formatForecastDate(exhaustionDate, language: language)
            return language.usesChinese ? "预计用完 \(date)" : "Runs out \(date)"
        }
        let remaining = Int(max(0, 100 - endPercent).rounded())
        return language.usesChinese ? "周期结束时剩余 \(remaining)%" : "\(remaining)% remaining at reset"
    }
}

private func formatForecastDate(_ date: Date, language: AppLanguage) -> String {
    let formatter = DateFormatter()
    formatter.locale = language.usesChinese ? Locale(identifier: "zh_CN") : Locale.current
    formatter.dateFormat = language.usesChinese ? "M月d日 HH:mm" : "MMM d, yyyy h:mm a"
    return formatter.string(from: date)
}

func usageForecast(account: UsageAccount, scope: UsageChartScope) -> UsageForecastResult? {
    let resetDate = account.primaryResetDate
    let windowSeconds = max(account.primaryWindowSeconds, 60)
    let values = account.history.map { point -> (Date, Double) in
        let value = account.primaryWindowKind == .fiveHour ? point.fiveHourUsed : point.weeklyUsed
        return (point.timestamp, value)
    }
    let start = resetDate.addingTimeInterval(-windowSeconds)
    let filtered = (scope == .current ? values.filter { $0.0 >= start } : values)
        .sorted { $0.0 < $1.0 }
    guard let last = filtered.last else { return nil }

    let recent = Array(filtered.suffix(min(filtered.count, 12)))
    let meanTime = recent.map { $0.0.timeIntervalSinceReferenceDate }.reduce(0, +) / Double(recent.count)
    let meanValue = recent.map { $0.1 }.reduce(0, +) / Double(recent.count)
    let denominator = recent.reduce(0) { partial, point in
        partial + pow(point.0.timeIntervalSinceReferenceDate - meanTime, 2)
    }
    let numerator = recent.reduce(0) { partial, point in
        partial + (point.0.timeIntervalSinceReferenceDate - meanTime) * (point.1 - meanValue)
    }
    let regressionRate = denominator > 0 ? numerator / denominator : 0
    let elapsed = max(last.0.timeIntervalSince(start), windowSeconds * 0.05)
    let baselineRate = max(last.1, 0) / elapsed
    let rate = regressionRate > 0 ? regressionRate : baselineRate
    let remainingSeconds = max(resetDate.timeIntervalSince(last.0), 0)
    let endPercent = min(max(last.1 + rate * remainingSeconds, last.1), 100)
    let secondsToFull = rate > 0 ? max(100 - last.1, 0) / rate : .infinity
    let exhaustionDate = secondsToFull.isFinite
        ? last.0.addingTimeInterval(secondsToFull)
        : nil
    return UsageForecastResult(
        endPercent: endPercent,
        exhaustionDate: exhaustionDate,
        resetDate: resetDate
    )
}

func projectedUsageEndPercent(account: UsageAccount, scope: UsageChartScope) -> Double? {
    usageForecast(account: account, scope: scope)?.endPercent
}

func usageColor(_ percent: Double) -> Color {
    percent < 55 ? .green : percent < 80 ? .yellow : .red
}

func paceString(_ value: Double) -> String {
    "\(value >= 0 ? "+" : "")\(Int(value.rounded()))%"
}

func openChatGPT() {
    guard let url = URL(string: "https://chatgpt.com") else { return }
    NSWorkspace.shared.open(url)
}

func openUsageSettings() {
    guard let url = URL(string: "https://chatgpt.com/#settings/usage") else {
        openChatGPT()
        return
    }
    NSWorkspace.shared.open(url)
}
