import AppKit
import SwiftUI

extension UsageStore {
    func presentSignIn(_ openWindow: OpenWindowAction, for account: UsageAccount? = nil, startImmediately: Bool = false) {
        signIn.prepare(for: account)
        NSApplication.shared.setActivationPolicy(.regular)
        openWindow(id: "sign-in")
        NSApplication.shared.activate(ignoringOtherApps: true)
        if startImmediately { signIn.start(in: self) }
    }
}

struct SignInWindow: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var login: SignInController
    @Environment(\.appLanguage) private var language
    @Environment(\.dismissWindow) private var dismissWindow

    private var zh: Bool { language.usesChinese }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "person.badge.key.fill")
                    .font(.title)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(login.target == nil ? (zh ? "连接 ChatGPT" : "Connect ChatGPT") : (zh ? "重新授权" : "Reconnect account"))
                        .font(.title2.bold())
                    Text(login.target?.email ?? (zh ? "凭据保存在这台 Mac 的钥匙串中。" : "Credentials stay in this Mac’s Keychain."))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack(spacing: 12) { actions }
        }
        .padding(26)
        .frame(width: 500)
        .onDisappear { login.cancel(chinese: zh) }
    }

    @ViewBuilder private var content: some View {
        switch login.phase {
        case .ready:
            Text(zh ? "在浏览器中登录，授权 GPT Usage 读取邮箱、订阅套餐和用量。此操作不会改写 Codex 的登录文件。" :
                    "Sign in with your browser to share your email, plan and usage. GPT Usage leaves your Codex sign-in file unchanged.")
                .foregroundStyle(.secondary)
        case .starting, .waiting, .exchanging, .checking:
            VStack(alignment: .leading, spacing: 14) {
                step(0, zh ? "启动本机回调服务" : "Start the local callback listener")
                step(1, zh ? "在浏览器中完成授权" : "Approve access in your browser")
                step(2, zh ? "获取凭据并保存到钥匙串" : "Exchange and save credentials in Keychain")
                step(3, zh ? "读取套餐与用量" : "Load your plan and usage")
                if login.reopenFailed, case .waiting = login.phase {
                    Text(zh ? "无法打开浏览器，请检查默认浏览器设置。" : "Check your default browser settings.")
                        .foregroundStyle(.orange)
                }
            }
            .padding(16)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        case let .connected(id):
            VStack(alignment: .leading, spacing: 8) {
                Label(zh ? "已连接" : "Connected", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(.green)
                if let account = store.accounts.first(where: { $0.id == id }) {
                    Text(account.email).lineLimit(1).truncationMode(.middle)
                    let remaining = Int(account.remainingPercent.rounded())
                    Text("\(account.plan) · " + (zh ? "剩余 \(remaining)%" : "\(remaining)% remaining"))
                        .foregroundStyle(.secondary)
                }
            }
        case let .saved(message):
            VStack(alignment: .leading, spacing: 6) {
                Label(zh ? "已登录，用量尚未同步" : "Signed in, usage unavailable", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline).foregroundStyle(.orange)
                Text(message).foregroundStyle(.secondary)
            }
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red)
        case .cancelled:
            Label(zh ? "登录已取消" : "Sign-in cancelled", systemImage: "xmark.circle").foregroundStyle(.secondary)
        }
    }

    private var activeStep: Int {
        switch login.phase {
        case .starting: return 0
        case .waiting: return 1
        case .exchanging: return 2
        default: return 3
        }
    }

    private func step(_ index: Int, _ label: String) -> some View {
        HStack(spacing: 10) {
            Group {
                if activeStep > index {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if activeStep == index {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "circle").foregroundStyle(.tertiary)
                }
            }
            .frame(width: 18)
            Text(label)
                .foregroundStyle(activeStep == index ? Color.primary : Color.secondary)
                .fontWeight(activeStep == index ? .semibold : .regular)
            Spacer(minLength: 4)
            if case let .waiting(deadline) = login.phase, index == 1 {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let seconds = max(0, Int(ceil(deadline.timeIntervalSince(timeline.date))))
                    Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(zh ? "授权剩余时间" : "Time remaining")
                }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if login.phase.running {
            if case .waiting = login.phase {
                Button(zh ? "重新打开浏览器" : "Reopen browser") { login.reopen() }
            }
            Spacer()
            Button(login.phase == .checking ? (zh ? "停止同步" : "Stop syncing") : (zh ? "取消登录" : "Cancel sign-in")) {
                login.cancel(chinese: zh)
            }
            .keyboardShortcut(.cancelAction)
        } else if case .connected = login.phase {
            Spacer()
            Button(zh ? "完成" : "Done") { dismissWindow(id: "sign-in") }.keyboardShortcut(.defaultAction)
        } else {
            Button(zh ? "关闭" : "Close") { dismissWindow(id: "sign-in") }.keyboardShortcut(.cancelAction)
            Spacer()
            if case .saved = login.phase {
                Button(zh ? "重新登录" : "Sign in again") { login.start(in: store) }
                Button(zh ? "重试同步" : "Retry sync") { login.retryUsage(in: store) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            } else {
                Button(login.phase == .ready ? (zh ? "在浏览器中登录" : "Sign in with browser") : (zh ? "重试" : "Try again")) {
                    login.start(in: store)
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
    }
}

struct PendingAccountRow: View {
    @ObservedObject var store: UsageStore
    let account: PendingAccount
    @Environment(\.appLanguage) private var language
    @State private var confirm = false
    private var zh: Bool { language.usesChinese }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(account.label).lineLimit(1).truncationMode(.middle)
                Text(zh ? "OAuth 已保存 · 等待首次同步" : "OAuth saved · Awaiting first sync")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(zh ? "同步" : "Sync") { store.sync() }.disabled(store.isRefreshing)
            Button(zh ? "移除" : "Remove", role: .destructive) { confirm = true }
        }
        .buttonStyle(.bordered)
        .padding(.vertical, 8)
        .confirmationDialog(zh ? "从钥匙串移除 \(account.label)？" : "Remove \(account.label) from Keychain?",
                            isPresented: $confirm, titleVisibility: .visible) {
            Button(zh ? "移除" : "Remove", role: .destructive) { store.removePending(account) }
        }
    }
}
