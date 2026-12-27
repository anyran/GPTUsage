import AppKit
import Combine
import Foundation

nonisolated protocol UpdateSource: Sendable {
    func latest() async throws -> GitHubRelease
    func download(_ release: GitHubRelease, progress: @escaping @MainActor @Sendable (Double) -> Void) async throws -> Data
}

extension GitHubUpdateClient: UpdateSource {}

@MainActor
final class UpdateController: ObservableObject {
    enum Phase: Equatable {
        case idle, checking, current, available
        case downloading(Double), verifying, restarting
        case failed(UpdateFailure)
    }

    private enum Key {
        static let automatic = "updates.automatic"
        static let checked = "updates.lastCheck"
        static let latest = "updates.latestVersion"
    }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var available: GitHubRelease?
    @Published private(set) var lastChecked: Date?
    @Published var automatic: Bool {
        didSet {
            defaults?.set(automatic, forKey: Key.automatic)
            schedule(after: phase == .idle ? 0 : nil)
        }
    }

    let currentVersion: String
    let appURL: URL
    private let defaults: UserDefaults?
    private let source: any UpdateSource
    private var timer: Task<Void, Never>?
    private var work: Task<Void, Never>?

    var isBusy: Bool {
        switch phase {
        case .checking, .downloading, .verifying, .restarting: return true
        default: return false
        }
    }

    var canReplace: Bool {
        switch phase {
        case .failed(.location), .failed(.replacement), .failed(.recovery),
             .failed(.invalidApp), .failed(.unsupportedSystem), .failed(.checksum):
            return false
        default: break
        }
        return UpdateInstaller.supportsReplacement(at: appURL)
    }

    init(defaults: UserDefaults?,
         currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
         appURL: URL = Bundle.main.bundleURL,
         source: any UpdateSource = GitHubUpdateClient()) {
        self.defaults = defaults
        self.currentVersion = currentVersion
        self.appURL = appURL
        self.source = source
        automatic = defaults?.object(forKey: Key.automatic) as? Bool ?? (defaults != nil)
        lastChecked = defaults?.object(forKey: Key.checked) as? Date
        if let installed = UpdateVersion(currentVersion),
           let latest = defaults?.string(forKey: Key.latest).flatMap(UpdateVersion.init),
           latest <= installed, lastChecked != nil {
            phase = .current
        }
        // Refresh previously offered updates on launch instead of trusting a saved download URL.
        schedule(after: phase == .current ? nil : 0)
    }

    deinit {
        timer?.cancel()
        work?.cancel()
    }

    static func nextCheckDelay(lastChecked: Date?, now: Date) -> TimeInterval {
        guard let lastChecked, lastChecked <= now else { return 0 }
        return max(0, 24 * 3600 - now.timeIntervalSince(lastChecked))
    }

    private func schedule(after delay: TimeInterval? = nil) {
        timer?.cancel()
        guard automatic, defaults != nil else { return }
        let seconds = delay ?? Self.nextCheckDelay(lastChecked: lastChecked, now: .now)
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, !Task.isCancelled, self.automatic else { return }
            if self.isBusy {
                self.schedule(after: 3600)
            } else {
                self.check()
            }
        }
    }

    @discardableResult
    func check() -> Task<Void, Never>? {
        guard !isBusy else { return nil }
        phase = .checking
        timer?.cancel()
        work = Task {
            defer { work = nil }
            do {
                let release = try await source.latest()
                guard UpdateVersion(currentVersion) != nil else { throw UpdateFailure.invalidApp }
                let now = Date()
                lastChecked = now
                defaults?.set(now, forKey: Key.checked)
                defaults?.set(release.version, forKey: Key.latest)
                available = release.isNewer(than: currentVersion) ? release : nil
                phase = available == nil ? .current : .available
                schedule()
            } catch {
                // Don't offer a previously cached download after its release was withdrawn.
                available = nil
                phase = .failed(error as? UpdateFailure ?? .network)
                schedule(after: 3600)
            }
        }
        return work
    }

    func cancelDownload() {
        if case .downloading = phase { work?.cancel() }
    }

    @discardableResult
    func install() -> Task<Void, Never>? {
        guard !isBusy, let release = available, release.isNewer(than: currentVersion) else { return nil }
        guard canReplace else {
            if phase == .available { phase = .failed(.location) }
            return nil
        }
        phase = .downloading(0)
        work = Task {
            defer { work = nil }
            do {
                let data = try await source.download(release) { fraction in
                    guard case .downloading(let previous) = self.phase, fraction > previous else { return }
                    self.phase = .downloading(fraction)
                }
                try Task.checkCancellation()
                phase = .verifying
                let staged = try await UpdateInstaller.stage(data, release: release, at: appURL)
                phase = .restarting
                try await staged.install(relaunch: gptusageApp.launchReplacement)
                NSApplication.shared.terminate(nil)
            } catch {
                if Task.isCancelled {
                    phase = .available
                } else {
                    let fallback: UpdateFailure = phase == .verifying ? .diskImage : .network
                    phase = .failed(error as? UpdateFailure ?? fallback)
                }
            }
        }
        return work
    }
}
