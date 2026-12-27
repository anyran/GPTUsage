import Darwin
import Foundation
import Security

/// Stage next to the installed app, so a single filesystem swap can restore the old bundle.
nonisolated struct StagedUpdate: Sendable {
    let destination: URL
    let directory: URL
    var candidate: URL { directory.appending(path: "GPT Usage.app", directoryHint: .isDirectory) }

    private func exchange() throws {
        let result = destination.withUnsafeFileSystemRepresentation { target in
            candidate.withUnsafeFileSystemRepresentation { staged -> Int32 in
                guard let target, let staged else { return -1 }
                return renamex_np(target, staged, UInt32(RENAME_SWAP))
            }
        }
        guard result == 0 else { throw UpdateFailure.replacement }
    }

    func discard() {
        try? FileManager.default.removeItem(at: directory)
    }

    @MainActor
    func install(relaunch: (URL) async throws -> Void) async throws {
        do {
            try exchange()
        } catch {
            discard()
            throw error
        }

        do {
            try await relaunch(destination)
        } catch {
            do {
                try exchange()
            } catch {
                // The previous copy is still in the private staging directory. Never delete it.
                throw UpdateFailure.recovery
            }
            discard()
            throw UpdateFailure.relaunch
        }
        discard()
    }
}

nonisolated enum UpdateInstaller {
    static let identifier = "com.msoox.gptusage"

    static func supportsReplacement(at app: URL) -> Bool {
        let manager = FileManager.default
        let parent = app.deletingLastPathComponent()
        guard app.isFileURL, app.pathExtension == "app",
              !app.pathComponents.contains("AppTranslocation"),
              !app.pathComponents.contains("DerivedData"),
              let values = try? app.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .volumeIsReadOnlyKey]),
              values.isDirectory == true, values.isSymbolicLink == false, values.volumeIsReadOnly != true,
              manager.isWritableFile(atPath: parent.path), manager.isWritableFile(atPath: app.path)
        else { return false }
        return true
    }

    @concurrent
    static func stage(_ data: Data, release: GitHubRelease, at app: URL) async throws -> StagedUpdate {
        try release.verifyInstaller(data)
        guard supportsReplacement(at: app) else { throw UpdateFailure.location }
        try Task.checkCancellation()
        let manager = FileManager.default
        let source = manager.temporaryDirectory.appending(path: "GPTUsage-\(UUID())", directoryHint: .isDirectory)
        let image = source.appending(path: release.filename)
        let mount = source.appending(path: "volume", directoryHint: .isDirectory)
        let staged = StagedUpdate(
            destination: app,
            directory: app.deletingLastPathComponent()
                .appending(path: ".GPTUsage-update-\(UUID())", directoryHint: .isDirectory)
        )
        let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try manager.createDirectory(at: source, withIntermediateDirectories: false, attributes: permissions)
        var mounted = false
        defer {
            // An interrupted attach can leave a live volume. Never recursively
            // delete a directory that may still contain that mount point.
            if mounted || (try? mount.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true {
                try? diskImage(["detach", mount.path])
            }
            try? manager.removeItem(at: image)
            _ = rmdir(mount.path)
            _ = rmdir(source.path)
        }

        try data.write(to: image, options: .withoutOverwriting)
        try manager.createDirectory(at: mount, withIntermediateDirectories: false, attributes: permissions)
        try diskImage(["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path])
        mounted = true
        try Task.checkCancellation()
        let incoming = mount.appending(path: "GPT Usage.app", directoryHint: .isDirectory)
        guard (try? incoming.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else {
            throw UpdateFailure.invalidApp
        }

        do {
            try manager.createDirectory(at: staged.directory, withIntermediateDirectories: false, attributes: permissions)
        } catch {
            throw UpdateFailure.location
        }
        do {
            try manager.copyItem(at: incoming, to: staged.candidate)
            try diskImage(["detach", mount.path])
            mounted = false
            try validate(staged.candidate, replacing: app, version: release.version)
            try Task.checkCancellation()
            return staged
        } catch {
            staged.discard()
            throw error
        }
    }

    private static func diskImage(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        guard finished.wait(timeout: .now() + 90) == .success else {
            if process.isRunning { process.terminate() }
            throw UpdateFailure.diskImage
        }
        guard process.terminationStatus == 0 else { throw UpdateFailure.diskImage }
    }

    static func validate(_ candidate: URL, replacing current: URL, version: String) throws {
        let executable = candidate.appending(path: "Contents/MacOS/gptusage")
        guard let installed = Bundle(url: current)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let oldVersion = UpdateVersion(installed), let newVersion = UpdateVersion(version),
              newVersion > oldVersion, let bundle = Bundle(url: candidate),
              bundle.bundleIdentifier == identifier,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version,
              bundle.object(forInfoDictionaryKey: "CFBundleExecutable") as? String == "gptusage",
              bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
              FileManager.default.isExecutableFile(atPath: executable.path),
              executable.resolvingSymlinksInPath().path == candidate.resolvingSymlinksInPath()
                  .appending(path: "Contents/MacOS/gptusage").path
        else { throw UpdateFailure.invalidApp }

        let os = ProcessInfo.processInfo.operatingSystemVersion
        guard bundle.executableArchitectures?.contains(NSNumber(value: CPU_TYPE_ARM64)) == true,
              let required = bundle.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String,
              let minimum = UpdateVersion(required),
              let system = UpdateVersion("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"),
              system >= minimum else { throw UpdateFailure.unsupportedSystem }

        let existing = try signedCode(at: current)
        let replacement = try signedCode(at: candidate)
        var requirement: SecRequirement?
        // An ad-hoc signature changes with every build. If Developer ID is in use,
        // require the existing app's designated signing requirement as well.
        if existing.hasTeam {
            guard SecCodeCopyDesignatedRequirement(existing.code, [], &requirement) == errSecSuccess,
                  requirement != nil else { throw UpdateFailure.invalidApp }
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(existing.code, flags, nil) == errSecSuccess,
              SecStaticCodeCheckValidity(replacement.code, flags, requirement) == errSecSuccess else {
            throw UpdateFailure.invalidApp
        }
    }

    private static func signedCode(at app: URL) throws -> (code: SecStaticCode, hasTeam: Bool) {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let details = info as? [String: Any], details[kSecCodeInfoIdentifier as String] as? String == identifier
        else { throw UpdateFailure.invalidApp }
        return (code, details[kSecCodeInfoTeamIdentifier as String] != nil)
    }
}
