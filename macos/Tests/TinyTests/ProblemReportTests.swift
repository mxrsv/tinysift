import AppKit
import Foundation

/// The problem report's URL and text, with fixed facts and fake permission probes. Nothing opens a browser.
@MainActor enum ProblemReportTests {
    static func run() async throws {
        try urlOpensThePublicFormWithNothingElse()
        try everyFactHasOneLine()
        try unreadableFactsSayUnknown()
        try plusSignSurvivesGitHub()
        try await reportCarriesNoPathFromThePermissionProbes()
        try thisMacAnswersEveryHardwareFact()
        try bundleMetadataIsHonest()
        try failedNavigationOffersTheExactURL()
        try await reportFailureUsesTheSameRecovery()
        print("PASS: 9 problem report and support checks (public form only, fixed facts, unknown values, plus sign, no paths, real readers, bundle metadata, failed URL recovery, report recovery)")
    }

    private static func bundleMetadataIsHonest() throws {
        let info = AppMetadata(info: ["CFBundleDisplayName": "TinySift", "CFBundleName": "Tiny",
                                     "CFBundleShortVersionString": "0.3.0", "CFBundleVersion": "42"])
        try check(info.name == "TinySift" && info.versionAndBuild == "Version 0.3.0 (build 42)",
                  "Settings shows the running bundle's display name, version and build")
        let missing = AppMetadata(info: ["CFBundleDisplayName": " ", "CFBundleName": "Fixture", "CFBundleVersion": 42])
        try check(missing.name == "Fixture" && missing.version == AppMetadata.unavailable && missing.build == AppMetadata.unavailable,
                  "missing or invalid metadata is explicit, never a fabricated version")
        try check(AppMetadata(info: [:]).name == AppMetadata.unavailable, "missing app name is explicit too")
    }

    private static func failedNavigationOffersTheExactURL() throws {
        let url = SupportNavigation.userGuide
        var opened: [URL] = []
        var failed: [URL] = []
        try check(!SupportNavigation.open(url, using: { opened.append($0); return false }, onFailure: { failed.append($0) }),
                  "a failed open returns failure")
        try check(opened == [url] && failed == [url], "one explicit click attempts once and keeps the exact URL")
        try check(SupportNavigation.open(SupportNavigation.privacyPolicy, using: { _ in true }, onFailure: { failed.append($0) }),
                  "accepted navigation succeeds")
        try check(failed.count == 1, "successful navigation shows no failure")
        let copy = SupportNavigation.failureCopy(url)
        try check(copy.cancelLabel == "Done" && copy.confirmLabel == "Copy URL" && copy.detail == url.absoluteString && !copy.isDestructive,
                  "the visible recovery contains the destination and an explicit Copy URL action")
        try check(url.absoluteString == "https://tinysift.app/docs?ref=tinysift-app"
                  && SupportNavigation.privacyPolicy.absoluteString == "https://tinysift.app/privacy?ref=tinysift-app"
                  && SupportNavigation.changelog.absoluteString == "https://tinysift.app/changelog?ref=tinysift-app",
                  "support uses existing destinations, each saying the visit came from the app")
    }

    private static func reportFailureUsesTheSameRecovery() async throws {
        let permissions = PermissionsState(defaults: UserDefaults(suiteName: "tinysift-report-failure-" + UUID().uuidString)!,
            probes: PermissionProbes(fullDiskAccess: { .blocked("private path") }, finderAutomation: { .notVerified("unknown") }),
            open: { _ in false })
        var attempted: URL?
        var failure: URL?
        await ProblemReport.open(permissions: permissions,
                                 open: { attempted = $0; return false }, onFailure: { failure = $0 })
        try check(attempted != nil && attempted == failure, "a report that cannot open keeps its exact prefilled URL for recovery")
        try check(!(failure?.absoluteString.contains("private") ?? true), "failure recovery keeps the diagnostic privacy boundary")
    }

    /// The readers themselves, on the Mac running the checks. App name and version stay nil here: the checks
    /// binary has no Info.plist.
    private static func thisMacAnswersEveryHardwareFact() throws {
        let info = MacInfo.current(fullDiskAccess: .checking, finderAutomation: .checking)
        try check(info.model?.isEmpty == false && info.chip?.isEmpty == false, "model and chip come from sysctl")
        try check(info.system?.isEmpty == false && (info.memoryBytes ?? 0) > 0, "macOS version and memory are read")
        try check((info.diskTotalBytes ?? 0) > 0 && info.diskFreeBytes.map { $0 <= info.diskTotalBytes ?? 0 } == true,
                  "the startup disk's size and free space are read")
    }

