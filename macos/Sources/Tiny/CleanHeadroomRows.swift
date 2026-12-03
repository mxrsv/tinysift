import SwiftUI

// The ranked rows of a Headroom screen (CR2–CR4, CS5) in the layout of the approved
// mock's `.a-row`: name with its neutral pill and one caption, a bar on the screen's shared scale, the amount, Review and Clean.
// Colour lives only in the bar (VX2): the pill, the amount and the buttons are neutral.
//
// Public API
//   struct CleanRowActions       what a row's controls do
//   struct CleanRowsList         the rows, hairline between, on one shared scale
//   struct CleanReportLineView   the one sentence for a report-only category (CR3), with Reveal in Finder

struct CleanRowActions {
    var scan: (String) -> Void = { _ in }
    var review: (String) -> Void = { _ in }
    var clean: (String) -> Void = { _ in }
    var allowAccess: (String) -> Void = { _ in }
    /// SC4: System Settings > General > Storage, where macOS removes simulator runtimes without Xcode.
    var openSystemSettings: () -> Void = { NSWorkspace.shared.open(CleanCopy.storageSettingsURL) }
}

struct CleanRowsList: View {
    /// In the order to show: `CleanRowModel.ordered` decides it, the list never sorts.
    let rows: [CleanRowModel]
    /// Why every Clean is inert right now (a scan or a run holds the engine), or nil.
    var inertReason: String?
    var actions = CleanRowActions()

    var body: some View {
        let scale = CleanRowModel.scale(of: rows)
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                CleanRowView(model: row, scale: scale, inertReason: inertReason, actions: actions)
            }
        }
    }
}

/// Name, bar, amount and controls on the mock's grid: `minmax(250, 1.1fr) 1.4fr 96 auto`, with a 20 pt gap (14 and 84 at the narrow minimum).
/// The amount column also holds the words of a ceiling (`up to`, `about`) before its figure, in every row, so a marked figure never shrinks
/// and no row's bar moves when one appears.
private struct CleanRowColumns: Layout {
    private static let controlsWidth: CGFloat = 148
    /// Room for a mark's words at the caption step: "about" and a gap.
    private static var leadRoom: CGFloat { TypeScale.size(.caption) * 3 }

    private struct Widths { var name, track, amount, controls, gap: CGFloat }

    private func widths(_ total: CGFloat) -> Widths {
        let narrow = total < 760
        let gap: CGFloat = narrow ? 14 : 20, amount: CGFloat = (narrow ? 84 : 96) + Self.leadRoom, nameMinimum: CGFloat = narrow ? 200 : 250
        let rest = max(0, total - amount - Self.controlsWidth - 3 * gap)
        let name = max(min(nameMinimum, rest), rest * 1.1 / 2.5)
        return Widths(name: name, track: max(0, rest - name), amount: amount, controls: Self.controlsWidth, gap: gap)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? 720, w = widths(total)
        let sizes = [w.name, w.track, w.amount, w.controls]
        let height = zip(subviews, sizes).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = widths(bounds.width)
        var x = bounds.minX
        for (subview, width) in zip(subviews, [w.name, w.track, w.amount, w.controls]) {
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + w.gap
        }
    }
}

struct CleanRowView: View {
    let model: CleanRowModel
    let scale: UInt64
    var inertReason: String?
    var actions = CleanRowActions()

    var body: some View {
        CleanRowColumns {
            name
            track
            amount
            controls
        }
        .padding(.vertical, Theme.Space.s4).padding(.horizontal, Theme.Space.s1)
        .opacity(model.isDim ? 0.55 : 1)
        .accessibilityElement(children: .contain)
    }

    // MARK: Name

