import Foundation
import TinyEngine

// The Browsers page as data (B5, B12, B13, B15, B28, B32, B33, B34; R1, R6, R12, R15): each
// browser with its profiles in core's order, and per profile the three parts the page ticks. Space is every `browser-caches` item core
// filed under the profile by its evidence (`FfiEvidence.browserProfile`), split by folder for the legend; Offline site data is
// `browser-offline-data`; Privacy is the scan's counts. Every byte figure is what the Clean control would take of those items
// (`CleanHeadroomBasis.selection`, Kept paths and the consent rule applied), so a part's figure and the button's sum agree (FE-D3).
// Logic only: `BrowsersState` builds it, `LookBrowsers*` draw it.
//
// Public API
//   BrowserProfileKey                     a profile's place: its browser and the browser's key for it
//   BrowserPart, BrowserTicks             the three parts, and which are ticked (Space ahead, the others never)
//   BrowserBytes, BrowserSpaceKind        a byte part's items, figure and legend
//   BrowserPrivacyReading                 what Privacy can say for a profile
//   BrowserProfileModel, BrowserGroupModel, BrowsersPageModel.build(...)
//   BrowserProfileModel.rowParts / rowTickable / rowMark(_:)
//                                         the table row's one tick: Space and Privacy together (owner 2026-12-07, D1)

struct BrowserProfileKey: Hashable, Sendable {
    let kind: FfiBrowserKind
    let profileID: String
}

enum BrowserPart: String, CaseIterable, Sendable {
    case space, offline, privacy

    /// Only what rebuilds itself starts ticked (AGENTS.md Clean rule; B33: offline data can hold files saved for offline use).
    var tickedAhead: Bool { self == .space }

    var categoryID: String? {
        switch self {
        case .space: BrowsersPageModel.cachesID
        case .offline: BrowsersPageModel.offlineID
        case .privacy: nil
        }
    }
}

/// The person's ticks, by profile. A part starts as `tickedAhead` says; a tick survives a rescan, a profile that went keeps none.
struct BrowserTicks: Equatable {
    private var flipped: [BrowserPart: Set<BrowserProfileKey>] = [:]

    func isTicked(_ part: BrowserPart, of key: BrowserProfileKey) -> Bool {
        flipped[part, default: []].contains(key) != part.tickedAhead
    }

    mutating func set(_ part: BrowserPart, of key: BrowserProfileKey, to ticked: Bool) {
        if ticked == part.tickedAhead { flipped[part, default: []].remove(key) } else { flipped[part, default: []].insert(key) }
    }
}

/// Space's legend: the folder a cache item is (core's `Cache`, `Code Cache`, `Storage`, `GPUCache`, `ScriptCache`, Firefox's `cache2`,
/// Safari's `WebKitCache` or `NetworkCache`).
enum BrowserSpaceKind: CaseIterable, Sendable {
    case cache, codeCache, other

    var name: String {
        switch self {
        case .cache: "Cache"
        case .codeCache: "Code cache"
        case .other: "Other"
        }
    }

    static func of(path: String) -> Self {
        switch (path as NSString).lastPathComponent {
        case "Cache", "cache2", "WebKitCache", "NetworkCache": .cache
        case "Code Cache": .codeCache
        default: .other
        }
    }
}

/// A byte part of one profile: its items, what its Clean takes of them, and the legend's split of that. With no items (Clean offered
/// none: the browser runs) it is core's measure of the profile's folders, shown but never taken (B12).
struct BrowserBytes: Equatable {
    var ids: Set<String> = []
    var bytes: UInt64 = 0
    /// Part of it could not be read or an item is an upper bound: the figure is "at least".
    var isFloor = false
    var byKind: [BrowserSpaceKind: UInt64] = [:]
}

/// What a byte part can say: still scanning, not read (a running browser's folders, a scan that failed), or its items.
enum BrowserBytesReading: Equatable {
    case scanning, unread
    case found(BrowserBytes)

    var bytes: BrowserBytes? { if case .found(let bytes) = self { bytes } else { nil } }
}

struct BrowserPrivacyCounts: Equatable {
    var trackers: UInt64 = 0
    var old: UInt64 = 0
    var kept: UInt64 = 0
    var history: UInt64 = 0
    /// B32: no history at all, so only cookies unused for 90 days count.
    var historyIsEmpty = false

    /// What Privacy's Clean takes, in cookies (B28: privacy in counts).
    var cookies: UInt64 { trackers.saturatingAdd(old) }
    var isEmpty: Bool { cookies == 0 && history == 0 }
}

