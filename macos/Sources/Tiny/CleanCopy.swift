import Foundation
import TinyEngine

/// A cleanup error the screen shows; `needsRescan` disables review until a new scan.
struct CleanError: Equatable {
    let message: String
    let needsRescan: Bool
}

/// User-facing copy for cleanup. Rust decides what is safe; Swift explains it.
enum CleanCopy {
    static func bytes(_ value: UInt64) -> String { ResourceFormat.fileBytes(value) }

    // Why a Clean control is off (`CleanCardsOperations.blocker`): its tooltip.
    static let waitForAction = "Wait for the current task to finish."
    static let waitForClean = "Wait for Clean to finish."
    static let waitForScan = "Wait for the scan to finish."
    static let waitForIt = "Wait for it to finish."
    /// A page's Clean while it runs (`PageCleanRunNotice`), before its count.
    static let cleaning = "Cleaning…"
    /// A run's administrator items wait behind macOS's password dialog, which has no timeout and which Stop cannot reach. It names what
    /// macOS asks for, not `authentication` (owner, 2026-12-17).
    static let waitingForAuthentication = "Waiting for your password…"
    static let authenticationNote = "macOS asks once. Cancel there and nothing changes."
    static let scanFirst = "Scan again first."

    /// The amount as the screen writes it: `3 GB+`, `up to 3 GB`, `about 3 GB`, or the bare size when it is measured (SM4).
    static func amount(_ value: UInt64, uncertainty: CleanSizeUncertainty) -> String {
        CleanSizeMark(uncertainty).write(bytes(value))
    }

    /// The same amount in the words VoiceOver says: `at least 3 GB`, `up to 3 GB`, `incomplete estimate 3 GB` (SM6).
    static func spokenAmount(_ value: UInt64, uncertainty: CleanSizeUncertainty) -> String {
        let lead = CleanSizeMark(uncertainty).spokenLead
        return lead.isEmpty ? bytes(value) : "\(lead) \(bytes(value))"
    }

    static let combinedSizeExplanation = "Some entries could not be read. Upper estimates can reflect shared blocks or tool/runtime estimates. Together these limits make the amount an incomplete estimate, not an upper or lower bound."

    static func uncertainty(_ category: FfiCleanCategory) -> CleanSizeUncertainty {
        CleanSizeUncertainty(category.candidates).union(CleanSizeUncertainty(unreadable: !category.unreadable.isEmpty))
    }

    /// `bytes` split at its last space, so a hero can set the unit smaller: ("178,3", "MB").
    static func byteParts(_ value: UInt64) -> (number: String, unit: String) {
        let text = bytes(value)
        guard let space = text.lastIndex(where: \.isWhitespace) else { return (text, "") }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }

    /// The risk as a pill or a spoken word: SAFE, REVIEW or DESTRUCTIVE.
    static func riskWord(_ risk: FfiRisk) -> String {
        switch risk {
        case .safe: return "SAFE"
        case .review: return "REVIEW"
        case .destructive: return "DESTRUCTIVE"
        }
    }

    static func items(_ count: Int) -> String { "\(count) \(count == 1 ? "item" : "items")" }

    static func reportOnly(_ reason: FfiReportOnlyReason) -> String {
        switch reason {
        case .destructive: return "Permanent deletion stays in the CLI."
        case .notPerPathTrash: return "Cleanup is a tool command (e.g. Docker prune, Time Machine snapshots), so it stays in the CLI."
        case .unreliableMatch: return "Folder-name matching is unreliable here; review these in Finder."
        case .needsAdministrator: return "Removing these needs administrator rights, which TinySift does not ask for here."
        case .xcodeNotInstalled: return "Xcode is not installed, so only Storage in System Settings can remove these runtimes."
        }
    }

    /// System Settings > General > Storage, where macOS removes simulator runtimes without Xcode.
    static let storageSettingsURL = URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!
    static let openStorageSettings = "Open Storage Settings"

    /// Root-owned simulator caches wait on Xcode, its build and test tools and every booted simulator (`launchd_sim`):
    /// one phrase for all of them, never a process name to quit.
    static let simulatorBusy = "Xcode or a simulator is running"

    /// `status`, except that a busy root-owned cache names what to stop, not the process Rust found.
    static func status(of category: FfiCleanCategory) -> String? {
        guard category.needsAdmin, case .appRunning = category.status else { return status(category.status) }
        return "Not scanned: \(simulatorBusy). Quit Xcode and shut down booted simulators, then scan again."
    }

    static func rowStatus(of category: FfiCleanCategory) -> String? {
        guard category.needsAdmin, case .appRunning = category.status else { return rowStatus(category.status) }
        return "Not scanned: \(simulatorBusy)."
    }

    static func status(_ status: FfiCategoryStatus) -> String? {
        switch status {
        case .found: return nil
        case .appRunning(let app): return "Not scanned: \(app) is running. Quit it and scan again."
        case .unavailable(let reason): return "Unavailable: \(reason)"
        case .failed(let detail): return "Scan failed: \(detail)"
        }
    }

    // MARK: Groups and evidence

    static func groupTitle(_ group: CleanState.Group) -> String {
        switch group {
        case .rebuilt: return "Rebuilt automatically"
        case .buildOutput: return "Project build output"
        case .yourFiles: return "Your files"
        case .reportOnly: return "Report only"
        }
    }

    /// A row with no Trash route while the Settings switch sends its section to the Trash.
    static let noTrashRoute = "Removed for good: it cannot go to the Trash."

    /// Why a Review-risk item is, or is not, ticked: Rebuilt automatically and build output tick it, everything else waits for the user.
    static func reviewItemNote(rebuilt: Bool, ticked: Bool) -> String {
        switch (rebuilt, ticked) {
        case (true, true): return "Ticked for you; apps and tools make it again."
        case (true, false): return "Review it before you tick it."
        case (false, true): return "Only ticked by you; you ticked it."
        case (false, false): return "Only ticked by you. Look it over before you tick it."
        }
    }

