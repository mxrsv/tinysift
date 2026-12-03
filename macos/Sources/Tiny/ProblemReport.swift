import AppKit
import Foundation

/// The Mac facts a problem report carries. The report lands in a public issue, so it holds fixed facts only:
/// never a path, a file or app name, or any machine identifier.
struct MacInfo: Equatable, Sendable {
    static let unknown = "Unknown"

    var appName: String?
    var version: String?
    var build: String?
    var coreRevision: String?
    var model: String?
    var chip: String?
    var system: String?
    var memoryBytes: UInt64?
    var diskFreeBytes: UInt64?
    var diskTotalBytes: UInt64?
    var fullDiskAccess: PermissionObservation
    var finderAutomation: PermissionObservation

    /// One fact per line, as the issue form's Mac info field shows it.
    var text: String {
        [
            "App: " + app,
            "Mac: " + (model ?? Self.unknown),
            "Chip: " + (chip ?? Self.unknown),
            "macOS: " + (system ?? Self.unknown),
            "Memory: " + (memoryBytes.map { ResourceFormat.bytes(Double($0)) } ?? Self.unknown),
            "Startup disk: " + disk,
            // The label only: an observation's detail names the folder it read.
            "Full Disk Access: " + fullDiskAccess.label,
            "Finder Automation: " + finderAutomation.label,
        ].joined(separator: "\n")
    }

    private var app: String {
        guard let version else { return Self.unknown }
        var text = (appName ?? "TinySift") + " " + version
        if let build { text += " (\(build))" }
        if let coreRevision { text += ", core \(coreRevision)" }
        return text
    }

    private var disk: String {
        guard let diskFreeBytes, let diskTotalBytes else { return Self.unknown }
        return "\(ResourceFormat.fileBytes(diskFreeBytes)) free of \(ResourceFormat.fileBytes(diskTotalBytes))"
    }

    static func current(
        fullDiskAccess: PermissionObservation, finderAutomation: PermissionObservation,
        bundle: Bundle = .main
    ) -> MacInfo {
        let disk = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ])
        let revision = bundle.url(forResource: "core-revision", withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(7)) }
        return MacInfo(
            appName: bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            coreRevision: revision?.isEmpty == false ? revision : nil,
            model: sysctlString("hw.model"),
            chip: sysctlString("machdep.cpu.brand_string"),
            system: ProcessInfo.processInfo.operatingSystemVersionString,
            memoryBytes: ProcessInfo.processInfo.physicalMemory,
            diskFreeBytes: disk?.volumeAvailableCapacityForImportantUsage.map { UInt64(clamping: $0) },
            diskTotalBytes: disk?.volumeTotalCapacity.map { UInt64(clamping: $0) },
            fullDiskAccess: fullDiskAccess,
            finderAutomation: finderAutomation)
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let value = String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}

/// Help > Report a Problem… and the sidebar's Send Feedback open a prefilled issue form in the browser.
/// The app itself sends nothing: GitHub receives the Mac info when the page opens, and the user submits.
enum ProblemReport {
    static let newIssue = URL(string: "https://github.com/mxrsv/tinysift/issues/new")!
    /// `.github/ISSUE_TEMPLATE/app-report.yml` in the public core repository; `mac` is the id of its field.
    static let template = "app-report.yml"
    static let macField = "mac"

    /// No `labels`, `assignees`, `projects` or `milestone`: GitHub answers 404 to a user without the rights they need.
    static func url(_ info: MacInfo) -> URL {
        var parts = URLComponents(url: newIssue, resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "template", value: template), URLQueryItem(name: macField, value: info.text)]
        // URLComponents keeps "+" literal, and GitHub reads a literal "+" as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }

    /// Reads both permissions again first, so the report never says "Checking…".
    @MainActor static func open(
        permissions: PermissionsState,
        open: @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) },
        onFailure: @MainActor (URL) -> Void = { SupportNavigation.presentFailure($0) }
    ) async {
        await permissions.refresh().value
        let info = MacInfo.current(
            fullDiskAccess: permissions.observation(.fullDiskAccess),
            finderAutomation: permissions.observation(.finderAutomation))
        SupportNavigation.open(url(info), using: open, onFailure: onFailure)
    }
}