enum BrowserPrivacyReading: Equatable {
    case scanning
    /// macOS refused the read: the Full Disk Access guide (B23).
    case locked
    /// Core does not read this browser's cookies (Safari, B20): its history is cleared in the browser (B18).
    case notSupported
    case failed(String)
    case counts(BrowserPrivacyCounts)

    var counts: BrowserPrivacyCounts? { if case .counts(let counts) = self { counts } else { nil } }
}

/// The browser a group and its profiles belong to.
struct BrowserIdentity: Equatable {
    let kind: FfiBrowserKind
    /// What the browser calls itself: "Google Chrome".
    let name: String
    let bundleID: String
    /// Core's running check; nil when it could not answer, which counts as running: nothing is offered to clean.
    let running: Bool?

    var isRunning: Bool { running != false }
    var shortName: String { BrowsersCopy.shortName(kind, name: name) }
}

struct BrowserProfileModel: Identifiable, Equatable {
    let key: BrowserProfileKey
    let browser: BrowserIdentity
    let name: String
    let account: String?
    /// The account photo's path, only when the browser shows it.
    let picture: String?
    /// Chrome's own avatar colour is set: the avatar takes one of the page's part tones by this index (B34).
    let toneIndex: Int?
    /// The profile is its browser's only one: its row is the browser's (mock `.bp.solo`).
    let solo: Bool
    let space: BrowserBytesReading
    let offline: BrowserBytesReading
    let privacy: BrowserPrivacyReading
    let extensions: [FfiBrowserExtension]
    /// macOS refused a read of this profile: the Full Disk Access gate (B23).
    let locked: Bool
    /// The scan's consent for this profile's privacy write was spent (a Clean ran, Undo or not): a new scan gives a new one.
    var privacySpent = false
    var id: BrowserProfileKey { key }

    /// The parts a table row's one tick covers (owner 2026-12-07, D1): the profile's caches and its Privacy. Offline site data stays
    /// in the panel (B33: it can hold files saved for offline use).
    static let rowParts: [BrowserPart] = [.space, .privacy]

    /// A running browser's Space and Privacy can be ticked, and its Clean quits it first (D2, `BrowsersState.requestClean`); its offline
    /// site data cannot. Core offers no cache item of a running browser, so its Space is then core's measure, taken once it has quit and
    /// the page has scanned again.
    func canTick(_ part: BrowserPart) -> Bool {
        guard !locked else { return false }
        if browser.isRunning {
            switch part {
            case .space: return !(space.bytes?.ids ?? []).isEmpty || (space.bytes?.bytes ?? 0) > 0
            case .offline: return false
            case .privacy: return privacyCleanable
            }
        }
        switch part {
        case .space: return !(space.bytes?.ids ?? []).isEmpty
        case .offline: return !(offline.bytes?.ids ?? []).isEmpty
        case .privacy: return privacyCleanable
        }
    }

    private var privacyCleanable: Bool { !privacySpent && (privacy.counts.map { $0.cookies > 0 || $0.history > 0 } ?? false) }

    /// The table row's tick can act: Space or Privacy has something to clean (D1).
    var rowTickable: Bool { Self.rowParts.contains { canTick($0) } }

    /// The table row's mark (D1): on when every part of `rowParts` that can be cleaned is ticked, mixed when some, off when none.
    func rowMark(_ ticks: BrowserTicks) -> SmartCleanCard.Mark {
        let cleanable = Self.rowParts.filter { canTick($0) }
        let ticked = cleanable.filter { ticks.isTicked($0, of: key) }.count
        if ticked == 0 { return .off }
        return ticked == cleanable.count ? .on : .mixed
    }
}

struct BrowserGroupModel: Identifiable, Equatable {
    let browser: BrowserIdentity
    let profiles: [BrowserProfileModel]
    /// What Chrome's on-device AI model takes, 0 with none. Shown only: no Clean figure counts it and no tick takes it, since Chrome
    /// downloads it again until On-device AI is off, and removes it itself then.
    var aiModelBytes: UInt64 = 0
    var id: FfiBrowserKind { browser.kind }
}