    /// The popover's version of `reviewItemNote`, for a whole Review-risk category.
    static func reviewCategoryNote(rebuilt: Bool, ticked: Bool) -> String {
        switch (rebuilt, ticked) {
        case (true, _): return "A scan ticks it for you, because apps and tools make it again. Untick what you want to keep."
        case (false, true): return "Only ticked by you; you ticked it."
        case (false, false): return "Only ticked by you. Tick it to include it."
        }
    }

    /// Where a reviewed category's items go, beside its name in the review.
    static func route(_ category: FfiCleanCategory, permanent: Bool) -> String {
        switch category.desktopAction {
        case .emptyTrash: return "Emptied for good"
        case .requestRemoval: return "Removed by simctl"
        case .removeWithTool: return "Removed for good by its tool"
        case .deleteAsAdministrator: return "Deleted for good as administrator"
        case .moveToTrash, .reportOnly: return permanent ? removedForGood : movedToTrash
        }
    }

    static let removedForGood = "Removed for good"
    static let movedToTrash = "Moved to the Trash"
    static let mixedRoute = "Some removed for good, some moved to the Trash"

    /// Where a run's items went, from its report's bytes, in the review's words; nil when it took nothing.
    static func runRoute(freed: UInt64, trashed: UInt64) -> String? {
        switch (freed > 0, trashed > 0) {
        case (true, true): mixedRoute
        case (true, false): removedForGood
        case (false, true): movedToTrash
        case (false, false): nil
        }
    }

    /// What a scan the person stopped leaves on the page: said plainly, never as a warning (`CleanState.stoppedScanSaid`).
    static let scanStoppedMessage = "Scan stopped. Nothing was changed."
    /// Done's Empty Trash found nothing to empty.
    static let trashAlreadyEmpty = "The Trash on this Mac’s own disk is already empty."
    /// Done's Empty Trash could take nothing though the Trash is not known to be empty.
    static let trashNotEmptiedHere = "TinySift could not empty the Trash from here. Empty it in Finder."

    /// Under the Settings switch: what off means.
    static let trashesRebuiltNote = "When this is off, TinySift deletes them for good; apps, tools and builds make new copies when needed."
    /// The row's tooltip: what the switch never changes.
    static var trashesRebuiltReach: String {
        "Your files go to the Trash unless you tick the box in Smart Clean’s confirmation. " + trashesRebuiltAlways
            + (LowSpaceCleanSwitch.isOn ? " So is what “Clean for me” takes when space runs low." : "")
    }
    private static let trashesRebuiltAlways = "Emptying the Trash, tool pruning, system simulator cache cleanup and runtime removal are always permanent, regardless of this switch."

    /// OC9: why the lock, and what it costs.
    static let adminNote = "Root owns these, so cleaning them asks once for an administrator’s authentication, before anything changes."

    static let adminSpoken = "needs administrator rights"

    static func checkedEmpty(_ labels: [String]) -> String {
        "Checked, nothing found: " + labels.joined(separator: ", ")
    }

    static func comesBack(_ fact: FfiComesBack) -> String {
        switch fact {
        case .rebuild(let command): return "Comes back with “\(command)”"
        case .redownload: return "Downloaded again when needed"
        case .appRecreates: return "The app recreates it"
        case .trashOnly: return "Only the Trash can bring these back"
        case .notRecoverable: return "Permanent: cannot be restored"
        }
    }

    /// Cached `DateFormatter`s keyed by time zone identifier so Review lists do not allocate ICU formatters per row.
    private final class DateFormatterCache: @unchecked Sendable {
        private let lock = NSLock()
        private var formatters: [String: DateFormatter] = [:]

        func format(_ date: Date, in timeZone: TimeZone) -> String {
            lock.lock()
            defer { lock.unlock() }
            let key = timeZone.identifier
            let formatter: DateFormatter
            if let cached = formatters[key] {
                formatter = cached
            } else {
                let created = DateFormatter()
                created.locale = Locale(identifier: "en_US_POSIX")
                created.calendar = Calendar(identifier: .gregorian)
                created.timeZone = timeZone
                created.dateFormat = "d MMM yyyy"
                formatters[key] = created
                formatter = created
            }
            return formatter.string(from: date)
        }
    }
    private static let dateFormatters = DateFormatterCache()

    /// Abbreviated date without time, e.g. "4 May 2026"; fixed locale so it reads the same everywhere.
    static func date(_ unixSeconds: Int64, in timeZone: TimeZone = .current) -> String {
        dateFormatters.format(Date(timeIntervalSince1970: TimeInterval(unixSeconds)), in: timeZone)
    }

    /// One fact as a short phrase. A `sensitive` fact is a warning, shown by `sensitiveReason`.
    static func evidence(_ fact: FfiEvidence, in timeZone: TimeZone = .current) -> String? {
        switch fact {
        case .modified(let at): return "Modified \(date(at, in: timeZone))"
        case .manifestModified(let file, let at): return "\(file) changed \(date(at, in: timeZone))"
        case .lastCommit(let at): return "Last commit \(date(at, in: timeZone))"
        case .workTreeClean: return "No uncommitted changes"
        case .notGitRepo: return "Not in a git repository"
        case .lastActivity(let at): return "Last worked on \(date(at, in: timeZone))"
        case .mergedBranch: return "Branch merged"
        case .workedIn: return "A running program works in it"
        case .venvMarker: return "Has pyvenv.cfg"
        // Why core left the folder unticked: the Projects sheet says it (`ProjectsModel.whyUnticked`).
        case .idleProject, .hardToRestore, .editedInside, .jobMayNeedIt: return nil
        case .lastOpened(let at): return "Last opened \(date(at, in: timeZone))"
        case .owningApp(let name): return "Owner: \(name) (not running)"
        case .owningAppUnknown: return "Owner app unknown"
        case .sensitive: return nil
        case .simulatorUnavailable(let name, _, let reason):
            return "simctl reports \(name) unavailable" + (reason.isEmpty ? "" : ": \(reason)")
        case let .simulatorRuntime(identifier, version, build): return runtimeName(identifier: identifier, version: version, build: build)
        // What the Trash holds is a list of its own in Review, not a fact beside the path.
        case .trashEntry, .trashRest: return nil
        // The browser and profile a browser cache belongs to: "Google Chrome · Work"; Safari's one profile is the browser itself.
        case let .browserProfile(browser, _, _, profileName):
            return profileName.isEmpty || profileName == browser ? browser : "\(browser) · \(profileName)"
        // The model's names are its row's name (`CleanModelNames.name`), not a fact beside it.
        case .modelTags: return nil
        // The project a transcript's session ran in is its row's name (`CleanReviewPresentation.agentProject`), not a fact beside it.
        case .agentProject: return nil
        // The pnpm that prunes a store is in its row's words (`ToolLeftovers.pnpmFact`).
        case .prunedBy: return nil
        case .simulatorsUse(let count): return simulatorsUse(count)
        // The packages are the row's name (`FoundMore.packages`).
        case .npxPackages: return nil
        }
    }