    private static let fixture = MacInfo(
        appName: "TinySift", version: "0.2.0", build: "12", coreRevision: "6d5f1a7", model: "Mac14,2",
        chip: "Apple M2", system: "Version 26.1 (Build 25B78)", memoryBytes: 17_179_869_184,
        diskFreeBytes: 245_000_000_000, diskTotalBytes: 494_000_000_000,
        fullDiskAccess: .observed("Read ~/Library/Mail"), finderAutomation: .notVerified("Finder is not running"))

    private static func query(_ url: URL) -> [URLQueryItem] {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    }

    private static func urlOpensThePublicFormWithNothingElse() throws {
        let url = ProblemReport.url(fixture)
        try check(
            url.scheme == "https" && url.host == "github.com" && url.path == "/mxrsv/tinysift/issues/new",
            "the report opens a new issue on the public repository")
        // labels, assignees, projects and milestone need rights an ordinary user lacks, and GitHub answers 404.
        try check(query(url).map(\.name) == ["template", "mac"], "only the form and its Mac info field are in the URL")
        try check(query(url).first?.value == "app-report.yml", "the app's issue form is named")
        try check(url.absoluteString.count < 2_000, "the URL stays far below GitHub's length limit")
    }

    private static func everyFactHasOneLine() throws {
        let expected = [
            "App: TinySift 0.2.0 (12), core 6d5f1a7",
            "Mac: Mac14,2",
            "Chip: Apple M2",
            "macOS: Version 26.1 (Build 25B78)",
            "Memory: " + ResourceFormat.bytes(17_179_869_184),
            "Startup disk: \(ResourceFormat.fileBytes(245_000_000_000)) free of \(ResourceFormat.fileBytes(494_000_000_000))",
            "Full Disk Access: Access observed",
            "Finder Automation: Not verified",
        ]
        try check(fixture.text == expected.joined(separator: "\n"), "eight lines in a fixed order")
        try check(query(ProblemReport.url(fixture)).last?.value == fixture.text, "the Mac info field holds the text unchanged")
    }

    private static func unreadableFactsSayUnknown() throws {
        let blank = MacInfo(fullDiskAccess: .blocked("~/Library/Mail"), finderAutomation: .blocked("Finder"))
        let lines = blank.text.components(separatedBy: "\n")
        try check(
            lines.count == 8 && lines.prefix(6).allSatisfy { $0.hasSuffix(": Unknown") },
            "facts that could not be read say Unknown")
        try check(lines[6] == "Full Disk Access: Access blocked" && lines[7] == "Finder Automation: Access blocked", "known facts still show")
        var noDisplayName = fixture
        noDisplayName.appName = nil
        noDisplayName.build = nil
        noDisplayName.coreRevision = nil
        try check(noDisplayName.text.hasPrefix("App: TinySift 0.2.0\n"), "a version alone still names the app")
    }

    private static func plusSignSurvivesGitHub() throws {
        var info = fixture
        info.chip = "Intel(R) Core(TM) i9 C++"
        let url = ProblemReport.url(info)
        try check(!(url.query ?? "").contains("+") && (url.query ?? "").contains("%2B%2B"), "a plus sign is percent-encoded")
        try check(query(url).last?.value?.contains("Chip: Intel(R) Core(TM) i9 C++") == true, "and decodes back to itself")
    }

    private static func reportCarriesNoPathFromThePermissionProbes() async throws {
        let probes = PermissionProbes(
            fullDiskAccess: { .observed("Read ~/Library/Mail") },
            finderAutomation: { .blocked("/Users/someone/Library/Safari") })
        let defaults = UserDefaults(suiteName: "tinysift-problem-report-check-" + UUID().uuidString)!
        let permissions = PermissionsState(defaults: defaults, probes: probes, open: { _ in true })
        var opened: [URL] = []
        await ProblemReport.open(
            permissions: permissions,
            open: {
                opened.append($0); return true
            })
        try check(opened.count == 1, "one press opens one page")
        let text = opened.first.flatMap { query($0).last?.value } ?? ""
        try check(
            text.contains("Full Disk Access: Access observed") && text.contains("Finder Automation: Access blocked"),
            "permissions are read again before the report is built")
        for leak in ["Library", "~", "/Users", NSHomeDirectory()] {
            try check(
                !text.contains(leak) && !(opened.first?.absoluteString.contains(leak) ?? true),
                "the report carries no path (\(leak))")
        }
    }
}
