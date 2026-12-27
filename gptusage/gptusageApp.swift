import AppKit
import Darwin
import SwiftUI

private final class SingleInstanceGuard {
    private let fileDescriptor: Int32

    init?() {
        let path = "/tmp/com.msoox.gptusage.instance.lock"
        let descriptor = open(path, O_CREAT | O_RDWR, 0o600)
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
private let gptUsageInstanceGuard = gptUsageIsTestHost ? nil : SingleInstanceGuard()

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

    init() {
        // A hosted unit test must never load a real account or start background requests.
        let store = UsageStore(defaults: gptUsageIsTestHost ? nil : .standard)
        _store = StateObject(wrappedValue: store)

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

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopover(store: store)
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

        Window("GPT Usage Settings", id: "settings") {
            SettingsView(store: store)
                .environment(\.appLanguage, store.language)
        }
        .defaultSize(width: 700, height: 660)

        Settings {
            SettingsView(store: store)
                .frame(width: 700, height: 660)
                .environment(\.appLanguage, store.language)
        }
    }
}