    static func simulatorsUse(_ count: UInt64) -> String { count == 1 ? "1 simulator uses it" : "\(count) simulators use it" }

    /// "iOS 26.0.1 (23A8464)": the platform comes from the runtime identifier ("…SimRuntime.iOS-26-0"); an identifier
    /// that does not parse is shown whole.
    static func runtimeName(identifier: String, version: String, build: String) -> String {
        let last = identifier.split(separator: ".").last.map(String.init) ?? identifier
        let platform = last.split(separator: "-").first.map(String.init) ?? ""
        let shown = identifier.contains("SimRuntime.") && !platform.isEmpty ? platform : identifier
        return "\(shown) \(version)" + (build.isEmpty ? "" : " (\(build))")
    }

    /// Core's tool placeholders that name no file (`homebrew.rs`): the name a row shows and the kind where a path
    /// would show its folder.
    static let toolPlaceholders: [String: (name: String, kind: String)] = [
        "<homebrew:cleanup>": ("Old versions and downloads", "Homebrew"),
    ]

    /// Where a placeholder row shows its kind: its tool's name, else a simulator runtime's.
    static func placeholderKind(path: String) -> String { toolPlaceholders[path]?.kind ?? runtimeKind }

    /// A simulator runtime's name instead of its `<simulator-runtime:UUID>` placeholder path, which names nothing on disk; a tool
    /// placeholder's name likewise.
    static func runtimeName(_ candidate: FfiCleanCandidate) -> String? {
        if let tool = toolPlaceholders[candidate.path] { return tool.name }
        for case let .simulatorRuntime(identifier, version, build) in candidate.evidence {
            return runtimeName(identifier: identifier, version: version, build: build)
        }
        return nil
    }

    /// Candidate ID → `iPhone 15 · iOS 17.0`, for simulators whose folder is named by a UUID. Two that read the same also say how their
    /// folder's name starts: what is deleted must be told apart.
    static func simulatorNames(_ candidates: [FfiCleanCandidate]) -> [String: String] {
        let named = candidates.compactMap { candidate -> (candidate: FfiCleanCandidate, name: String)? in
            for case let .simulatorUnavailable(name, system, _) in candidate.evidence where !name.isEmpty {
                return (candidate, system.isEmpty ? name : "\(name) · \(system)")
            }
            return nil
        }
        let counts = named.reduce(into: [String: Int]()) { $0[$1.name, default: 0] += 1 }
        return Dictionary(named.map { entry in
            let folder = entry.candidate.path.split(separator: "/").last?.prefix(8) ?? ""
            return (entry.candidate.id, counts[entry.name] == 1 ? entry.name : "\(entry.name) · \(folder)")
        }, uniquingKeysWith: { first, _ in first })
    }

    /// What a runtime is, where a path would show its folder.
    static let runtimeKind = "Simulator runtime"

    /// The Trash row's candidate IDs, for result rows that have only an ID.
    static func trashRows(_ categories: [FfiCleanCategory]) -> Set<String> {
        Set(categories.filter { $0.desktopAction == .emptyTrash }.flatMap(\.candidates).map(\.id))
    }

    /// Candidate ID → runtime name, for rows that have only an ID and a placeholder path (the result).
    static func runtimeNames(_ categories: [FfiCleanCategory]) -> [String: String] {
        Dictionary(categories.flatMap(\.candidates).compactMap { candidate in runtimeName(candidate).map { (candidate.id, $0) } },
                   uniquingKeysWith: { first, _ in first })
    }

    static func sensitiveReason(_ candidate: FfiCleanCandidate) -> String? {
        for case .sensitive(let reason) in candidate.evidence { return "Looks private: \(reason)" }
        return nil
    }

    /// A Review row's fact for an item a running process held when the scan ended (`CleanState.isHeldByProcess`). It names the process,
    /// as the run's `Skipped: a running process is using it (<process>)` does, and never calls it an app.
    static func heldAtScan(by process: String) -> String { "In use by \(process)" }

    /// The row's short form of `status`: what was skipped, without the remedy the popover gives.
    static func rowStatus(_ status: FfiCategoryStatus) -> String? {
        if case .appRunning(let app) = status { return "Not scanned: \(app) is running." }
        return Self.status(status)
    }

    /// The row's short form of `privateNote`.
    static func privateRowNote(_ count: Int) -> String {
        "\(count) private \(count == 1 ? "path" : "paths") left out. Select \(count == 1 ? "it" : "them") in the review."
    }

    static func privateNote(_ count: Int) -> String {
        "\(count) \(count == 1 ? "path looks" : "paths look") private and \(count == 1 ? "is" : "are") never selected with this category. Select \(count == 1 ? "it" : "them") one by one in the review."
    }

    static func isLowerBound(_ category: FfiCleanCategory) -> Bool {
        !category.unreadable.isEmpty || category.candidates.contains { $0.unreadableEntries > 0 }
    }

    /// Unreadable entries and shared blocks together establish neither bound.
    static func size(_ category: FfiCleanCategory) -> String {
        amount(category.totalBytes, uncertainty: uncertainty(category))
    }

