import AppKit
import CryptoKit
import Security

extension ElectronAppUpdate.Services {
    /// The running app's: the network, macOS's own tools and Apple's signature checks.
    @MainActor static func live(isOpen: @escaping @MainActor @Sendable (_ path: String) -> Bool) -> Self {
        Self(isOpen: isOpen, facts: { AppBundleFacts.read(path: $0, name: $1) },
             folder: { try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: $0, create: true) },
             space: { try? $0.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage },
             download: ElectronAppFiles.download, sha512: ElectronAppFiles.sha512, unpack: ElectronAppFiles.unpack,
             isSigned: { ElectronAppSignature.requirement(ofInstalled: $0) != nil }, refusal: ElectronAppSignature.refusal,
             show: { NSWorkspace.shared.activateFileViewerSelecting([$0]) }, settle: ElectronAppFiles.settle)
    }
}

/// Files of an Electron app's update.
private enum ElectronAppFiles {
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 60
        settings.httpShouldSetCookies = false
        settings.httpCookieAcceptPolicy = .never
        return URLSession(configuration: settings)
    }()

    static func download(_ url: URL, to file: URL) async throws {
        let (loaded, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: loaded) }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: try FileManager.default.moveItem(at: loaded, to: file)
        case 404, 410: throw ElectronAppUpdate.Gone()
        default: throw URLError(.badServerResponse)
        }
    }

    static func sha512(_ file: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA512(), more = true
        while more {
            more = try autoreleasepool {
                guard let part = try handle.read(upToCount: 4 * 1024 * 1024), !part.isEmpty else { return false }
                hash.update(data: part)
                return true
            }
        }
        return Data(hash.finalize())
    }

    /// `ditto`, which keeps an app's links and permissions; Electron's own updater unpacks with it too.
    static func unpack(_ zip: URL, into folder: URL) async throws {
        guard await exits(cleanly: "/usr/bin/ditto", ["-x", "-k", zip.path, folder.path]) else { throw CocoaError(.fileReadCorruptFile) }
    }

    /// Finder and the Dock read the app's icon and version again.
    static func settle(_ app: URL) async {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: app.path)
        LSRegisterURL(app as CFURL, true)
        // Also after Stop, which would end a sleep of this task at once.
        await Task.detached { try? await Task.sleep(for: .seconds(1)) }.value
    }

    static func exits(cleanly tool: String, _ arguments: [String]) async -> Bool {
        await withCheckedContinuation { continuation in
            let child = Process()
            child.executableURL = URL(fileURLWithPath: tool)
            child.arguments = arguments
            child.standardInput = FileHandle.nullDevice
            child.standardOutput = FileHandle.nullDevice
            child.standardError = FileHandle.nullDevice
            child.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do { try child.run() } catch {
                child.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
    }
}

/// Whether a downloaded app may take an installed one's place.
private enum ElectronAppSignature {
    /// nil when the new app is whole, signed with a Developer ID of the installed app's team under the same identifier, accepted by
    /// Gatekeeper (notarized, unless the person turned Gatekeeper off) and made for this Mac.
    @Sendable static func refusal(new: URL, installed: URL) async -> String? {
        guard let requirement = requirement(ofInstalled: installed) else { return AppReleasesCopy.unsigned }
        let whole = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate | kSecCSRestrictSymlinks)
        switch code(new).map({ SecStaticCodeCheckValidity($0, whole, requirement) }) {
        case errSecSuccess: break
        case errSecCSReqFailed: return AppReleasesCopy.otherSigner
        default: return AppReleasesCopy.unverified
        }
        guard await ElectronAppFiles.exits(cleanly: "/usr/sbin/spctl", ["--assess", "--type", "execute", new.path]) else {
            return AppReleasesCopy.notNotarized
        }
        return runsHere(new, like: installed) ? nil : AppReleasesCopy.otherMac
    }

    private static func code(_ app: URL) -> SecStaticCode? {
        var code: SecStaticCode?
        return SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess ? code : nil
    }

    /// What a new version must meet, when the installed app meets it too.
    static func requirement(ofInstalled app: URL) -> SecRequirement? {
        guard let code = code(app), let requirement = requirement(of: code),
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSBasicValidateOnly), requirement) == errSecSuccess else { return nil }
        return requirement
    }

    /// The app's identifier and team, under Apple's Developer ID.
    private static func requirement(of code: SecStaticCode) -> SecRequirement? {
        var read: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &read) == errSecSuccess,
              let info = read as? [String: Any], let identifier = info[kSecCodeInfoIdentifier as String] as? String,
              let team = info[kSecCodeInfoTeamIdentifier as String] as? String, isPlain(identifier), isPlain(team) else { return nil }
        let text = """
        identifier "\(identifier)" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "\(team)"
        """
        var requirement: SecRequirement?
        return SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess ? requirement : nil
    }

    /// Letters, digits, dots, hyphens and underscores: nothing that could end the quotes around it.
    private static func isPlain(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-_".contains($0)) }
    }

    /// Its least macOS is met, and it has this Mac's own code unless the installed app has none either.
    private static func runsHere(_ new: URL, like installed: URL) -> Bool {
        guard let bundle = Bundle(url: new) else { return false }
        func isNative(_ bundle: Bundle?) -> Bool {
            #if arch(arm64)
            bundle?.executableArchitectures?.contains { $0.intValue == NSBundleExecutableArchitectureARM64 } ?? false
            #else
            bundle?.executableArchitectures?.contains { $0.intValue == NSBundleExecutableArchitectureX86_64 } ?? false
            #endif
        }
        return AppVersion.runs(minimum: bundle.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String, on: AppVersion.system)
            && (isNative(bundle) || !isNative(Bundle(url: installed)))
    }
}