/// What the one Clean button takes now: the ticked parts of every profile that can be cleaned (B28).
struct BrowsersCleanPlan: Equatable {
    /// Every ticked Space and Offline site data item: the IDs the Clean preview is asked for (consent: only these move).
    var itemIDs: Set<String> = []
    var bytes: UInt64 = 0
    var isFloor = false
    /// Profiles whose Privacy is ticked, with what their write takes.
    var privacy: [BrowserProfileKey: BrowserPrivacyCounts] = [:]
    /// Profiles of a running browser whose Space is ticked (D2): core offers none of their items until the browser quits, so `bytes`
    /// counts core's measure of their folders, and the Clean scans again after the quit for the items it then takes.
    var waiting: Set<BrowserProfileKey> = []
    /// The running browsers this plan holds a ticked part of, in core's order: Clean asks to quit each first (D2).
    var quitFirst: [BrowserIdentity] = []

    var cookies: UInt64 { privacy.values.reduce(0) { $0.saturatingAdd($1.cookies) } }
    var historyEntries: UInt64 { privacy.values.reduce(0) { $0.saturatingAdd($1.history) } }
    var isEmpty: Bool { itemIDs.isEmpty && privacy.isEmpty && waiting.isEmpty }
}

struct BrowsersPageModel: Equatable {
    static let cachesID = "browser-caches"
    static let offlineID = "browser-offline-data"
    /// Clean coverage wave A (CE-A7, owner 2026-11-30): the Chromium GPU and shader
    /// caches Browser Caches also holds. Space shows them with the profile's other caches; one at a browser's data root (no profile)
    /// is shown under the browser's first profile.
    static let profilesID = "browser-profiles"
    static let categoryIDs = [cachesID, offlineID, profilesID]

    /// How far the Clean scan of one category got.
    enum CategoryState: Equatable { case scanning, unread, read }

    let groups: [BrowserGroupModel]
    /// What the toolbar's Clean All takes: the ticked parts of every profile (B28).
    let plan: BrowsersCleanPlan
    /// What a profile's own Clean takes: its ticked parts alone (B28, owner 2026-11-23).
    var profilePlans: [BrowserProfileKey: BrowsersCleanPlan] = [:]

    /// The plan of one profile's Clean, or Clean All's when `key` is nil.
    func plan(_ key: BrowserProfileKey?) -> BrowsersCleanPlan {
        guard let key else { return plan }
        return profilePlans[key] ?? BrowsersCleanPlan()
    }

    var profiles: [BrowserProfileModel] { groups.flatMap(\.profiles) }
    /// macOS keeps every browser found private: nothing was read, so nothing is known to be there or not (widget-board D332).
    var needsAccess: Bool { !groups.isEmpty && profiles.allSatisfy(\.locked) }
    func profile(_ key: BrowserProfileKey?) -> BrowserProfileModel? { profiles.first { $0.key == key } }

    /// What the page knows besides the scan and the discovery: what this session did since the scan.
    struct Session: Equatable {
        /// Profiles whose privacy write ran: their counts read as taken until Undo puts them back.
        var privacyCleaned: Set<BrowserProfileKey> = []
        /// Profiles whose consent a write spent, Undo or not: no second privacy Clean before a new scan.
        var privacySpent: Set<BrowserProfileKey> = []
        /// Browsers core refused a write for because they run, since the scan said they did not: the quit line shows (B12).
        var runningNow: Set<FfiBrowserKind> = []
        /// Browsers whose data macOS keeps private by the app's own probe (`PermissionProbes.safariData`, R11), whatever core said:
        /// their profiles show the Full Disk Access line.
        var noAccess: Set<FfiBrowserKind> = []
    }