    static func refused(_ category: FfiCleanCategory) -> String? {
        guard let first = category.refused.first else { return nil }
        let count = category.refused.count
        return "\(count) \(count == 1 ? "path" : "paths") never offered: \(first.reason)"
    }

    /// Look v2 Review's line under a section: how many paths core found and never offers, and why, the most common reason first, so a
    /// mixed list never reads as one reason. Rust's diagnostic in parentheses (git's stderr, a path) is left out.
    static func refusedNote(_ refused: [FfiRefusedPath]) -> String? {
        guard !refused.isEmpty else { return nil }
        let short = { (reason: String) -> String in
            guard reason.hasSuffix(")"), let open = reason.range(of: " (") else { return reason }
            return String(reason[..<open.lowerBound])
        }
        let reasons = Dictionary(grouping: refused.map { short($0.reason) }, by: { $0 }).mapValues(\.count)
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        guard let top = reasons.first else { return nil }
        let count = refused.count
        let lead = "\(count) \(count == 1 ? "path" : "paths") never offered: \(top.key)"
        return reasons.count == 1 ? lead + "." : lead + " (\(top.value)), and \(count - top.value) for other reasons."
    }

    /// The row's short form of `refused`: Rust's diagnostic in parentheses (git's stderr, a path) stays in the popover.
    static func refusedRow(_ category: FfiCleanCategory) -> String? {
        guard let full = refused(category) else { return nil }
        guard full.hasSuffix(")"), let open = full.range(of: " (") else { return full }
        return String(full[..<open.lowerBound]) + "."
    }

    /// Final confirmation for a preview, one short line per fact that changes the decision: what cannot be put back, what
    /// goes to the Trash, what macOS removes later, how far Empty Trash reaches, and the one password prompt. Cancel stays
    /// the default in `ConfirmDialog`; removing for good is destructive. Amounts carry the hero's marks (`+`, `up to`, `about`), whose
    /// meaning the hero's ⓘ explains, so no size caveat is repeated here.
    /// `rebuildsAll`: everything selected comes back by itself, so the message opens with `rebuildsAgain`. `models`: the line naming the
    /// models it removes (`CleanModelNames.confirmationLine`), last. `byHand`: the line naming what you install again yourself
    /// (`installedAgain`); with it the message never opens with `rebuildsAgain`. `warning`: the orange line under the message
    /// (`SmartCleanBuildOutputCopy.hardToGetBackLine`).
    static func confirmation(_ preview: FfiPreview, lowerBound: Bool = false, emptiesTrash: Bool = false,
                             split suppliedSplit: HeroFigures.CleanSplit? = nil, rebuildsAll: Bool = false,
                             byHand: String? = nil, models: String? = nil, warning: String? = nil) -> ConfirmationCopy {
        let rebuildsAll = rebuildsAll && byHand == nil
        let split = suppliedSplit ?? HeroFigures.CleanSplit(preview)
        let limits = split.uncertainty.union(CleanSizeUncertainty(unreadable: lowerBound))
        let opening = rebuildsAll ? rebuildsAgain + " " : ""
        guard split.removesForGood else {
            return ConfirmationCopy(
                title: "Move \(confirmAmount(preview.bytesSelected, uncertainty: limits)) to Trash?",
                message: ([opening + "It stays in the Trash until you empty it."] + [byHand, models].compactMap { $0 }).joined(separator: " "),
                confirmLabel: "Move to Trash", isDestructive: false, warning: warning)
        }
        var lines: [String] = rebuildsAll ? [rebuildsAgain] : []
        if split.toFree > 0 { lines.append("\(openingAmount(split.toFree, uncertainty: split.freeUncertainty)) can’t be put back.") }
        if split.toTrash > 0 { lines.append("\(openingAmount(split.toTrash, uncertainty: split.trashUncertainty)) goes to the Trash.") }
        if split.toPrune > 0 { lines.append("\(openingAmount(split.toPrune, uncertainty: CleanSizeUncertainty(upperBound: true))) of caches and images are cleaned by their own tool, which may keep part of it.") }
        if split.requested > 0 {
            lines.append("macOS removes \(confirmAmount(split.requested, uncertainty: split.requestedUncertainty)) of simulator runtimes in the background.")
        }
        if emptiesTrash { lines.append(emptyTrashReach) }
        if split.needingAdmin > 0 { lines.append(passwordPrompt) }
        lines += [byHand, models].compactMap { $0 }
        // FG1: the title names what is deleted for good; the Trash, a prune and a request have their own sentences above.
        let title = split.toFree > 0 ? "Clean \(confirmAmount(split.toFree, uncertainty: split.freeUncertainty.union(CleanSizeUncertainty(unreadable: lowerBound))))?"
            : split.total == 0 && split.toPrune > 0 ? "Prune caches?" : "Clean these items?"
        return ConfirmationCopy(title: title,
                                message: lines.joined(separator: " "), confirmLabel: "Clean", isDestructive: true, warning: warning)
    }

