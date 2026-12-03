import SwiftUI
import TinyEngine

/// The Large Files details panel in the new look (WL-U13; ledger DS85, DS88; mock `dir-large-files.js` `panel`): the detail card of
/// Applications and Storage (`LookDetailCard`) with the file's mark, name, kind and a close ×; a 16:9 preview in a sunk well whose
/// click is Quick Look; the figure with its age; the facts; what it is and what removing it does; the actions pinned at the foot.
/// Every sentence, action and rule is `LargeFilesDetailPanel`'s, from `LargeFilesDetails`; only the look differs. Every button is a
/// quiet `LookButton`: the page's one filled button is `Move to Trash…` in the bar under the list (tokens.md rule 6).
struct LookLargeFilesPanel: View {
    let details: LargeFilesDetails
    let picked: Bool
    /// A move, undo or scan holds core's one operation: Move to Trash… waits.
    let busy: Bool
    /// Why no move can start now (another scan or write holds the action guard); the bar's rule, so the button never does nothing.
    var moveBlocked: String? = nil
    let close: () -> Void
    let quickLook: () -> Void
    let reveal: () -> Void
    let togglePick: () -> Void
    let moveToTrash: () -> Void
    /// Group 5's main action: opens the app that owns the item.
    var openOwner: () -> Void = {}
    @FocusState private var focused: Bool

    private var file: FfiLargeFile { details.file }

    var body: some View {
        LookDetailCard {
            head
            preview.padding(.top, Theme.Space.s3)
            lead
            LookFacts { facts }
            LookDetailText(title: "What it is", text: details.whatItIs)
            LookDetailText(title: "If you remove it", text: details.ifRemoved)
        } actions: {
            actions
        }
        .frame(width: StatsDetailPanelLayout.width).frame(maxHeight: .infinity, alignment: .top)
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onChange(of: file.path) { focused = true }
        .onExitCommand(perform: close)
        .detailPanelSurface(close: close)
        .accessibilityElement(children: .contain).accessibilityLabel("\(file.title), details")
    }

    // MARK: Head (mock `lf-ph`)

    private var head: some View {
        HStack(spacing: Theme.Space.s3) {
            ItemIcon(source: markSource, size: CGSize(width: Self.markSide, height: Self.markSide))
                .frame(width: Self.wellSide, height: Self.wellSide)
                .background(Theme.Look.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Look.border))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: file.title).font(.scaled(.groupTitle, .title)).foregroundStyle(Theme.Look.ink)
                    .lineLimit(1).truncationMode(.tail).accessibilityAddTraits(.isHeader)
                Text(verbatim: details.kind).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    .lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LookIconButton(symbol: "xmark", label: "Close details", action: close)
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Preview (mock `lf-pv`, `lf-len`, `lf-ql`)

    /// An installer shows the app it installs; another file shows the system's icon (LV-L7, mock `lgSys`).
    private var installer: Bool { file.group == "installers" }
    private var markSource: ItemIconSource {
        // A file that frees nothing is not the app's: its own icon, not the app that holds its twin.
        file.freesNothing ? .file(file.path) : .app(URL(fileURLWithPath: file.matchedAppPath ?? file.path))
    }
    /// The app's own picture of an item (a VM's screenshot) fills the preview; without one the item's icon stands in, as for an installer.
    private var previewSource: ItemIconSource {
        if file.isElsewhere { return file.previewPath.map { .thumbnail($0) } ?? .file(file.path) }
        if file.isCopy { return file.frameSource }
        if installer { return markSource }
        return .file(file.path)
    }
    private var iconPreview: Bool {
        installer || (file.isElsewhere && file.previewPath == nil) || (!file.isElsewhere && !file.isCopy)
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        return Color.clear.aspectRatio(Self.previewAspect, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background(Theme.Look.sunk, in: shape)
            .overlay {
                ItemIcon(source: previewSource, size: iconPreview ? CGSize(width: Self.previewIcon, height: Self.previewIcon) : Self.previewSize)
                    .clipShape(shape)
            }
            .overlay(shape.strokeBorder(Theme.Look.border))
            .overlay(alignment: .bottomLeading) {
                if file.isCopy, let length = file.lengthText { pill(length).numerals() }
            }
            .overlay(alignment: .bottomTrailing) { pill("Space · Quick Look") }
            .contentShape(shape).handCursor().onTapGesture(perform: quickLook)
            .accessibilityElement(children: .ignore).accessibilityLabel("Preview of \(file.title)")
            .accessibilityHint("Opens Quick Look").accessibilityAddTraits(.isButton)
    }

    /// White on the dark scrim over the preview, whatever it shows: a copy's length, `Space · Quick Look`.
    private func pill(_ text: String) -> some View {
        Text(verbatim: text).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.onFill).lineLimit(1)
            .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1 / 2)
            .background(Theme.scrim, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .padding(Theme.Space.s2)
    }

