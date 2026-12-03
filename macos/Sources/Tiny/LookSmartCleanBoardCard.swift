import AppKit
import SwiftUI
import TinyEngine

// Smart Clean board's card and its toolbar actions (R4, R5, R7, R8, D10, D15, D17); drawn by
// `LookSmartCleanBoard`.

// MARK: Card

/// A file row of a card (Your files' groups, the Trash's largest items): its Finder icon, name and size.
struct LookBoardFileRow: Identifiable, Equatable {
    enum Icon: Equatable {
        /// The system's icon for a folder or a file of this name's kind (`LookItemIcons`).
        case folder(String)
        case file(String)
        /// The item's own Finder icon (`CleanReviewIcon`).
        case path(String)
    }

    let id: String
    let name: String
    let icon: Icon
    let size: String

    init(id: String, name: String, icon: Icon, bytes: UInt64) {
        self.init(id: id, name: name, icon: icon, size: CleanCopy.bytes(bytes))
    }

    init(id: String, name: String, icon: Icon, size: String) {
        self.id = id
        self.name = name
        self.icon = icon
        self.size = size
    }
}

/// One board card (R4): its name, the large symbol in its tone over its soft light, the measured lead, at most one quiet line, the card's
/// own form, and `Select` and Review on its bottom edge (D17). An unpicked card is drawn as a picked one but its `Select` (HC26).
struct LookSmartCleanBoardCard: View {
    enum Tail: Equatable {
        /// The groups past the shown rows as one `N more` row (Caches).
        case more
        /// Their names as one quiet line beside Review (Developer data).
        case line
    }

    enum Form: Equatable {
        case ranked(tail: Tail)
        case files([LookBoardFileRow])
    }

    /// RM2: the groups the scan could not read in full, as the card's orange line, the sentence in its tooltip.
    struct Unread: Equatable {
        let line: String
        let help: String
    }

    let card: SmartCleanBoardCard
    let form: Form
    var line: String?
    var unread: Unread?
    /// `Allow access…`: the Full Disk Access guide, only where it has something to do (permission-warnings R8).
    var allowAccess: (() -> Void)?
    /// 4 or 6 columns: a bar runs from the name to the size (D10).
    var wide = false
    var bars = true
    /// A narrow card (2 of 6 columns, a compact board, a panel open): no other-groups line in its foot, so `Select` and Review fit.
    var narrow = false
    var rows = LookSmartCleanBoardLayout.rows
    var reviewing = false
    var lockReason: String?
    var reviewEnabled = true
    var selectEnabled = true
    /// Room the board adds above the foot so its rows fill the page's height instead of leaving it empty under the last row.
    var stretch: CGFloat = 0
    let toggle: () -> Void
    let review: () -> Void

    private typealias Layout = LookSmartCleanBoardLayout