    /// `report` (nil before the first Browsers scan), the Clean discovery's categories, how far each of the two categories' scans got,
    /// the basis every Clean figure comes from, the ticks, and what this session did since the scan.
    @MainActor static func build(report: FfiBrowsersReport?, browsersScanning: Bool, categories: [FfiCleanCategory],
                                 state: (String) -> CategoryState, basis: CleanHeadroomBasis, gone: Set<String>, ticks: BrowserTicks,
                                 session: Session = Session()) -> Self {
        let scope = Set(categoryIDs)
        var gpu = items(in: categories, id: profilesID)
        for browser in report?.browsers ?? [] {
            let root = BrowserProfileKey(kind: browser.kind, profileID: "")
            if let first = browser.profiles.first, first.id != "", let found = gpu.removeValue(forKey: root) {
                gpu[BrowserProfileKey(kind: browser.kind, profileID: first.id), default: []] += found
            }
        }
        let caches = items(in: categories, id: cachesID).merging(gpu, uniquingKeysWith: +)
        let offline = items(in: categories, id: offlineID)
        // Space reads two categories: still scanning while either is, otherwise as `browser-caches` reads.
        let spaceState: CategoryState = state(profilesID) == .scanning ? .scanning : state(cachesID)
        func bytes(_ found: [BrowserProfileKey: [FfiCleanCandidate]], _ key: BrowserProfileKey, _ reading: CategoryState,
                   measured: BrowserBytes?) -> BrowserBytesReading {
            switch reading {
            case .scanning: return .scanning
            case .unread: return measured.map(BrowserBytesReading.found) ?? .unread
            case .read:
                // An item a running process held when the scan ended is never taken by a part: a part is ticked whole, a run would
                // skip the item, and the figure is what the control takes (`CleanState.isHeldByProcess`).
                let all = (found[key] ?? []).filter { !CleanState.isHeldByProcess($0) }
                // Clean offered nothing for the profile (core leaves a running browser's folders out, or a process holds every
                // folder): core's measure shows instead, never taken. A profile whose items a run took reads what is left of them.
                if all.isEmpty, let measured { return .found(measured) }
                let list = all.filter { !gone.contains($0.id) }
                let removal = basis.selection(Set(list.map(\.id)), in: scope).whole
                var part = BrowserBytes(ids: removal.candidateIDs, bytes: removal.totals.bytes, isFloor: removal.totals.isFloor)
                for item in list where removal.candidateIDs.contains(item.id) {
                    part.byKind[BrowserSpaceKind.of(path: item.path), default: 0] += item.sizeBytes
                }
                return .found(part)
            }
        }
        var groups: [BrowserGroupModel] = []
        var listed = Set<BrowserProfileKey>()
        for browser in report?.browsers ?? [] {
            let identity = BrowserIdentity(kind: browser.kind, name: browser.name, bundleID: browser.bundleId,
                                           running: session.runningNow.contains(browser.kind) ? true : browser.running)
            let browserLocked = browser.issue?.kind == .permissionDenied || session.noAccess.contains(browser.kind)
            var keys = browser.profiles.map { BrowserProfileKey(kind: browser.kind, profileID: $0.id) }
            // A cache folder core filed under a profile the scan did not list still shows, so the button never takes an unseen byte.
            let extra = Set(caches.keys).union(offline.keys).filter { $0.kind == browser.kind && !keys.contains($0) }
            keys += extra.sorted { $0.profileID < $1.profileID }
            // With its profile list refused no profile has a name: one row stands for the browser, so it never goes missing.
            if keys.isEmpty, browserLocked { keys = [BrowserProfileKey(kind: browser.kind, profileID: "")] }
            let solo = keys.count == 1
            let profiles = keys.enumerated().map { index, key -> BrowserProfileModel in
                listed.insert(key)
                let record = browser.profiles.first { $0.id == key.profileID }
                let unbound = record == nil ? evidenceName(caches[key] ?? offline[key] ?? [], fallback: key.profileID) : nil
                let locked = browserLocked || record?.privacy.issue?.kind == .permissionDenied
                let measured = record.map(\.space)
                return BrowserProfileModel(
                    key: key, browser: identity, name: record?.name ?? unbound ?? browser.name, account: record?.userName,
                    picture: record.flatMap { $0.avatar.usesAccountPicture ? $0.avatar.accountPicture : nil },
                    toneIndex: record?.highlightColor == nil ? nil : index, solo: solo,
                    space: bytes(caches, key, spaceState, measured: measured.map(spaceMeasure)),
                    offline: bytes(offline, key, state(offlineID), measured: measured.map { BrowserBytes(bytes: $0.offlineBytes) }),
                    privacy: privacyReading(record, locked: locked, scanning: browsersScanning && report == nil,
                                            cleaned: session.privacyCleaned.contains(key)),
                    extensions: sortedExtensions(record?.extensions ?? []), locked: locked, privacySpent: session.privacySpent.contains(key))
            }
            if !profiles.isEmpty {
                groups.append(BrowserGroupModel(browser: identity, profiles: profiles,
                                                aiModelBytes: browser.aiModelBytes))
            }
        }
        let all = groups.flatMap(\.profiles)
        let plan = plan(all, ticks: ticks, basis: basis, scope: scope)
        let profilePlans = Dictionary(all.map { ($0.key, Self.plan([$0], ticks: ticks, basis: basis, scope: scope)) },
                                      uniquingKeysWith: { first, _ in first })
        return BrowsersPageModel(groups: groups, plan: plan, profilePlans: profilePlans)
    }

    /// Core's measure of a profile's Space folders, split as the legend splits them.
    private static func spaceMeasure(_ space: FfiProfileSpace) -> BrowserBytes {
        let byKind: [BrowserSpaceKind: UInt64] = [.cache: space.cacheBytes, .codeCache: space.codeCacheBytes, .other: space.otherBytes]
        return BrowserBytes(bytes: byKind.values.reduce(0) { $0.saturatingAdd($1) }, byKind: byKind)
    }

