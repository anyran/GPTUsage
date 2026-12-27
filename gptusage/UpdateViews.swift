import SwiftUI

struct UpdateSettingsSection: View {
    @EnvironmentObject private var updates: UpdateController
    @Environment(\.appLanguage) private var language

    private var zh: Bool { language.usesChinese }

    var body: some View {
        Section(zh ? "软件更新" : "Software Update") {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                    .resizable()
                    .frame(width: 42, height: 42)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("GPT Usage \(updates.currentVersion)").font(.headline)
                    status
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Button(zh ? "检查更新" : "Check for Updates") { updates.check() }
                    .disabled(updates.isBusy)
                    .accessibilityIdentifier("checkForUpdates")
            }
            .padding(.vertical, 4)

            UpdateOffer()

            if case .failed(let error) = updates.phase {
                VStack(alignment: .leading, spacing: 5) {
                    Label(error.description(chinese: zh), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    if updates.available == nil {
                        Link(zh ? "查看 GitHub 发布页" : "View GitHub Releases", destination: GitHubRelease.releases)
                    }
                }
                .font(.callout)
            }

            Toggle(isOn: $updates.automatic) {
                Text(zh ? "自动检查更新" : "Automatically check for updates")
                Text(zh ? "每天检查一次，由你决定何时安装。" : "Checks daily. You choose when to install.")
            }
            .toggleStyle(.switch)
            .accessibilityLabel(zh ? "自动检查更新" : "Automatically check for updates")
            .accessibilityIdentifier("automaticUpdates")
        }
    }

    @ViewBuilder private var status: some View {
        if updates.phase == .checking {
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text(zh ? "正在检查更新…" : "Checking for updates…")
            }
        } else if let date = updates.lastChecked {
            let locale = Locale(identifier: zh ? "zh_CN" : "en_US")
            let stamp = date.formatted(.dateTime.month().day().hour().minute().locale(locale))
            let prefix = updates.phase == .current
                ? (zh ? "暂无可用更新 · " : "Up to date · ") : ""
            Text(prefix + (zh ? "上次检查 " : "Last checked ") + stamp)
        } else {
            Text(zh ? "从 GitHub 获取正式版" : "Stable releases from GitHub")
        }
    }
}

/// Shared between the menu bar and settings so a download continues when either view closes.
struct UpdateOffer: View {
    @EnvironmentObject private var updates: UpdateController
    @Environment(\.appLanguage) private var language
    var compact = false
    private var zh: Bool { language.usesChinese }

    var body: some View {
        if let release = updates.available {
            VStack(alignment: .leading, spacing: 7) {
                switch updates.phase {
                case .downloading(let progress):
                    HStack {
                        Text(zh ? "正在下载 \(release.version)" : "Downloading \(release.version)")
                        Spacer()
                        Text(progress, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                        Button(zh ? "取消" : "Cancel") { updates.cancelDownload() }
                            .controlSize(.small)
                    }
                    ProgressView(value: progress)
                case .verifying, .restarting:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        if updates.phase == .verifying {
                            Text(zh ? "正在验证安装包…" : "Verifying update…")
                        } else {
                            Text(zh ? "正在安装并重新启动…" : "Installing and restarting…")
                        }
                    }
                default:
                    let canInstall = updates.canReplace
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(zh ? "新版本 \(release.version)" : "Version \(release.version) available")
                                .font(.callout.weight(.medium))
                            HStack(spacing: 6) {
                                Link(zh ? "更新说明" : "Release notes", destination: release.page)
                                Text(ByteCountFormatter.string(fromByteCount: Int64(release.size), countStyle: .file))
                                    .foregroundStyle(.secondary)
                            }
                            .font(.caption)
                        }
                        Spacer(minLength: 0)
                        if canInstall {
                            Button(zh ? "下载并安装" : (compact ? "Install Update" : "Download and Install")) {
                                updates.install()
                            }
                                .buttonStyle(.borderedProminent)
                                .fixedSize()
                                .disabled(updates.isBusy)
                                .accessibilityIdentifier("installUpdate")
                                .help(zh ? "验证通过后将自动重启 GPT Usage" : "GPT Usage will restart after verification")
                        } else {
                            Link(zh ? "查看发布页" : "View release", destination: release.page)
                                .fixedSize()
                        }
                    }
                    if !canInstall, updates.phase == .available {
                        Text(zh ? "请将应用移到可写的「应用程序」文件夹后再更新。" : "Move the app to a writable Applications folder to update.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if compact, case .failed(let error) = updates.phase {
                        Text(error.description(chinese: zh))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.vertical, compact ? 0 : 4)
        }
    }
}

private extension UpdateFailure {
    func description(chinese: Bool) -> String {
        switch self {
        case .network: return chinese ? "无法连接 GitHub，请检查网络后重试。" : "Couldn’t reach GitHub. Check your connection and try again."
        case .rateLimited: return chinese ? "GitHub 暂时限制了请求，请稍后再试。" : "GitHub is limiting requests. Try again later."
        case .invalidRelease: return chinese ? "发布信息或附件不完整，请稍后重试。" : "Release details or files are incomplete. Try again later."
        case .checksum: return chinese ? "下载文件校验失败，已停止安装。" : "Checksum mismatch. Installation stopped."
        case .location: return chinese ? "当前位置无法写入，请通过发布页手动安装。" : "This location is not writable. Install manually from the release page."
        case .diskImage: return chinese ? "无法打开或复制安装包，请检查磁盘空间后重试。" : "Couldn’t open or copy the update. Check free disk space."
        case .invalidApp: return chinese ? "应用标识、版本或签名不符，已停止安装。" : "App identity, version or signature mismatch. Installation stopped."
        case .unsupportedSystem: return chinese ? "新版本与此 Mac 或当前 macOS 不兼容。" : "This update isn’t compatible with your Mac or macOS version."
        case .replacement: return chinese ? "无法替换应用，原版本已保留。" : "Couldn’t replace the app. The previous version is intact."
        case .relaunch: return chinese ? "新版本启动失败，已恢复原版本。" : "The new app couldn’t start. The previous version was restored."
        case .recovery: return chinese ? "无法自动恢复原版本，请从发布页重新安装。" : "Automatic recovery failed. Reinstall from the release page."
        }
    }
}