    private var name: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(alignment: .center, spacing: 10) {
                Text(model.title).font(.scaled(.lead, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                CleanStatusPill(text: model.pill, tone: .neutral)
            }
            Text(model.captionText).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel(model.spoken)
    }

    // MARK: Bar

    private var track: some View {
        GeometryReader { proxy in
            let segments = model.bar(scale: scale)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.cleanTone(model.screen, .track))
                if !segments.isEmpty {
                    let total = segments.reduce(0) { $0 + $1.fraction }
                    let gaps = CGFloat(segments.count - 1) * 2
                    let drawn = max(0, proxy.size.width * total - gaps)
                    HStack(spacing: 2) {
                        ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                            Rectangle().fill(Theme.cleanTone(model.screen, segment.strength == .full ? .full : .own))
                                .frame(width: max(1, drawn * segment.fraction / total))
                        }
                    }
                    .frame(width: max(1, drawn + gaps), alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .stageAnimation(Theme.Motion.quick, value: segments)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    // MARK: Amount

    @ViewBuilder private var amount: some View {
        Group {
            if let badge = model.badge {
                CleanStatusPill(text: badge.rawValue, tone: .neutral)
            } else if let figure = model.figure {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    if !figure.lead.isEmpty { Text(figure.lead).font(.scaled(.caption)).foregroundStyle(Theme.textMuted) }
                    Text(figure.value).font(Theme.number(.title)).tracking(-0.44)
                        .foregroundStyle(model.state == .nothingFound ? Theme.textMuted : Theme.text)
                    if !figure.unit.isEmpty {
                        Text(figure.unit).font(.scaled(.body, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                            .hangingTrail(figure.mark, color: Theme.textMuted, font: .scaled(.body, weight: .semibold))
                    }
                }
                .lineLimit(1).fixedSize()
            } else if model.state == .scanning {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Scanning…")
                }
                .font(.scaled(.body)).foregroundStyle(Theme.textMuted)
            } else if model.state == .waiting {
                Text("Waiting").font(.scaled(.body)).foregroundStyle(Theme.textMuted)
            } else {
                Text("—").font(Theme.number(.title)).foregroundStyle(Theme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityHidden(true)
    }

    // MARK: Controls

    @ViewBuilder private var controls: some View {
        HStack(spacing: Theme.Space.s2) {
            switch model.action {
            case .scan: button("Scan", label: "Scan \(model.title)") { actions.scan(model.id) }
            case .scanAgain: button("Scan again", label: "Scan \(model.title) again") { actions.scan(model.id) }
            case .allowAccess: button("Allow access…", label: "Allow access for \(model.title)") { actions.allowAccess(model.id) }
            case .openSystemSettings:
                button("Open Settings…", label: "Open System Settings for \(model.title)") { actions.openSystemSettings() }
            case .reviewAndClean:
                button("Review", label: "Review \(model.title)") { actions.review(model.id) }
                button("Clean", label: "Clean \(model.title), \(CleanFigure(bytes: model.bytes, mark: model.mark).spoken)", inert: cleanInert) {
                    actions.clean(model.id)
                }
            case nil: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// Clean is inert while a scan or a run holds the engine, and when nothing in the row may be cleaned without a look.
    private var cleanInert: String? { inertReason ?? (model.canClean ? nil : "Nothing here is safe to clean without a look. Review it first.") }

    private func button(_ title: String, label: String, inert: String? = nil, action: @escaping () -> Void) -> some View {
        Button(title) { if inert == nil { action() } }
            .buttonStyle(CleanRowButtonStyle(dimmed: inert != nil)).help(inert ?? "").accessibilityLabel(label)
            // Inert stays enabled so the tooltip shows; VoiceOver gets the reason the tooltip gives.
            .accessibilityHint(inert ?? "")
    }
}

// MARK: Button styles

/// The mock's `.btn-soft`: a 30 pt capsule with the neutral fill, a 13 pt semibold label, no colour (VX2). Inert dims it and keeps the
/// tooltip that says why.
private struct CleanRowButtonStyle: ButtonStyle {
    let dimmed: Bool

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, dimmed: dimmed) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let dimmed: Bool
        @State private var hovering = false

        var body: some View {
            lookFace
        }

        /// The new look's quiet face; inert reads `ink3` and keeps the tooltip that says why.
        private var lookFace: some View {
            LookButtonFace(lively: true, pressed: configuration.isPressed, enabled: !dimmed) { configuration.label.lineLimit(1).fixedSize() }
                .handCursor(!dimmed)
        }
    }
}

// MARK: Report only (CR3)

struct CleanReportLineView: View {
    let report: CleanReportLine
    var reveal: (String) -> Void = { _ in }

    var body: some View {
        let rest = String(report.text.dropFirst(report.name.count))
        HStack(spacing: 10) {
            Image(systemName: "externaldrive").font(.icon(.medium)).foregroundStyle(Theme.textSecondary).frame(width: 18).accessibilityHidden(true)
            (Text(report.name).fontWeight(.semibold).foregroundColor(Theme.text) + Text(rest)).font(.scaled(.body))
                .foregroundStyle(Theme.textSecondary).accessibilityLabel(report.spoken)
            Spacer(minLength: 8)
            if let path = report.revealPath {
                Button { reveal(path) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.up.forward.square").accessibilityHidden(true)
                        Text("Reveal")
                    }
                    .lineLimit(1).fixedSize()
                }
                .buttonStyle(SmartCleanButtonStyle(kind: .ghost)).focusEffectDisabled().accessibilityLabel("Reveal \(report.name) in Finder")
            }
        }
        .padding(.vertical, 14).padding(.horizontal, Theme.Space.s1)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .padding(.top, 18)
    }
}
