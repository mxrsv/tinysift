import Foundation
import TinyEngine

/// One row of `Using the most` (OV9): an application and its figure for the measure Overview ranks by.
struct OverviewTopApp: Equatable, Identifiable {
    let id: String
    let name: String
    /// `112%`, `4.1 GB`; a trailing `+` marks a total some processes could not add to.
    let value: String
    /// The application's mark, drawn before its name.
    var icon: StatsRowIcon = .none

    static let limit = 5

    /// The applications the list ranks: no background process, and no process an agent session owns.
    static func applications(_ groups: [AppGroup], sessions: [AgentSession]) -> [AppGroup] {
        ResourceTable.withoutSessions(groups, sessions: sessions).filter(\.isApplication)
    }

    /// The top applications by CPU or memory, in the steady order `ranking` holds (OV9, open question 9: applications only). A process
    /// an agent session owns counts for the session, so an editor's row is what the editor itself uses (SP2).
    @MainActor static func top(groups: [AppGroup], sessions: [AgentSession], sort: AppState.Sort, ranking: OverviewRanking) -> [OverviewTopApp] {
        let apps = applications(groups, sessions: sessions)
        let ordered = ranking.ordered(apps, sort: sort).filter { $0.overviewValue(sort: sort) != nil }
        return ordered.prefix(limit).map { group in
            let memory = sort == .memory
            let partial = memory ? group.memoryIsPartial : group.cpuIsPartial
            let text = (memory ? ResourceFormat.memory(group) : ResourceFormat.cpu(group)) ?? ""
            return OverviewTopApp(id: group.id, name: group.name, value: CleanSizeMark.floor(partial).write(text), icon: group.mark)
        }
    }
}

/// The top-left cell (OV1): the attention block or one sentence, never both, and never a claim the data cannot back.
enum OverviewHero: Equatable {
    case attention([AttentionLine])
    case sentence(VerdictLine)
    /// No sample yet, or none that could be read.
    case waiting(String)
}

/// Whether the Mac has been read yet: the tiles say `Connecting…` before the first sample and `Unavailable` after a failed one.
enum OverviewPhase: Equatable {
    case connecting, unavailable, ready

    var word: String? {
        switch self {
        case .connecting: "Connecting…"
        case .unavailable: "Unavailable"
        case .ready: nil
        }
    }
}

/// What the board reads (OV1–OV10): the Mac's readings and the app's records, as plain values so a scene and a check feed the same
/// derivation the window does.
struct OverviewBoardInputs {
    var phase = OverviewPhase.ready
    var usage: FfiSystemUsage?
    var record = MachineRecord()
    var disk: FfiDiskCapacity?
    var diskRecord = DiskRecord()
    var battery: BatteryAvailability?
    var health: BatteryHealth?
    var coreKinds: [CoreKind]? = CoreClusters.kinds
    var attention = AttentionInputs()
    var limits: [AgentLimitTile] = []
    /// `nil` when the sample is not current: sessions are then neither counted nor guessed.
    var sessions: [AgentSession]?
    var top: [OverviewTopApp] = []
    /// When true, omits agent sessions, limits, and long-range network totals.
    var locked = false
    var now = Date()
    var locale = Locale.autoupdatingCurrent
    /// `Network speed` (MO2).
    var networkUnit = NetworkSpeedUnit.bytes
}

/// The board's content (OV1–OV9), derived once from `OverviewBoardInputs`. A state changes what the tiles hold, never which tiles
/// there are (BL6).
struct OverviewBoardModel {
    let phase: OverviewPhase
    let hero: OverviewHero
    let cpu: OverviewCPU?
    let ram: OverviewRAM?
    let disk: OverviewDisk?
    let network: OverviewNetwork
    /// `nil` on a Mac without a battery (R9): Disk and Network take its place.
    let battery: OverviewBattery?
    let limits: [OverviewLimitSource]
    let sessions: OverviewSessions?
    let top: [OverviewTopApp]
    let locked: Bool

    init(_ inputs: OverviewBoardInputs) {
        phase = inputs.phase
        locked = inputs.locked
        cpu = OverviewCPU(usage: inputs.usage, kinds: inputs.coreKinds)
        ram = OverviewRAM(usage: inputs.usage)
        disk = OverviewDisk(capacity: inputs.disk, record: inputs.diskRecord)
        network = OverviewNetwork(usage: inputs.usage, record: inputs.record, locked: inputs.locked, unit: inputs.networkUnit)
        battery = OverviewBattery(availability: inputs.battery, health: inputs.health)
        limits = inputs.locked ? [] : OverviewLimitSource.sources(inputs.limits, now: inputs.now, locale: inputs.locale)
        sessions = inputs.locked ? nil : inputs.sessions.map(OverviewSessions.init)
        top = inputs.top
        hero = Self.hero(inputs, limits: limits, sessions: sessions)
    }

    /// Attention lines for Overview; when `locked` is true, omits agent limits and session streaks.
    static func attention(_ inputs: AttentionInputs, locked: Bool = false) -> [AttentionLine] {
        var visible = inputs
        if locked {
            visible.limits = []
            visible.streaks = visible.streaks.filter { if case .group = $0.subject { true } else { false } }
        }
        return AttentionRules.lines(visible)
    }

    private static func hero(_ inputs: OverviewBoardInputs, limits: [OverviewLimitSource], sessions: OverviewSessions?) -> OverviewHero {
        let lines = attention(inputs.attention, locked: inputs.locked)
        if !lines.isEmpty { return .attention(lines) }
        if inputs.usage == nil {
            return .waiting(inputs.phase == .connecting ? "Reading your Mac…" : "Readings from this Mac are unavailable.")
        }
        return .sentence(OverviewSentence.make(sessions: sessions, limit: limits.lazy.compactMap(\.limit).first))
    }
}
