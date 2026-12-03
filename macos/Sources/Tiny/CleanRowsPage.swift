import SwiftUI

/// The layout of a Headroom screen, from plain values: the mock's Developer panel.
/// The live screen (`CleanCardsScreen`) and the scene fixtures draw through it, so what the owner compares by eye is what runs.
///
/// Top to bottom: the title with Scan again (when something is scanned), notices, what Clean frees here (CR1) over the screen's slice
/// of the disk bar, the ranked rows (CR2), the report-only sentence (CR3), and the round button docked at the bottom centre (CR5).
struct CleanRowsPage<Notices: View>: View {
    let screen: CleanCatalog.Screen
    /// In the order to show.
    let rows: [CleanRowModel]
    var report: CleanReportLine?
    /// The round button's scope that deletes for good: CR1's figure. Nil until something is scanned.
    var freed: UInt64?
    var freedMark: CleanSizeMark = .exact
    var reading: HeadroomReading?
    let round: CleanRoundModel
    /// Fills the round button's ring while a scan runs.
    var progress: Double?
    /// The Clean face's ring: this screen's one arc, in its tone (RD2, RD10). Empty on every other face.
    var roundArcs: [CleanRoundRing.Arc] = []
    /// The run on the button: the same states as Smart Clean's (RD10), from the first step until the button has checked.
    var run: CleanRunMeter?
    var runChecked = false
    var showsScanAgain = false
    var inertReason: String?
    var actions = CleanRowActions()
    var scanAgain: () -> Void = {}
    var pressRound: () -> Void = {}
    var reveal: (String) -> Void = { _ in }
    @ViewBuilder var notices: Notices
    @Environment(\.colorScheme) private var scheme

    /// Under the last row, so the round button never covers one.
    static var dockClearance: CGFloat { 150 }
    /// The mock puts the button's centre 72 pt above the panel's bottom edge, 20 pt clear; the container's padding is 24.
    private static var dockDrop: CGFloat { 4 }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    notices
                    VStack(alignment: .leading, spacing: Theme.Space.s4) {
                        CleanScreenReading(bytes: freed, mark: freedMark)
                        if let reading { HeadroomDiskBar(reading: reading, height: 54) }
                    }
                    .padding(.top, 26)
                    CleanRowsList(rows: rows, inertReason: inertReason, actions: actions).padding(.top, 26)
                    if let report { CleanReportLineView(report: report, reveal: reveal) }
                }
                .padding(.bottom, Self.dockClearance)
            }
            .scrollIndicators(.automatic)
            dock
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .top) { stageLight }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s4) {
            Text(screen.title).font(.scaled(.title, .title)).tracking(-0.65).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if showsScanAgain {
                Button(action: scanAgain) {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.clockwise").font(.icon(.small, weight: .medium)).accessibilityHidden(true)
                        Text("Scan again")
                    }
                    .lineLimit(1).fixedSize()
                }
                .buttonStyle(SmartCleanButtonStyle(kind: .ghost)).focusEffectDisabled()
            }
        }
        .frame(minHeight: 40)
    }

    /// Centred, over a fade into the canvas so rows never run under it.
    private var dock: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Theme.Look.page.opacity(0), Theme.Look.page], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.62))
                .frame(height: 170).padding([.horizontal, .bottom], -Theme.Space.s6).allowsHitTesting(false)
            CleanRoundButton(placement: .docked, face: .label(round.title, detail: round.detail), progress: progress,
                             arcs: round.intent == .clean ? roundArcs : [], run: run, checked: runChecked,
                             accessibilityLabel: run == nil ? round.accessibility : (runChecked ? "Cleaned" : "Cleaning, press to stop"),
                             action: pressRound)
                .disabled((!round.isEnabled || (round.intent == .clean && inertReason != nil)) && run == nil)
                .help(run != nil ? (runChecked ? "" : "Stop") : round.intent == .clean ? inertReason ?? "Asks you to confirm before anything changes" : "")
                .padding(.bottom, -Self.dockDrop)
        }
    }

    /// One stage light per screen in its tone (VX1), the mock's `.light`: an ellipse from the top edge (about 630 wide, 600 tall), 16% dark and 11% light.
    private var stageLight: some View {
        let tone = Theme.cleanTone(screen)
        return EllipticalGradient(colors: [tone.opacity(scheme == .dark ? 0.16 : 0.11), tone.opacity(0)], center: .top,
                                  startRadiusFraction: 0, endRadiusFraction: 0.35)
            .frame(width: 900, height: 870).offset(y: -60).allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension CleanRowsPage where Notices == EmptyView {
    init(screen: CleanCatalog.Screen, rows: [CleanRowModel], report: CleanReportLine? = nil, freed: UInt64?, freedMark: CleanSizeMark = .exact,
         reading: HeadroomReading? = nil, round: CleanRoundModel) {
        self.init(screen: screen, rows: rows, report: report, freed: freed, freedMark: freedMark, reading: reading, round: round) { EmptyView() }
    }
}

/// `+25.02 GB`, labelled Free after Clean, at the mock's 56 pt (`.a-read .reading`).
struct CleanScreenReading: View {
    /// nil until something is scanned: a dash.
    let bytes: UInt64?
    var mark: CleanSizeMark = .exact

    var body: some View {
        let parts = bytes.map { CleanFigure(bytes: $0, mark: mark) }
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                if let parts {
                    if !parts.lead.isEmpty { Text(parts.lead).font(.scaled(.title)).foregroundStyle(Theme.textMuted) }
                    Text("+" + parts.value).font(Theme.number(.display)).tracking(-1.96)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(parts.unit).font(Theme.number(.title)).foregroundStyle(Theme.textSecondary)
                        if !parts.trail.isEmpty { Text(parts.trail).font(Theme.number(.title)).foregroundStyle(Theme.textMuted) }
                    }
                } else {
                    Text("—").font(Theme.number(.display)).foregroundStyle(Theme.textMuted)
                }
            }
            .foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.6)
            Text("Free after Clean").font(.scaled(.body, weight: .medium)).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(parts.map { "\($0.spoken) free after Clean" } ?? "Free after Clean: not scanned")
    }
}