    var body: some View {
        let tone = Self.tone(card.id)
        VStack(alignment: .leading, spacing: 0) {
            Text(card.name).font(.scaled(.label)).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.tail)
                .frame(height: Layout.nameRow).padding(.trailing, Layout.symbolRoom)
            lead.padding(.top, Theme.Space.s5)
            formView(tone).padding(.top, Theme.Space.s3)
            // The foot sits on the card's bottom edge (owner, 2026-12-01: Review not level across a row).
            Spacer(minLength: Theme.Space.s3 + stretch)
            foot
        }
        .padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topTrailing) { symbol(tone) }
        .lookCard()
        .overlay {
            if card.mark != .off || reviewing {
                RoundedRectangle(cornerRadius: Theme.Radius.group)
                    .strokeBorder(card.mark != .off ? tone.line : Theme.Look.ink3, lineWidth: Layout.outline)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        // A click on the body opens Review. The card is not a focusable control: as one, its keyboard tint covered the whole card once
        // Review opened (owner, 2026-12-01: a white layer over the card). The keyboard reaches its own `Select` and Review instead.
        .onTapGesture { if reviewEnabled { review() } }
        .handCursor(reviewEnabled)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(card.name)
    }

    static func tone(_ id: SmartCleanBoard.CardID) -> Theme.Look.BoardTone { .card(id) }

    // MARK: Parts

    /// The large symbol (broom, `shippingbox`, `folder`, `trash`) over the tone's soft light (mock `.big`, `.wash`).
    private func symbol(_ tone: Theme.Look.BoardTone) -> some View {
        ZStack(alignment: .topTrailing) {
            Circle().fill(RadialGradient(colors: tone.light, center: .center, startRadius: 0, endRadius: Layout.light / 2))
                .frame(width: Layout.light, height: Layout.light)
                .offset(Layout.lightOffset)
            Group {
                if card.id == .caches {
                    BroomGlyph(fitted: Layout.symbol, weight: TypeScale.weight(.title))
                } else {
                    Image(systemName: Self.symbolName(card.id)).resizable().scaledToFit()
                        .frame(width: Layout.symbol, height: Layout.symbol)
                }
            }
            .foregroundStyle(tone.mark)
            .padding(.top, Theme.Space.s3).padding(.trailing, Theme.Space.s4)
        }
        .accessibilityHidden(true)
    }

    static func symbolName(_ id: SmartCleanBoard.CardID) -> String { SmartCleanBoard.symbol(id) }

    /// The measured figure (R2); partly picked, the picked part `of` the whole (R5).
    private var lead: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                let mixed = card.mark == .mixed
                Text(CleanFigure.amount(mixed ? card.selectedBytes : card.bytes, mark: card.isFloor ? .atLeast : .exact))
                    .font(.scaled(.figure, .title)).numerals()
                if mixed {
                    Text("of \(CleanFigure.amount(card.bytes, mark: card.isFloor ? .atLeast : .exact))").font(.scaled(.label))
                        .foregroundStyle(Theme.Look.ink3)
                }
            }
            .lineLimit(1)
            if let line {
                Text(line).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(line)
            }
            if let unread { unreadLine(unread) }
            // The irreversible line under the lead (RP4), never in the foot, where `Select` and Review would squeeze it.
            if card.id == .trash {
                HStack(spacing: Theme.Space.s2) {
                    LookStateIcon(severity: .warning)
                    Text("Cannot be undone").font(.scaled(.label, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// The orange mark, one line and `Allow access…` (RM2), in the quiet style.
    private func unreadLine(_ unread: Unread) -> some View {
        HStack(spacing: Theme.Space.s2) {
            LookStateIcon(severity: .warning)
            Text(unread.line).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(unread.help)
                .layoutPriority(-1)
            if let allowAccess {
                LookButton(title: CleanFailureGroup.Action.allowAccess.title, height: Theme.LookSize.smallControl, action: allowAccess).fixedSize()
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func formView(_ tone: Theme.Look.BoardTone) -> some View {
        switch form {
        case .ranked(let tail): ranked(tone, tail: tail)
        case .files(let files): fileRows(files)
        }
    }

    /// Ranked rows (D10): the largest groups, a prune's row always among them (D12), the rest as `N more` (Caches) or a line (Developer).
    private var shownGroups: (rows: [SmartCleanBoardCard.GroupRow], rest: [SmartCleanBoardCard.GroupRow]) {
        let groups = card.groups
        guard groups.count > rows else { return (groups, []) }
        if case .ranked(.more) = form {
            let shown = Array(groups.prefix(rows - 1))
            return (shown, Array(groups.dropFirst(rows - 1)))
        }
        var shown = Array(groups.prefix(rows))
        for prune in groups where prune.pruneBytes > 0 && !shown.contains(prune) { shown = Array(shown.prefix(rows - 1)) + [prune] }
        return (shown, groups.filter { !shown.contains($0) })
    }

    private func ranked(_ tone: Theme.Look.BoardTone, tail: Tail) -> some View {
        let (shown, rest) = shownGroups
        let top = Double(max(1, card.groups.map { $0.bytes + $0.pruneBytes }.max() ?? 1))
        return VStack(alignment: .leading, spacing: Theme.Space.s1) {
            ForEach(shown, id: \.id) { group in
                rankRow(group.name, value: group.bytes == 0 && group.pruneBytes > 0 ? "up to \(CleanCopy.bytes(group.pruneBytes))"
                            : CleanCopy.bytes(group.bytes), share: Double(group.bytes + group.pruneBytes) / top, tone: tone, help: group.name)
            }
            if tail == .more, !rest.isEmpty {
                let names = rest.map(\.name).joined(separator: "\n")
                rankRow("\(rest.count) more", value: CleanCopy.bytes(rest.reduce(0) { $0 + $1.bytes }), share: nil, tone: tone, help: names)
            }
        }
    }

    private func rankRow(_ name: String, value: String, share: Double?, tone: Theme.Look.BoardTone, help: String) -> some View {
        HStack(spacing: wide ? Theme.Space.s4 : Theme.Space.s3) {
            Text(name).font(.scaled(.label)).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: wide && bars ? Layout.nameColumn : .infinity, alignment: .leading)
                .help(help)
            if bars {
                Group {
                    if let share { LookBar(share: share, color: tone.bar) } else { Color.clear.frame(height: 0) }
                }
                .frame(maxWidth: wide ? .infinity : Layout.barColumn)
            }
            Text(value).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).numerals().lineLimit(1).fixedSize()
                // Without bars the size takes only its own width, so the name keeps every other point (D17 narrow cards).
                .frame(width: bars ? Layout.sizeColumn : nil, alignment: .trailing)
        }
        .frame(height: Layout.rankRow)
        .accessibilityElement(children: .combine)
    }

    private func fileRows(_ files: [LookBoardFileRow]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            ForEach(files.prefix(rows)) { file in
                HStack(spacing: Theme.Space.s2) {
                    LookSmartCleanBoardIcon(icon: file.icon)
                    Text(file.name).font(.scaled(.label)).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading).help(file.name)
                    Text(file.size).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).numerals().lineLimit(1).fixedSize()
                }
                .frame(height: Layout.fileRow)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The foot: Developer data's other groups (not in a narrow card), then `Select` and Review (D17, SL5).
    private var foot: some View {
        HStack(spacing: Theme.Space.s2) {
            if case .ranked(.line) = form, !shownGroups.rest.isEmpty, !narrow {
                let names = shownGroups.rest.map(\.name).joined(separator: " · ")
                Text(names).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(names)
                    .padding(.trailing, Theme.Space.s1)
            }
            Spacer(minLength: 0)
            LookSmartCleanBoardSelect(mark: card.mark, tone: Self.tone(card.id), name: card.name, enabled: selectEnabled, help: lockReason,
                                      action: toggle)
            LookButton(title: "Review", height: Theme.LookSize.smallControl, action: review).fixedSize()
                .disabled(!reviewEnabled).help(lockReason ?? "")
        }
    }
}

/// `Select` / `Selected` (D17): the card's first action, on the card and in its Review panel's foot. Not picked: a raised neutral face
/// with a ring; picked: filled in the card's tone with a dark disc holding a check, a dash when partly picked. One width in every state,
/// so a click never moves Review. A click on a partly picked card picks it whole (R5).
struct LookSmartCleanBoardSelect: View {
    let mark: SmartCleanCard.Mark
    let tone: Theme.Look.BoardTone
    let name: String
    var enabled = true
    var help: String?
    let action: () -> Void
    @State private var focusLit = false

    var body: some View {
        let picked = mark != .off
        LookButtonFace(fill: picked ? tone.mark : Theme.Look.boardSelectFace, ink: picked ? Theme.Look.page : Theme.Look.ink, lively: true,
                       lit: focusLit, enabled: enabled, height: Theme.LookSize.smallControl, width: LookSmartCleanBoardLayout.select,
                       font: .label) {
            HStack(spacing: Theme.Space.s1) {
                if picked {
                    Image(systemName: mark == .mixed ? "minus" : "checkmark").font(.icon(.micro, .title)).foregroundStyle(tone.mark)
                        .frame(width: LookSmartCleanBoardLayout.selectDisc, height: LookSmartCleanBoardLayout.selectDisc)
                        .background(Theme.Look.page, in: Circle())
                } else {
                    Circle().strokeBorder(Theme.Look.ink2, lineWidth: LookSmartCleanBoardLayout.outline)
                        .frame(width: LookSmartCleanBoardLayout.selectRing, height: LookSmartCleanBoardLayout.selectRing)
                }
                Text(picked ? "Selected" : "Select").fontWeight(TypeScale.weight(.title))
            }
            .lineLimit(1)
        }
        // Not picked: the card's tone as the button's border, so `Select` reads as the first action beside the quiet Review.
        .overlay {
            if !picked {
                Capsule()
                    .strokeBorder(tone.mark, lineWidth: LookSmartCleanBoardLayout.outline)
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
            }
        }
        .modifier(LookActivation<Int>(enabled: enabled, cornerRadius: Theme.Radius.controlFace, keepsPanel: true, offIsButton: true,
                                      filledFace: picked, focusLit: $focusLit, action: action))
        .help(help ?? (mark == .on ? "Selected: click to unselect \(name)" : mark == .mixed ? "Partly selected: click to select all of \(name)"
                       : "Click to select \(name)"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Select \(name)")
        .accessibilityValue(mark == .on ? "selected" : mark == .mixed ? "partly selected" : "not selected")
        .accessibilityAddTraits(.isToggle)
    }
}

/// A file row's icon: the system's icon for its kind, or the item's own Finder icon.
private struct LookSmartCleanBoardIcon: View {
    let icon: LookBoardFileRow.Icon

    var body: some View {
        switch icon {
        case .folder(let name): LookItemIcon(name: name, directory: true, size: LookSmartCleanBoardLayout.fileIcon)
        case .file(let name): LookItemIcon(name: name, directory: false, size: LookSmartCleanBoardLayout.fileIcon)
        case .path(let path):
            ItemIcon(source: .file(path), size: CGSize(width: LookSmartCleanBoardLayout.fileIcon, height: LookSmartCleanBoardLayout.fileIcon))
        }
    }
}

// MARK: Actions

/// The toolbar's actions (D15): at the toolbar's control height, `Review Selected…` quiet, Clean filled and lively with the broom, as
/// the page drew its toolbar Clean before the board (`LookToolbarPrimaryButton`).
struct LookSmartCleanBoardAction: View {
    let title: String
    let filled: Bool
    var broom = false
    var enabled = true
    var help: String?
    let action: () -> Void
    @State private var focusLit = false

    var body: some View {
        LookButtonFace(filled: filled, lively: true, lit: focusLit, enabled: enabled, height: LookToolbarLayout.control, font: .label) {
            HStack(spacing: Theme.Space.s1) {
                if broom { BroomGlyph(icon: .small, weight: TypeScale.weight(.value)) }
                Text(title).numerals()
            }
            .lineLimit(1)
        }
        .fixedSize()
        .modifier(LookActivation<Int>(enabled: enabled, cornerRadius: Theme.Radius.controlFace, offIsButton: true, filledFace: filled,
                                      focusLit: filled ? $focusLit : nil, action: action))
        .help(help ?? "")
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityHint(help ?? "").accessibilityAddTraits(.isButton)
    }
}

/// While a clean runs, the toolbar's actions are one progress (`X of Y`, the meter's level, SR-13) and Stop (SR-1).
struct LookSmartCleanBoardRun: View {
    let plan: SmartCleanRefreshRunPlan?
    let meter: () -> CleanRunMeter?
    let stop: () -> Void
    @Environment(\.windowVisible) private var windowVisible

    var body: some View {
        TimelineView(LookSmartCleanRunSchedule(running: windowVisible)) { context in
            let run = plan.flatMap { plan in meter().map { SmartCleanRefreshRun(meter: $0, plan: plan, at: context.date) } }
            HStack(spacing: Theme.Space.s2) {
                let words = run.map { "\($0.processedText) \($0.ofTotal)" } ?? LookSmartCleanStatus.cleaning
                ZStack {
                    GeometryReader { proxy in
                        Rectangle().fill(Theme.Look.BoardTone.runFill).frame(width: proxy.size.width * (run?.level ?? 0))
                    }
                    Text(words).font(.scaled(.label, .title)).numerals().lineLimit(1)
                }
                .frame(width: LookSmartCleanBoardLayout.runWidth, height: LookToolbarLayout.control)
                .lookSurface(.control(.quiet), in: Capsule())
                .clipShape(Capsule())
                .accessibilityElement(children: .ignore).accessibilityLabel(words)
                .accessibilityValue(run.map { "\($0.percent)%" } ?? "")
                LookSmartCleanBoardAction(title: LookSmartCleanPage<EmptyView>.stop, filled: false, action: stop)
            }
        }
    }
}
