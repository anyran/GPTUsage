import AppKit
import Combine
import Foundation
import SwiftUI

struct NotificationSettingsView: View {
    @ObservedObject var alerts: QuotaAlerts
    let automaticRefresh: Bool
    @Environment(\.appLanguage) private var language

    private var zh: Bool { language.usesChinese }

    var body: some View {
        Form {
            Section {
                Toggle(zh ? "额度通知" : "Quota notifications", isOn: Binding(
                    get: { alerts.preferences.enabled },
                    set: { enabled in Task { await alerts.setEnabled(enabled) } }
                ))
                .disabled(alerts.requesting)
                .accessibilityIdentifier("quotaNotifications")
                if alerts.permission == .denied {
                    Label(zh ? "请在「系统设置 → 通知 → GPT Usage」中允许通知。" :
                            "Allow notifications in System Settings → Notifications → GPT Usage.",
                          systemImage: "bell.slash")
                        .foregroundStyle(.orange)
                } else if alerts.permission == .unavailable || alerts.deliveryFailed {
                    Label(zh ? "无法发送通知，请检查系统通知设置。" : "Check system notification settings. Delivery is unavailable.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                if !automaticRefresh {
                    Text(zh ? "自动刷新已关闭。仅在同步用量时检查提醒条件。" : "Automatic refresh is off. Alerts are checked when usage syncs.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } footer: {
                Text(zh ? "每个账号的五小时和每周窗口分别计算。首次同步只记录起点，后续按最新用量提醒。" :
                        "Each account’s 5-hour and weekly windows are tracked separately. The first sync sets the baseline.")
            }

            Section {
                ForEach(QuotaAlertPreferences.choices, id: \.self) { percent in
                    Toggle(zh ? "剩余 \(percent)%" : "\(percent)% remaining", isOn: Binding(
                        get: { alerts.preferences.thresholds.contains(percent) },
                        set: { alerts.setThreshold(percent, enabled: $0) }
                    ))
                }
            } header: {
                Text(zh ? "额度不足" : "Low quota")
            } footer: {
                Text(zh ? "每个阈值每周期只提醒一次。若同时跨过多个阈值，只发送最紧急的一条。" :
                        "Each threshold fires once per window. If several are crossed together, only the most urgent alert is sent.")
            }
            .disabled(!alerts.preferences.enabled)

            Section {
                Toggle(zh ? "额度恢复时提醒" : "Notify when quota recovers", isOn: Binding(
                    get: { alerts.preferences.recovery }, set: { alerts.setRecovery($0) }
                ))
                Toggle(zh ? "通知中显示账号名称" : "Show account name in notifications", isOn: Binding(
                    get: { alerts.preferences.includeName }, set: { alerts.setIncludeName($0) }
                ))
            } footer: {
                Text(zh ? "重置时间到达后，只有同步确认剩余额度增加才会通知。账号名称默认隐藏。" :
                        "After reset, a new sync must confirm an increase in remaining quota. Names are hidden by default.")
            }
            .disabled(!alerts.preferences.enabled)
        }
        .toggleStyle(.switch)
        .settingsForm()
        .task { await alerts.checkPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await alerts.checkPermission() }
        }
    }
}