    /// The hero's amount with no break inside it, so a dialog never wraps "about 5,9" away from "GB".
    static func confirmAmount(_ value: UInt64, uncertainty: CleanSizeUncertainty) -> String {
        CleanHeroCopy.amount(value, uncertainty: uncertainty).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// `confirmAmount` where it opens a sentence: `Up to 2.6 GB`, `About 3 GB`.
    private static func openingAmount(_ value: UInt64, uncertainty: CleanSizeUncertainty) -> String {
        let amount = confirmAmount(value, uncertainty: uncertainty)
        return amount.prefix(1).uppercased() + amount.dropFirst()
    }

    /// Opens a confirmation whose items all sit in Rebuilt automatically or Project build output.
    static let rebuildsAgain = "Apps and tools make these again."

    static let installedAgainOpening = "You install these again yourself: "

    /// "You install these again yourself: Playwright browsers (npx playwright install) and Rust toolchains (rustup toolchain install)."
    /// Every kind in `categoryIDs` that comes back only by hand, in the catalogue's order, then virtualenvs, which share their category with
    /// caches Python writes by itself; nil when there is none. `stopsSimulators`: a system some simulator uses is among them.
    static func installedAgain(_ categoryIDs: Set<String>, virtualenv: Bool = false, stopsSimulators: Bool = false) -> String? {
        let named = CleanCatalog.installedByHand.filter { categoryIDs.contains($0.id) }.map { "\($0.name) (\($0.how))" }
            + (virtualenv ? ["Python environments (python3 -m venv, then pip install)"] : [])
        guard !named.isEmpty else { return nil }
        return installedAgainOpening + SmartCleanCards.list(named) + "." + (stopsSimulators ? " " + FoundMore.simulatorsStop : "")
    }

    /// Admin items need the one macOS authentication, before anything changes.
    static let passwordPrompt = "macOS asks for your password once."

    /// Finder's Empty Trash reaches further than the row it counts (core `traps.md`).
    static let emptyTrashReach = "Emptying the Trash also empties it in iCloud Drive and on your other disks, and anything added meanwhile."

    /// The selection's amounts in one line: "Frees up to 16.2 GB · 2.2 GB to the Trash · 20.8 GB requested".
    static func splitParts(_ split: HeroFigures.CleanSplit) -> [(label: String, value: String)] {
        var parts: [(label: String, value: String)] = []
        if split.toFree > 0 { parts.append(("Frees", amount(split.toFree, uncertainty: split.freeUncertainty))) }
        if split.toTrash > 0 { parts.append(("To the Trash", amount(split.toTrash, uncertainty: split.trashUncertainty))) }
        if split.requested > 0 { parts.append(("Removal requested", amount(split.requested, uncertainty: split.requestedUncertainty))) }
        if split.toPrune > 0 { parts.append(("Tool prune", pruneAmount(split))) }
        return parts
    }

    static func splitLine(_ split: HeroFigures.CleanSplit) -> String {
        var line = splitParts(split).map { "\($0.label) \($0.value)" }
        if split.needingAdmin > 0 { line.append(adminShare(split.needingAdmin, uncertainty: split.adminUncertainty)) }
        return line.joined(separator: " · ")
    }

    /// A prune is an upper bound whatever the scan could read, so its mark is always `up to` or `about`.
    static func pruneAmount(_ split: HeroFigures.CleanSplit) -> String {
        CleanHeroCopy.amount(split.toPrune, uncertainty: CleanSizeUncertainty(unreadable: split.pruneUncertainty.unreadable, upperBound: true))
    }

    /// Why a prune is kept out of the figure: the tool keeps what a project still uses.
    static let pruneNote = "A cache’s own prune keeps what projects still use, so it frees less than its size."

    /// OC8: how much of the selection needs administrator rights.
    static func adminShare(_ value: UInt64, uncertainty: CleanSizeUncertainty = CleanSizeUncertainty()) -> String {
        "\(amount(value, uncertainty: uncertainty)) as administrator"
    }

    static let unmovableInside = "Not cleaned: it contains items TinySift only reports or cannot clean. Keep this folder."

    static func merged(_ count: Int) -> String {
        "\(count) selected \(count == 1 ? "path is" : "paths are") the same as, or inside, another selected item; each is cleaned once and counted once."
    }

    static func exclusion(_ reason: FfiExclusionReason) -> String {
        switch reason {
        case .duplicate: return "Same path as another selected item; moved once."
        case .insideSelected: return "Inside another selected folder; moves with it."
        case .coversUnselected(let ids):
            return "Not cleaned: it contains \(ids.count) \(ids.count == 1 ? "item" : "items") you did not select. Select \(ids.count == 1 ? "it" : "them") too, or keep this folder."
        case .protected(let heldBy): return protection(heldBy, notDone: "Not cleaned")
        }
    }

    /// Why a saved rule, TinySift's own storage or an undecidable rule keeps a path in place.
    /// Never worded as a Review risk: selecting more cannot move it.
    /// `notDone` names what did not happen: Clean removes, Uninstall moves.
    static func protection(_ held: FfiProtectionGuard, home: String = NSHomeDirectory(), notDone: String = "Not moved") -> String {
        switch held {
        case .kept(_, let rulePath): return "Kept: always keep covers \(abbreviated(rulePath, home))."
        case .holdsKept(_, let rulePath): return "\(notDone): it holds \(abbreviated(rulePath, home)), which you always keep."
        case .tinyStorage: return "\(notDone): it is, or holds, TinySift’s own saved settings."
        case .uncertain(let detail): return "\(notDone): TinySift could not tell whether a kept path is covered (\(detail))."
        }
    }

    static func error(_ error: any Error, during operation: CleanState.Operation) -> CleanError {
        let failed = operation == .scan ? "Scan failed" : operation == .preview ? "Preview failed" : "Cleanup failed"
        guard let error = error as? FfiError else {
            return CleanError(message: "\(failed) unexpectedly. Nothing was changed. \(error.localizedDescription)", needsRescan: false)
        }
        switch error {
        case .Busy:
            return CleanError(message: "Another operation is running, so nothing was \(operation == .scan ? "scanned" : "changed"). Scan again when it finishes.",
                              needsRescan: operation != .scan)
        case .Cancelled where operation == .scan:
            return CleanError(message: scanStoppedMessage, needsRescan: false)
        case .PreviewInvalid(let detail):
            return CleanError(message: "This review is no longer valid (\(detail)). Nothing was changed; scan again.", needsRescan: true)
        case .UntrustedHome(let detail):
            return CleanError(message: "TinySift’s HOME folder cannot be trusted (\(detail)), so cleanup is turned off. Nothing was scanned or moved. Open TinySift from Finder and try again.",
                              needsRescan: true)
        // A refused Move drops the review (Clean never replays one), so its next step is a new scan, not a Retry.
        case .ProtectionUnavailable(let detail):
            return CleanError(message: "\(failed): TinySift cannot read its list of kept paths (\(detail)). Nothing was changed. "
                              + (operation == .execute ? "Scan again once it can be read." : "Retry once it can be read again."),
                              needsRescan: operation == .execute)
        case .ProtectionChanged:
            return CleanError(message: "\(failed): the list of kept paths changed. Nothing was changed; "
                              + (operation == .execute ? "scan again to review it." : "review the selection again."),
                              needsRescan: operation == .execute)
        case .InvalidInput(let detail):
            // Rust names the item, e.g. "X is report-only" or "X could not be inspected".
            return CleanError(message: "\(failed): \(detail). Change the selection; nothing was changed.", needsRescan: false)
        default:
            return CleanError(message: "\(failed). Nothing was changed. \(ActionCopy.describe(error))", needsRescan: operation == .execute)
        }
    }

    /// A panic or bridge failure during Move to Trash: items may or may not have moved.
    static func unknownOutcome(_ summary: String) -> ActionNotice {
        ActionNotice(tone: .unknown, text: "TinySift could not confirm the result of: \(summary). Check the Trash and the paths you reviewed before scanning again; nothing is repeated automatically.")
    }

    static func expired(after seconds: UInt64) -> CleanError {
        CleanError(message: "This review expired\(ActionCopy.lifetime(seconds)). Nothing was changed; scan again.", needsRescan: true)
    }

    // MARK: Review sheet

    /// The sheet's total for the authorized set; a lower bound when any moved item was only partly measured.
    static func previewSummary(_ preview: FfiPreview, lowerBound: Bool = false,
                               uncertainty: CleanSizeUncertainty = CleanSizeUncertainty()) -> String {
        "\(items(preview.items.count)) · \(amount(preview.bytesSelected, uncertainty: uncertainty.union(CleanSizeUncertainty(unreadable: lowerBound)))) selected"
    }

    static let revealMissing = "Nothing is at this path now, so Finder has nothing to show."

    /// A size a reader cannot mistake: a complete zero says so, a lower bound carries its `+`, a ceiling `up to`, both `about`,
    /// and an unreadable folder with nothing counted has no size.
    static func reviewSize(_ size: ReviewSize) -> String {
        switch size {
        case .measured(0): return "0 bytes"
        case .measured(let value): return bytes(value)
        case .upTo(let value): return CleanSizeMark.upTo.write(bytes(value))
        case .atLeast(let value): return CleanSizeMark.atLeast.write(bytes(value))
        case .incompleteEstimate(let value): return CleanSizeMark.both.write(bytes(value))
        case .unavailable: return "Size unavailable"
        }
    }

    /// `reviewSize` for VoiceOver: the words, never a `+`.
    static func spokenReviewSize(_ size: ReviewSize) -> String {
        switch size {
        case .upTo(let value): return CleanSizeMark.upTo.spokenLead + " " + bytes(value)
        case .atLeast(let value): return CleanSizeMark.atLeast.spokenLead + " " + bytes(value)
        case .incompleteEstimate(let value): return CleanSizeMark.both.spokenLead + " " + bytes(value)
        case .measured, .unavailable: return reviewSize(size)
        }
    }

    static func bucketNote(_ bucket: ReviewBucket) -> String? {
        switch bucket {
        case .measured: return nil
        case .partial: return "Partly measured: some entries could not be read. Sizes are lower bounds only when shared blocks are known."
        case .unavailable: return "Size unavailable: nothing could be read to measure these."
        }
    }

    static let nothingToReview = "Nothing is selected, so nothing changes. Cancel, then tick items on the Clean screen to review them."

    /// What cleaning does and how it undoes; regeneration is not restoration of the data being removed. Removed for good,
    /// the Trash does not hold it.
    static func ifCleaned(_ fact: FfiComesBack?, permanent: Bool) -> [String] {
        permanent ? [ifMoved(fact), "It does not go to the Trash, so it cannot be put back."] : [ifMoved(fact), restoreFromTrash]
    }

    static func ifMoved(_ fact: FfiComesBack?) -> String {
        switch fact {
        case .rebuild(let command)?: return "TinySift does not keep a copy. A new one is built with “\(command)”."
        case .redownload?: return "A new copy is downloaded when it is needed again."
        case .appRecreates?: return "The owning app creates a new copy when it needs one."
        case .trashOnly?: return "Nothing recreates this. It can only come back from the Trash."
        case .notRecoverable?: return "This cannot be restored once removed."
        case nil: return "TinySift cannot tell whether anything recreates this."
        }
    }

    /// Clean moves with `NSFileManager`, not Finder, so Finder's Put Back does not apply (RM3).
    static let restoreFromTrash = "The copy you move stays in the Trash until it is emptied."

    static func sizeExplanation(_ size: ReviewSize) -> String? {
        switch size {
        case .measured: return nil
        case .upTo: return "This upper estimate can reflect shared blocks or a tool/runtime estimate. Cleaning may recover less space than shown."
        case .atLeast: return "Some entries inside could not be read during the scan, so the real size is larger than shown."
        case .incompleteEstimate: return combinedSizeExplanation
        case .unavailable: return "Entries inside could not be read during the scan, so TinySift has no size for this item."
        }
    }

    static let samePath = "Same path as another reviewed item; only TinySift’s internal ID tells them apart."

    static func deselectParent(_ name: String) -> String { "Deselect \(name)" }

    static func revealLabel(_ name: String) -> String { "Show \(name) in Finder" }

    /// What a rule would protect, as Rust scopes it: a file covers itself, a folder everything inside it.
    /// Never an app or a category.
    static func keepScope(_ path: String, scope: FfiProtectionScope, home: String = NSHomeDirectory()) -> String {
        let shown = abbreviated(path, home)
        switch scope {
        case .file:
            return "TinySift will never move the file \(shown), in any scan, until you remove this rule. It does not cover other files, apps or categories."
        case .directory:
            return "TinySift will never move the folder \(shown) or anything inside it, in any scan, until you remove this rule. It does not cover other folders, apps or categories."
        }
    }

    static let keepAncestors = "A folder that holds this path stays too."

    static let keepOutcome = "Saving takes them out of the selection; removing the rule later never selects anything."

    static let keepNotListed = "This item is no longer in the scan, so it cannot be kept from here. Scan again."
    static let keepNotAllowed = "TinySift cannot keep this item."

    static let storeUnavailable = "TinySift cannot read its list of kept paths, so nothing can be cleaned or saved. Your scan is still readable. Restore readable, valid saved settings, then retry; TinySift never resets the list for you."

    static func protectionUnavailable(_ detail: String) -> String {
        storeUnavailable + "\nReason: " + detail
    }

    static let missingRule = "Nothing is at this path now. The rule stays and applies again if the path comes back."

    static func ruleScope(_ scope: FfiProtectionScope) -> String {
        switch scope {
        case .file: return "File"
        case .directory: return "Folder and everything inside it"
        }
    }

    static let rulesIntro = "Paths covered by these rules are kept from cleanup. Removing a rule lets TinySift offer the path again; nothing is selected or cleaned."
    static let noRules = "No paths are kept yet."
    static let rulesLoading = "Reading the list of kept paths…"
    static let rulesNotLoaded = "TinySift has not read the list of kept paths yet."

    static func keptPathsTitle(_ count: Int?) -> String { count.map { "Kept paths (\($0))" } ?? "Kept paths" }

    static func storeLocation(_ location: String, home: String = NSHomeDirectory()) -> String {
        "Settings folder: \(abbreviated(location, home))"
    }

    static func removeRuleLabel(_ path: String) -> String { "Remove Rule for \(URL(fileURLWithPath: path).lastPathComponent)" }

    static func protectedExcluded(_ count: Int) -> String {
        "\(count) selected \(count == 1 ? "path is" : "paths are") kept or hold a kept path, so \(count == 1 ? "it is" : "they are") not cleaned."
    }

    static let moveWaitsForRules = "Cleaning stays off until TinySift can read its list of kept paths."

    static let nothingSelectedInReview = "Nothing is selected, so nothing changes. Tick items here, or cancel."

    // MARK: Kept-path lifecycle

    static let protectionNotLoaded = "TinySift has not read its list of kept paths for this scan yet, so nothing can be cleaned or saved. Scan again or retry."
    static let protectionWorking = "TinySift is reading or saving its list of kept paths, so nothing can be cleaned yet."
    static let protectionOutOfDate = "The list of kept paths TinySift read belongs to another scan, so nothing can be cleaned. Retry to read it again."

    static func protectionLoadFailed(_ error: any Error) -> String {
        if let error = error as? FfiError, case .Busy = error {
            return "TinySift could not read its list of kept paths because another operation is using it, so nothing can be cleaned or saved. Retry in a moment."
        }
        return "TinySift could not read its list of kept paths, so nothing can be cleaned or saved. Retry to read it again. \(ActionCopy.describe(error))"
    }

    static func keepSummary(_ path: String, home: String = NSHomeDirectory()) -> String { "Always keep \(abbreviated(path, home))" }
    static func unkeepSummary(_ path: String, home: String = NSHomeDirectory()) -> String { "Remove the kept path \(abbreviated(path, home))" }

    /// Shown only after Rust returns the saved list; the rule never claims more than its path.
    static func protectionSaved(_ path: String, home: String = NSHomeDirectory()) -> ActionNotice {
        ActionNotice(tone: .success, text: "Kept: \(abbreviated(path, home)) is protected from every cleanup until you remove the rule.")
    }

    static func protectionRemoved(_ path: String, home: String = NSHomeDirectory()) -> ActionNotice {
        ActionNotice(tone: .success, text: "Removed the rule for \(abbreviated(path, home)). Nothing was selected.")
    }

    /// A rule change that did not happen, or whose result is unknown. TinySift reads the list again; the change is never repeated.
    static func protectionWriteFailed(_ error: any Error, summary: String) -> ActionNotice {
        guard let error = error as? FfiError else {
            return ActionNotice(tone: .unknown, text: "TinySift could not confirm the result of: \(summary). It reads the list of kept paths again; check it before trying again. Nothing is repeated automatically.")
        }
        if case .ProtectionSaveUncertain = error {
            return ActionNotice(tone: .unknown, text: "\(summary): \(ActionCopy.describe(error))")
        }
        if case .ProtectionChanged = error {
            return ActionNotice(tone: .warning, text: "\(summary) did not happen: the list of kept paths changed. TinySift reads it again; decide again.")
        }
        return ActionCopy.notice(error, summary: summary)
    }

    /// Short label beside a row's name; protection never borrows the Review tone.
    static func protectionPill(_ held: FfiProtectionGuard) -> String {
        switch held {
        case .kept: return "KEPT"
        case .holdsKept: return "HOLDS KEPT PATH"
        case .tinyStorage: return "TINY’S OWN DATA"
        case .uncertain: return "NOT MOVED"
        }
    }

    /// A kept path is a fact the user chose; the other guards block something they may not expect.
    static func protectionIsPlainFact(_ held: FfiProtectionGuard) -> Bool {
        if case .kept = held { return true }
        return false
    }

    static let protectionHowToRelease = "This row cannot be selected while a kept path holds it. Remove the rule in Kept paths to let TinySift offer it again; that never selects it for you."

    private static func abbreviated(_ path: String, _ home: String) -> String { CleanReviewPresentation.abbreviate(path, home: home) }

    static func mockReveal(_ path: String, home: String) -> String { "Simulated: Finder would show \(abbreviated(path, home)). Fixture paths do not exist, so nothing opened." }

    // MARK: Hero

    /// The selection hero's caption: how many items the amount is made of.
    static func selectedCaption(_ count: Int) -> String { count == 0 ? "Nothing selected" : "\(items(count)) selected" }

    /// What the selected amount is a part of: "of at least 7.93 GB".
    static func ofMovable(_ movable: UInt64, lowerBound: Bool = false,
                          uncertainty: CleanSizeUncertainty = CleanSizeUncertainty()) -> String {
        "of \(amount(movable, uncertainty: uncertainty.union(CleanSizeUncertainty(unreadable: lowerBound))))"
    }

    /// A section's figure under the hero bar: "3.21 of 4.73 GB", "360 MB of 4.73 GB", "none of 3.2 GB" or "all 3.2 GB".
    static func sectionShare(selected: UInt64, of movable: UInt64,
                             selectedUncertainty: CleanSizeUncertainty = CleanSizeUncertainty(),
                             movableUncertainty: CleanSizeUncertainty = CleanSizeUncertainty()) -> String {
        if selectedUncertainty != CleanSizeUncertainty() || movableUncertainty != CleanSizeUncertainty() {
            return "\(amount(selected, uncertainty: selectedUncertainty)) of \(amount(movable, uncertainty: movableUncertainty))"
        }
        if selected == 0 { return "none of \(bytes(movable))" }
        if selected >= movable { return "all \(bytes(movable))" }
        let part = byteParts(selected)
        return "\(part.unit == byteParts(movable).unit ? part.number : bytes(selected)) of \(bytes(movable))"
    }

    /// The selection hero's ⓘ: the rules behind the amount.
    static let selectionRules = "Nothing changes until you confirm. A scan ticks what apps and tools make again, old releases of coding agents, Xcode’s device support for older OS versions, iPhone and iPad updates, what you install again with one command (test browsers, Rust toolchains, old simulator runtimes), and the build output of projects nobody works on; build output in use, outside git or hard to get back, Your files, the Trash, private-looking items and caches no app claims are only ticked by you. Report-only items are never counted here. “At least” means unreadable entries were left out; “up to” is an upper estimate that can reflect shared blocks or a tool/runtime estimate. When both apply, the amount is an incomplete estimate with neither bound. A path found by two categories, or inside another selected folder, counts once. Items moved to the Trash use disk space until it is emptied."

    /// Apps' pill for items an uninstall did not move.
    static func notMoved(_ count: Int) -> String { "\(count) not moved" }

    // MARK: Report

    /// Why a Clean run stopped. Finder acts last (deletions, prunes and the admin batch run first), so a Finder denial
    /// leaves only the Trash moves and the emptying undone.
    static func stopped(_ reason: FfiStopReason?) -> String? {
        switch reason {
        case nil: return nil
        case .cancelled?: return "Stopped because you cancelled. Items after that point were not attempted."
        case .automationDenied?:
            return "macOS did not let TinySift control Finder, so the remaining items were not moved and the Trash was not emptied. Earlier successful deletions, prunes and removal requests were not undone. " + automationSteps
        case .protectionChanged?: return "Stopped because the list of kept paths changed while TinySift was cleaning. Items after that point were not attempted."
        case .protectionUnavailable?: return "Stopped because TinySift could not read its list of kept paths again. Items after that point were not attempted."
        }
    }

    /// Automation lists the app by its display name: TinySift Dev locally, TinySift when distributed.
    private static let appName = PermissionCopy.appName
    private static let automationSteps = "To allow it, open System Settings → Privacy & Security → Automation, turn on Finder under \(appName), then scan again."
    /// Uninstall only moves to the Trash, so a denial there deleted nothing.
    static let automationGuidance = "macOS did not let TinySift control Finder, so the remaining items were not moved and nothing was deleted. " + automationSteps

    static func outcome(_ outcome: FfiItemOutcome) -> String {
        switch outcome {
        case .movedToTrash:
            return "Moved to Trash"
        case let .failed(reason, detail, stillPresent):
            let cause = reason == .automationDenied ? "Finder Automation was denied" : "Finder could not move it: \(detail)"
            return cause + (stillPresent ? ". It is still in place." : ". It is no longer at its path; check the Trash.")
        case let .skipped(reason, detail):
            return skip(reason) + (detail.map { " (\($0))" } ?? "")
        case .notAttempted:
            return "Not attempted: the run stopped before this item."
        }
    }

    static func skip(_ reason: FfiSkipReason) -> String {
        switch reason {
        case .reportOnly: return "Skipped: this category is report-only"
        case .unknownCategory: return "Skipped: unknown category"
        case .missing: return "Skipped: it no longer exists"
        case .symlink: return "Skipped: it became a symbolic link"
        case .changed: return "Skipped: it changed since the scan"
        case .keeperChanged: return "Skipped: the copy that stays changed since the scan"
        case .outsideScanRoots: return "Skipped: it is outside the scanned folders"
        case .protectedPath: return "Skipped: protected location"
        case .notOnHomeVolume: return "Skipped: not on your home volume, where Trash could delete it permanently"
        case .providerGuard: return "Skipped: the category’s safety rule refused it"
        case .appRunning: return "Skipped: its app is running"
        case .safetyCheckUnavailable: return "Skipped: a safety check could not run"
        case .kept: return "Skipped: it is a kept path"
        case .holdsKept: return "Skipped: it holds a kept path"
        case .keepUncertain: return "Skipped: TinySift could not tell whether it holds a kept path"
        case .heldByProcess: return "Skipped: a running process is using it"
        }
    }
}

extension FfiPreviewExclusion {
    /// Left out because it would carry items the selection does not hold (PC-C3).
    var blocksReview: Bool {
        if case .coversUnselected = reason { return true }
        return false
    }

    /// Left out because a saved rule, TinySift's own storage or a doubt keeps it in place.
    var isProtected: Bool {
        if case .protected = reason { return true }
        return false
    }
}

/// The four ways an uninstall item can end, in report order, each with a label and a symbol so colour never carries it alone.
enum ReportOutcome: CaseIterable {
    case moved, failed, skipped, notAttempted

    var title: String {
        switch self {
        case .moved: "Moved"
        case .failed: "Failed"
        case .skipped: "Skipped"
        case .notAttempted: "Not attempted"
        }
    }

    var symbol: String {
        switch self {
        case .moved: "checkmark"
        case .failed: "xmark"
        case .skipped: "arrow.turn.up.right"
        case .notAttempted: "circle.dashed"
        }
    }
}
