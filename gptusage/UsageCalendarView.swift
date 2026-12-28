import Foundation
import SwiftUI

struct UsageCalendarView: View {
    @ObservedObject var store: UsageStore
    @Environment(\.appLanguage) private var language
    @State private var selection: Date?
    private var zh: Bool { language.usesChinese }
    private var locale: Locale { Locale(identifier: zh ? "zh_CN" : "en_US") }
    private var calendar: Calendar { .current }
    private var days: [Date: CodexTokenUsage] { store.calendarDays }
    private var today: Date { calendar.startOfDay(for: store.clock) }
    private var selected: Date { calendar.startOfDay(for: selection ?? days.keys.max() ?? today) }

    var body: some View {
        Group {
            if store.isScanningSessions && days.isEmpty {
                ProgressView(zh ? "正在读取本机 Codex 记录…" : "Reading local Codex sessions…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if days.isEmpty {
                ContentUnavailableView(
                    zh ? "暂无可按日期统计的记录" : "No dated usage yet",
                    systemImage: "calendar",
                    description: Text(zh ? "使用本机 Codex 后刷新。日历只统计带时间戳的根会话 Token 事件。" :
                                        "Refresh after using Codex on this Mac. The calendar includes only timestamped root-session token events.")
                )
            } else {
                let month = UsageMonth(containing: selected, days: days, calendar: calendar)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        navigation(month)
                        summary(month)
                        HStack(alignment: .top, spacing: 18) {
                            grid(month)
                                .frame(maxWidth: .infinity)
                            detail
                                .frame(width: 242, alignment: .leading)
                        }
                        notes
                    }
                    .frame(maxWidth: 900)
                    .padding(26)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .task { await store.loadCalendarIfNeeded() }
    }

    private func navigation(_ month: UsageMonth) -> some View {
        HStack(spacing: 12) {
            Text(month.start, format: .dateTime.year().month(.wide).locale(locale))
                .font(.title2.bold())
            Label(zh ? "本机 Codex" : "Local Codex", systemImage: "desktopcomputer")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer()
            Button { selection = month.selectedDay(inAdjacentMonth: -1, days: days, calendar: calendar) } label: {
                Image(systemName: "chevron.left")
            }
            .help(zh ? "上个月" : "Previous month")
            .disabled((days.keys.min() ?? today) >= month.start)
            Button(zh ? "今天" : "Today") { selection = today }
            Button { selection = month.selectedDay(inAdjacentMonth: 1, days: days, calendar: calendar) } label: {
                Image(systemName: "chevron.right")
            }
            .help(zh ? "下个月" : "Next month")
            .disabled(month.end > max(today, days.keys.max() ?? today))
        }
    }

    private func summary(_ month: UsageMonth) -> some View {
        HStack(spacing: 12) {
            TokenMetricCard(title: zh ? "当月 Token" : "Monthly tokens", value: formatTokenCount(month.totals.totalTokens), tint: .blue)
            TokenMetricCard(title: zh ? "活跃天数" : "Active days", value: "\(month.activeDays)", tint: .purple)
            TokenMetricCard(title: zh ? "单日峰值" : "Peak daily tokens", value: formatTokenCount(month.maxTokens), tint: .orange)
            if store.showAPICostEstimate {
                TokenMetricCard(title: zh ? "API 等效费用" : "API-equivalent", value: estimate(month.totals), tint: .green)
            }
        }
    }

    private func estimate(_ usage: CodexTokenUsage) -> String {
        guard let cost = usage.estimatedAPICostUSD else { return "—" }
        return (usage.hasUnpricedModels ? "≥ " : "") + formatCost(cost)
    }

    private func grid(_ month: UsageMonth) -> some View {
        let names = zh ? ["日", "一", "二", "三", "四", "五", "六"] : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return VStack(spacing: 14) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 36), spacing: 6), count: 7), spacing: 6) {
                ForEach(0..<7, id: \.self) { index in
                    Text(names[(index + calendar.firstWeekday - 1) % 7])
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                }
                ForEach(0..<month.leadingEmptyDays, id: \.self) { _ in
                    Color.clear.frame(height: 50).accessibilityHidden(true)
                }
                ForEach(month.dates, id: \.self) { day in
                    dayCell(day, maximum: month.maxTokens)
                }
            }
            HStack(spacing: 5) {
                Text(zh ? "少" : "Lower")
                ForEach(1..<6, id: \.self) { value in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.accentColor.opacity(0.04 + Double(value) * 0.08))
                        .frame(width: 14, height: 10)
                }
                Text(zh ? "多" : "Higher")
                Spacer()
                Text(zh ? "按当月每日 Token 数量着色" : "Color by daily tokens this month")
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func dayCell(_ day: Date, maximum: Int64) -> some View {
        let count = days[day]?.totalTokens
        let intensity = sqrt(Double(max(0, count ?? 0)) / Double(max(1, maximum)))
        let current = day == selected
        let summary = count.map { "\($0.formatted()) tokens" } ?? (zh ? "无记录" : "No events")
        return Button { selection = day } label: {
            VStack(spacing: 4) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.callout.weight(day == today || current ? .bold : .regular))
                    .foregroundStyle(day == today ? Color.accentColor : Color.primary)
                Text(count.map(formatTokenCount) ?? "–")
                    .font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(count == nil ? Color.secondary : Color.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(count == nil ? Color.secondary.opacity(0.055) : Color.accentColor.opacity(0.1 + 0.34 * intensity),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).stroke(current ? Color.accentColor : .clear, lineWidth: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(day > today && count == nil)
        .accessibilityLabel(day.formatted(.dateTime.month().day().locale(locale)) + " · " + summary)
        .accessibilityAddTraits(current ? .isSelected : [])
        .help(summary)
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(selected, format: .dateTime.month(.wide).day().weekday(.wide).locale(locale))
                .font(.headline)
            if let usage = days[selected] {
                VStack(alignment: .leading, spacing: 5) {
                    Text(usage.totalTokens.formatted()).font(.title.bold()).monospacedDigit().minimumScaleFactor(0.7)
                    Text(zh ? "当日 Token" : "Tokens for this day").font(.caption).foregroundStyle(.secondary)
                    if let yesterday = calendar.date(byAdding: .day, value: -1, to: selected),
                       let change = UsageMonth.change(from: days[yesterday], to: usage) {
                        Text((zh ? "较前一日 " : "vs. previous day ") + String(format: "%+.1f%%", change))
                            .font(.caption.weight(.medium)).monospacedDigit()
                    }
                }
                VStack(spacing: 8) {
                    LabeledContent(zh ? "输入" : "Input", value: usage.inputTokens.formatted())
                    LabeledContent(zh ? "输出" : "Output", value: usage.outputTokens.formatted())
                    LabeledContent(zh ? "事件数" : "Events", value: usage.eventCount.formatted())
                    if store.showAPICostEstimate {
                        LabeledContent(zh ? "API 等效费用" : "API-equivalent", value: estimate(usage))
                    }
                }
                .font(.callout.monospacedDigit())
                Divider()
                ForEach(usage.modelBreakdown) { item in
                    HStack {
                        Text(item.model == "unknown" && zh ? "未标注模型" : item.model)
                            .lineLimit(1).truncationMode(.middle).help(item.model)
                        Spacer(minLength: 6)
                        Text(formatTokenCount(item.usage.totalTokens)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.caption)
                }
            } else {
                Text(zh ? "当天没有可用的 Token 记录。" : "No token events for this day.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(zh ? "按本机时区汇总所有账号的 Codex 根会话。切换 ChatGPT 账号不会改变日历。" :
                    "Includes all local Codex root sessions in this Mac’s time zone. Switching ChatGPT accounts leaves this calendar unchanged.")
            if store.showAPICostEstimate {
                Text(zh ? "费用按已知模型的 API 单价估算，≥ 表示部分模型缺少价格。订阅账单以官方记录为准。" :
                        "Estimates use known API prices. ≥ means some models have no price. Check official records for subscription billing.")
            }
        }
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
