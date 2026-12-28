import Foundation
import SwiftUI

struct AccountComparisonView: View {
    @ObservedObject var store: UsageStore
    let select: (UsageAccount) -> Void
    @Environment(\.appLanguage) private var language
    @State private var order: ComparisonOrder = .allowance

    private var zh: Bool { language.usesChinese }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(zh ? "全部账号" : "All accounts")
                            .font(.title2.bold())
                        Text(zh ? "选择一行，查看该账号的用量走势。" : "Select a row to see usage trends for that account.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker(zh ? "排序" : "Sort", selection: $order) {
                        Text(zh ? "剩余额度最多" : "Most remaining").tag(ComparisonOrder.allowance)
                        Text(zh ? "最早重置" : "Next reset").tag(ComparisonOrder.reset)
                        Text(zh ? "邮箱" : "Email").tag(ComparisonOrder.name)
                    }
                    .fixedSize()
                }

                VStack(spacing: 0) {
                    HStack(spacing: 16) {
                        Text(zh ? "账号与套餐" : "Account and plan").frame(minWidth: 155, maxWidth: .infinity, alignment: .leading)
                        Text(zh ? "五小时剩余" : "5-hour remaining").frame(width: 142, alignment: .leading)
                        Text(zh ? "每周剩余" : "Weekly remaining").frame(width: 142, alignment: .leading)
                        Text(zh ? "上次同步" : "Last sync").frame(width: 108, alignment: .trailing)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.vertical, 12)

                    ForEach(order.sorted(store.accounts, now: store.clock)) { account in
                        Divider()
                        Button { select(account) } label: {
                            AccountComparisonRow(
                                account: account,
                                active: store.selectedAccountID == account.id,
                                state: store.state(for: account),
                                sameEmail: store.accounts.filter { $0.email.caseInsensitiveCompare(account.email) == .orderedSame }.count > 1
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(zh ? "选择此账号并查看概览" : "Select this account and show its overview")
                    }
                }
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .clipShape(RoundedRectangle(cornerRadius: 16))

                Text(zh ? "每列显示剩余额度与重置时间。按剩余额度排序时，取各账号已返回窗口中的最低剩余值。同步失败的账号保留上次读数。" :
                        "Each column shows remaining quota and reset time. Sorting uses the lowest remaining percentage across each account’s reported windows. Failed syncs retain the last reading.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 860)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct AccountComparisonRow: View {
    let account: UsageAccount
    let active: Bool
    let state: LiveSyncState
    let sameEmail: Bool
    @Environment(\.appLanguage) private var language

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                    Text(account.email).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(account.email)
                }
                HStack(spacing: 4) {
                    Text(account.plan)
                    if sameEmail, let identifier = account.link?.accountID {
                        Text("· …\(identifier.suffix(6))").monospacedDigit()
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .frame(minWidth: 155, maxWidth: .infinity, alignment: .leading)
            quota(.fiveHour)
            quota(.weekly)
            VStack(alignment: .trailing, spacing: 5) {
                SyncStatusBadge(state: state)
                Text(account.lastUpdated, format: .dateTime.month(.twoDigits).day().hour().minute())
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            .frame(width: 108, alignment: .trailing)
        }
        .padding(16)
        .background(active ? Color.accentColor.opacity(0.07) : .clear)
        .contentShape(Rectangle())
    }

    private func quota(_ kind: UsageWindowKind) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let value = account.comparisonWindow(kind) {
                Text("\(Int(value.remaining.rounded()))%")
                    .font(.headline.monospacedDigit())
                ProgressView(value: value.remaining, total: 100)
                    .progressViewStyle(.linear)
                    .tint(usageColor(100 - value.remaining))
                    .accessibilityLabel(kind == .fiveHour
                        ? (language.usesChinese ? "五小时剩余" : "5-hour remaining")
                        : (language.usesChinese ? "每周剩余" : "Weekly remaining"))
                if let reset = value.reset {
                    Text(reset, format: .dateTime.month(.twoDigits).day().hour().minute())
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                } else {
                    Text(language.usesChinese ? "重置时间未知" : "Reset unknown")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("—").foregroundStyle(.secondary)
                    .accessibilityLabel(language.usesChinese ? "未提供此窗口" : "Window not reported")
            }
        }
        .frame(width: 142, alignment: .leading)
    }
}
