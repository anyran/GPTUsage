import AppKit
import Combine
import ServiceManagement
import SwiftUI

nonisolated protocol LoginItemService: Sendable {
    func status() async -> SMAppService.Status
    func register() async throws
    func unregister() async throws
}

/// Run the synchronous Service Management calls off the main thread.
actor MainAppLoginItem: LoginItemService {
    func status() -> SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
}

private extension SMAppService.Status {
    // macOS can return notFound before a main app has its first login-item record.
    var hasNoRecord: Bool { self == .notRegistered || self == .notFound }
}

@MainActor
final class LoginItemController: ObservableObject {
    enum Issue: Equatable {
        case temporaryLocation, unavailable, approvalRequired, enableFailed, disableFailed
    }

    @Published private(set) var status: SMAppService.Status?
    @Published private(set) var isChanging = false
    @Published private(set) var issue: Issue?
    private let service: any LoginItemService
    private var revision = 0

    init(service: any LoginItemService = MainAppLoginItem(), appURL: URL = Bundle.main.bundleURL) {
        self.service = service
        // A mounted installer or a translocated copy can disappear before the next login.
        if appURL.pathComponents.contains("AppTranslocation") ||
            (try? appURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            issue = .temporaryLocation
        }
    }

    var isEnabled: Bool { status == .enabled }
    var canToggle: Bool {
        !isChanging && (isEnabled || status?.hasNoRecord == true)
    }

    func refresh() async {
        guard !isChanging, issue != .temporaryLocation else { return }
        revision += 1
        let request = revision
        let observed = await service.status()
        guard request == revision else { return }
        apply(observed)
    }

    func setEnabled(_ enabled: Bool) async {
        guard !isChanging, issue != .temporaryLocation else { return }
        revision += 1
        isChanging = true
        defer { isChanging = false }

        // System Settings may have changed the item since the switch was drawn.
        let before = await service.status()
        apply(before)
        guard (enabled && before.hasNoRecord) ||
              (!enabled && (before == .enabled || before == .requiresApproval)) else { return }

        // A concurrent change can produce an error even if the requested state
        // was reached. Reconcile with macOS before reporting failure.
        var registrationError: NSError?
        do {
            if enabled {
                try await service.register()
            } else {
                try await service.unregister()
            }
        } catch {
            registrationError = error as NSError
        }
        let after = await service.status()
        apply(after)
        if enabled && after.hasNoRecord {
            issue = registrationError?.code == kSMErrorLaunchDeniedByUser ? .approvalRequired : .enableFailed
        } else if !enabled && (after == .enabled || after == .requiresApproval) {
            issue = .disableFailed
        }
    }

    private func apply(_ observed: SMAppService.Status) {
        status = observed
        switch observed {
        case .enabled, .notRegistered, .notFound: issue = nil
        case .requiresApproval: issue = .approvalRequired
        @unknown default: issue = .unavailable
        }
    }
}

struct LoginItemSettingsRow: View {
    @Environment(\.appLanguage) private var language
    @StateObject private var login = LoginItemController()

    private var zh: Bool { language.usesChinese }

    var body: some View {
        Toggle(zh ? "登录时启动 GPT Usage" : "Launch GPT Usage at login", isOn: Binding(
            get: { login.isEnabled },
            set: { enabled in Task { await login.setEnabled(enabled) } }
        ))
        .toggleStyle(.switch)
        .disabled(!login.canToggle)
        .accessibilityIdentifier("launchAtLogin")
        .task { await login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await login.refresh() }
        }

        if let issue = login.issue {
            HStack(spacing: 10) {
                Text(message(for: issue))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if issue != .temporaryLocation {
                    Spacer(minLength: 0)
                    if login.status == .requiresApproval {
                        Button(zh ? "移除登录项" : "Remove Item") {
                            Task { await login.setEnabled(false) }
                        }
                    }
                    Button(zh ? "打开登录项…" : "Open Login Items…") {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                    .accessibilityIdentifier("openLoginItems")
                }
            }
            .controlSize(.small)
            .disabled(login.isChanging)
        }
    }

    private func message(for issue: LoginItemController.Issue) -> String {
        switch issue {
        case .temporaryLocation:
            return zh ? "请将 GPT Usage 拖到「应用程序」并从那里打开。" : "Move GPT Usage to Applications and open it there."
        case .unavailable:
            return zh ? "macOS 暂时找不到此登录项。" : "macOS can’t find this login item."
        case .approvalRequired:
            return zh ? "需要在系统设置中允许。" : "Approval is required in System Settings."
        case .enableFailed:
            return zh ? "未能启用登录项，请重试。" : "Couldn’t enable the login item. Try again."
        case .disableFailed:
            return zh ? "未能移除登录项，请重试。" : "Couldn’t remove the login item. Try again."
        }
    }
}
