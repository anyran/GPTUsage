import Foundation

enum CodexLoginStatus: Equatable {
    case missing, unreadable, hidden, available

    func label(chinese: Bool) -> String {
        switch self {
        case .missing: return chinese ? "未找到登录缓存" : "No sign-in file"
        case .unreadable: return chinese ? "无法读取登录缓存" : "Can’t read sign-in file"
        case .hidden: return chinese ? "已隐藏此账号" : "Account hidden"
        case .available: return chinese ? "已检测到登录缓存" : "Sign-in file detected"
        }
    }
}

/// Observe just the metadata of one file, including the inode so that an
/// atomic replacement is detected even with identical size and modification time.
struct CodexFileStamp: Equatable {
    let number: UInt64
    let size: UInt64
    let modified: Date

    static func read(_ file: URL) -> Self? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let modified = attributes[.modificationDate] as? Date else { return nil }
        return Self(number: (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0,
                    size: (attributes[.size] as? NSNumber)?.uint64Value ?? 0, modified: modified)
    }
}

@MainActor
final class CodexLoginWatcher {
    private var task: Task<Void, Never>?

    func stop() {
        task?.cancel()
        task = nil
    }

    deinit { task?.cancel() }

    func start(file: URL, interval: Duration = .seconds(5), settle: Duration = .milliseconds(350),
               changed: @escaping @MainActor () -> Void) {
        stop()
        let initial = CodexFileStamp.read(file)
        task = Task {
            var previous = initial
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: interval, tolerance: interval / 10)
                    guard CodexFileStamp.read(file) != previous else { continue }
                    // Allow short write/rename sequences to settle before reading the login.
                    try await Task.sleep(for: settle)
                } catch { return }
                guard !Task.isCancelled else { return }
                let current = CodexFileStamp.read(file)
                guard current != previous else { continue }
                previous = current
                changed()
            }
        }
    }
}