    // MARK: Figure and facts (mock `lf-lead`, `lf-kvs`)

    private var lead: some View {
        HStack(alignment: .lastTextBaseline) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                if !details.figureLead.isEmpty {
                    Text(verbatim: details.figureLead).font(.scaled(.lead, .text)).foregroundStyle(Theme.Look.ink3)
                }
                Text(verbatim: details.figureNumber).font(.scaled(.total, .title)).numerals()
                    .tracking(TypeScale.size(.total) * Self.figureTracking).foregroundStyle(Theme.Look.ink)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: details.figureUnit).foregroundStyle(Theme.Look.ink2)
                    if !details.figureTrail.isEmpty { Text(verbatim: details.figureTrail).foregroundStyle(Theme.Look.ink3) }
                }
                .font(.scaled(.lead, .text))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let age = details.age {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: LargeFilesDetails.ageLabel).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    Text(verbatim: age).font(.scaled(.lead, .value)).foregroundStyle(Theme.Look.ink)
                }
                .lineLimit(1)
            }
        }
        .padding(.top, Theme.Space.s4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frees \(details.figure.spoken)\(details.age.map { ", modified \($0)" } ?? "")")
    }

    @ViewBuilder private var facts: some View {
        if let goes = details.goes, let stays = details.stays {
            // CP1: both files side by side, the one that goes and the one that stays, with their lengths.
            LookFact(label: "Goes") { mono(goes).help(file.path) }
            LookFact(label: "Stays") { mono(stays).help(file.keeperPath ?? "") }
        } else {
            LookFact(label: "File") { mono(details.fileName).help(file.path) }
        }
        if let onDisk = details.onDisk {
            LookFact(label: "On disk") { Text(verbatim: onDisk).lineLimit(2) }
        }
        if let from = details.from {
            LookFact(label: "From") { Text(verbatim: from).lineLimit(1).truncationMode(.middle).help(from) }
        }
        LookFact(label: "Where") { Text(verbatim: details.folder).lineLimit(1).truncationMode(.head).help(details.folder) }
    }

    private func mono(_ text: String) -> some View {
        Text(verbatim: text).font(.scaled(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
    }

    // MARK: Actions (mock `dd-acts`, `lf-two`)

    @ViewBuilder private var actions: some View {
        HStack(spacing: Theme.Space.s2) {
            button("Quick Look", symbol: "eye", spoken: "Quick Look \(file.title)", action: quickLook)
            button("Reveal in Finder", symbol: "folder", spoken: "Reveal \(file.title) in Finder", action: reveal)
        }
        if file.isElsewhere {
            // OW1, FN1: nothing here moves it; the app that owns it (or holds its twin) does.
            if let title = details.openTitle {
                button(title, symbol: "arrow.up.right.square", spoken: "\(title) for \(file.title)", action: openOwner)
                // The mock's `elsewhere_run`: the app is open, so removing the item there is one switch away.
                if file.appRunning, let app = file.appName {
                    Text(verbatim: "\(app) is running").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                        .frame(maxWidth: .infinity).lineLimit(1)
                }
            }
        } else {
            HStack(spacing: Theme.Space.s2) {
                button("Move to Trash…", symbol: "trash", spoken: "Move \(file.title) to the Trash", enabled: !busy && moveBlocked == nil, action: moveToTrash)
                    .help(moveBlocked ?? "")
                button(picked ? "Picked" : "Pick", symbol: picked ? "checkmark" : nil, spoken: "\(picked ? "Picked" : "Pick") \(file.title)",
                       enabled: !busy, action: togglePick)
            }
        }
    }

    /// A detail card's quiet action (mock `dd-bt`). VoiceOver reads `spoken`, which names the file, in place of the title.
    private func button(_ title: String, symbol: String?, spoken: String, enabled: Bool = true,
                        action: @escaping () -> Void) -> some View {
        LookButton(title: title, leading: symbol, height: Theme.LookSize.detailAction, fills: true, font: .body, action: action)
            .disabled(!enabled)
            .accessibilityRepresentation { Button(spoken, action: action).disabled(!enabled) }
    }

    // MARK: Sizes (mock px = points)

    private static let wellSide: CGFloat = 32
    private static let markSide: CGFloat = 24
    private static let previewAspect: CGFloat = 16.0 / 9.0
    private static let previewIcon: CGFloat = 84
    /// The preview's width inside the card's padding, at 16:9: a thumbnail is drawn at this size and clipped to the well.
    private static var previewSize: CGSize {
        let width = StatsDetailPanelLayout.width - Theme.Space.s5 * 2
        return CGSize(width: width, height: width / previewAspect)
    }
    /// The mock's `letter-spacing: -.02em` on the figure.
    private static let figureTracking: CGFloat = -0.02
}