    /// The Clean candidates of one category by the profile their evidence names, those a run took included.
    static func items(in categories: [FfiCleanCategory], id: String) -> [BrowserProfileKey: [FfiCleanCandidate]] {
        var found: [BrowserProfileKey: [FfiCleanCandidate]] = [:]
        for candidate in categories.first(where: { $0.id == id })?.candidates ?? [] {
            for case let .browserProfile(_, kind, profileID, _) in candidate.evidence {
                found[BrowserProfileKey(kind: kind, profileID: profileID), default: []].append(candidate)
                break
            }
        }
        return found
    }

    private static func evidenceName(_ items: [FfiCleanCandidate], fallback: String) -> String {
        for item in items {
            for case let .browserProfile(_, _, _, name) in item.evidence where !name.isEmpty { return name }
        }
        return fallback
    }

    private static func privacyReading(_ record: FfiBrowserProfile?, locked: Bool, scanning: Bool, cleaned: Bool) -> BrowserPrivacyReading {
        if scanning { return .scanning }
        if locked { return .locked }
        guard let privacy = record?.privacy else { return .failed(BrowsersCopy.privacyUnread) }
        if !privacy.supported {
            switch privacy.issue?.kind {
            case .notSupported?, nil: return .notSupported
            case .permissionDenied?: return .locked
            case .unreadable?, .malformed?, .unknownSchema?: return .failed(BrowsersCopy.privacyUnread)
            }
        }
        if cleaned { return .counts(BrowserPrivacyCounts(kept: privacy.kept, historyIsEmpty: privacy.historyIsEmpty)) }
        return .counts(BrowserPrivacyCounts(trackers: privacy.trackers, old: privacy.old, kept: privacy.kept,
                                            history: privacy.oldHistoryEntries, historyIsEmpty: privacy.historyIsEmpty))
    }

    /// Flagged first (Disabled, Not updated in 1 year), then by name (mock `extBlock`).
    private static func sortedExtensions(_ list: [FfiBrowserExtension]) -> [FfiBrowserExtension] {
        list.enumerated().sorted { lhs, rhs in
            let flagged = (lhs.element.disabled || lhs.element.stale, rhs.element.disabled || rhs.element.stale)
            return flagged.0 != flagged.1 ? flagged.0 : lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// The ticked parts of every profile that can be ticked: the items as one selection, so overlaps and Kept paths count once, as
    /// the run will take them.
    @MainActor private static func plan(_ profiles: [BrowserProfileModel], ticks: BrowserTicks, basis: CleanHeadroomBasis,
                                        scope: Set<String>) -> BrowsersCleanPlan {
        var ids = Set<String>()
        var privacy: [BrowserProfileKey: BrowserPrivacyCounts] = [:]
        var waiting = Set<BrowserProfileKey>()
        var measured: UInt64 = 0
        var measuredFloor = false
        var quitFirst: [BrowserIdentity] = []
        for profile in profiles {
            var holds = false
            if ticks.isTicked(.space, of: profile.key), profile.canTick(.space), let space = profile.space.bytes {
                holds = true
                if space.ids.isEmpty {
                    // A running browser's Space (D2): core's measure until it quits.
                    waiting.insert(profile.key)
                    measured = measured.saturatingAdd(space.bytes)
                    measuredFloor = measuredFloor || space.isFloor
                } else {
                    ids.formUnion(space.ids)
                }
            }
            if ticks.isTicked(.offline, of: profile.key), profile.canTick(.offline) {
                holds = true
                ids.formUnion(profile.offline.bytes?.ids ?? [])
            }
            if ticks.isTicked(.privacy, of: profile.key), profile.canTick(.privacy), let counts = profile.privacy.counts {
                holds = true
                privacy[profile.key] = counts
            }
            if holds, profile.browser.isRunning, !quitFirst.contains(where: { $0.kind == profile.browser.kind }) {
                quitFirst.append(profile.browser)
            }
        }
        let whole = ids.isEmpty ? CleanRemoval() : basis.selection(ids, in: scope).whole
        return BrowsersCleanPlan(itemIDs: whole.candidateIDs, bytes: whole.totals.bytes.saturatingAdd(measured),
                                 isFloor: whole.totals.isFloor || measuredFloor, privacy: privacy, waiting: waiting,
                                 quitFirst: quitFirst.sorted { $0.kind.order < $1.kind.order })
    }
}
