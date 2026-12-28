import AppKit
import Darwin
import SwiftUI

private final class SingleInstanceGuard {
    private let fileDescriptor: Int32

    init?() {
        let path = "/tmp/com.msoox.gptusage.instance.lock"
        let descriptor = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return nil
        }
        fileDescriptor = descriptor
    }

    deinit {
        flock(fileDescriptor, LOCK_UN)
        close(fileDescriptor)
    }
}

private let gptUsageIsTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
@MainActor private var gptUsageInstanceGuard = gptUsageIsTestHost ? nil : SingleInstanceGuard()

/// A diagnostic entry point used by release verification. The normal app remains
/// menu-bar-only and opens this same dashboard from the popover's `openWindow`
/// action. Keeping the diagnostic window separate lets us inspect a mounted DMG
/// without changing the user's normal launch behavior.
@MainActor
private final class DashboardVerificationWindow {
    static let shared = DashboardVerificationWindow()
    private var controller: NSWindowController?

    func show(store: UsageStore) {
        NSApplication.shared.setActivationPolicy(.regular)
        if let window = controller?.window {
            window.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }

        let root = DashboardView(store: store)
            .environment(\.appLanguage, store.language)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "GPT Usage"
        window.contentView = NSHostingView(rootView: root)
        window.center()
        window.isReleasedWhenClosed = false
        controller = NSWindowController(window: window)
        controller?.showWindow(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

@main
struct gptusageApp: App {
    @StateObject private var store: UsageStore
    @StateObject private var updates: UpdateController

    init() {
        // Test hosts and duplicate processes must never start account or update requests.
        let active = !gptUsageIsTestHost && gptUsageInstanceGuard != nil
        let store = UsageStore(defaults: active ? .standard : nil)
        _store = StateObject(wrappedValue: store)
        let updates = UpdateController(defaults: active ? .standard : nil)
        _updates = StateObject(wrappedValue: updates)

        if !gptUsageIsTestHost && gptUsageInstanceGuard == nil {
            DispatchQueue.main.async {
                NSApplication.shared.terminate(nil)
            }
        } else if CommandLine.arguments.contains("--open-dashboard") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                DashboardVerificationWindow.shared.show(store: store)
            }
        }
    }

    /// Keep the original process alive until Launch Services has started the replacement.
    /// If launch fails the installer swaps the original bundle back into position.
    @MainActor
    static func launchReplacement(at url: URL) async throws {
        guard !gptUsageIsTestHost, gptUsageInstanceGuard != nil else { throw UpdateFailure.relaunch }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = NSApplication.shared.isActive
        gptUsageInstanceGuard = nil
        do {
            let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  app.bundleIdentifier == Bundle.main.bundleIdentifier,
                  app.bundleURL?.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path
            else { throw UpdateFailure.relaunch }
            for _ in 0..<100 {
                if app.isTerminated { throw UpdateFailure.relaunch }
                if app.isFinishedLaunching {
                    // A duplicate rejected by the single-instance guard can briefly
                    // report a finished launch before terminating on the main queue.
                    try await Task.sleep(for: .milliseconds(500))
                    guard !app.isTerminated else { throw UpdateFailure.relaunch }
                    return
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            app.terminate()
            for _ in 0..<20 where !app.isTerminated {
                try await Task.sleep(for: .milliseconds(100))
            }
            throw UpdateFailure.relaunch
        } catch {
            gptUsageInstanceGuard = SingleInstanceGuard()
            throw error
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopover(store: store)
                .environmentObject(updates)
                .environment(\.appLanguage, store.language)
        } label: {
            StatusItemLabel(account: store.selectedAccount)
        }
        .menuBarExtraStyle(.window)

        Window("GPT Usage", id: "dashboard") {
            DashboardView(store: store)
                .frame(minWidth: 780, minHeight: 680)
                .environment(\.appLanguage, store.language)
        }
        .defaultSize(width: 920, height: 760)

        Window("GPT Usage · ChatGPT", id: "sign-in") {
            SignInWindow(store: store, login: store.signIn)
                .environment(\.appLanguage, store.language)
        }
        .windowResizability(.contentSize)

        Window("GPT Usage Settings", id: "settings") {
            SettingsView(store: store)
                .environmentObject(updates)
                .environment(\.appLanguage, store.language)
        }
        .defaultSize(width: 760, height: 620)

        Settings {
            SettingsView(store: store)
                .frame(width: 760, height: 620)
                .environmentObject(updates)
                .environment(\.appLanguage, store.language)
        }
    }
}
