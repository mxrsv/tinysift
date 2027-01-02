import AppKit
import SwiftUI

/// What `ConfirmDialogPanel` shows: over a host, the card centred on the scrim; alone, the card with room for its shadow.
struct ConfirmDialogScene: View {
    private static let standaloneMargin: CGFloat = 32
    let copy: ConfirmationCopy
    let covers: Bool
    let respond: @MainActor (ConfirmResponse) -> Void

    var body: some View {
        if covers {
            ZStack {
                Theme.scrim.accessibilityHidden(true)
                ConfirmDialogCard(copy: copy, respond: respond)
            }
        } else {
            ConfirmDialogCard(copy: copy, respond: respond).padding(Self.standaloneMargin)
        }
    }
}

/// The confirmation card: the app icon, a short title, a line or two of consequence, then Cancel and the action side by
/// side (`DialogButtonRow`). Cancel is quiet; the action carries the colour, red when it cannot be undone.
struct ConfirmDialogCard: View {
    static let width: CGFloat = 280
    /// With rows: a path, its size and what warns about it fit on their lines.
    static let rowsWidth: CGFloat = 460
    /// The most rows drawn at full height; a longer list scrolls in a frame that high.
    static let rowsShown = 5
    static let rowsHeight: CGFloat = 260
    /// Over the boxes of `sections`, or over the open apps' list, there is room for less.
    static let rowsShownOverSections = 2
    static let rowsHeightOverSections: CGFloat = 140
    static let openTrash = "Open Trash in Finder"
    /// A listed path's file icon (Duplicates' keepers, mock `fi(…, 16)`).
    static let pathIcon: CGFloat = 16
    private let offered: ConfirmationCopy
    private let respond: @MainActor (ConfirmResponse) -> Void
    @State private var isTicked: Bool
    /// Show or Hide, once one was pressed (`copy.appsOpen` until then).
    @State private var showsApps: Bool?

    init(copy: ConfirmationCopy, respond: @escaping @MainActor (ConfirmResponse) -> Void) {
        offered = copy
        self.respond = respond
        _isTicked = State(initialValue: copy.tick?.startsOn == true)
    }

    /// The words on screen: the ticked ones once the box is.
    private var copy: ConfirmationCopy { isTicked ? offered.ticked : offered }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.dialog)
        VStack(spacing: 0) {
            // The boxes, or two lists, need the room at the window's minimum height.
            if copy.sections.isEmpty && !isCrowded {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
            }
            Text(copy.title).font(.scaled(.lead, .title, today: .bold, lookV2: false)).padding(.top, copy.sections.isEmpty && !isCrowded ? Theme.Space.s3 : 0)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(copy.message).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).padding(.top, Theme.Space.s1)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = copy.detail {
                let field = RoundedRectangle(cornerRadius: Theme.Radius.control)
                Text(detail).font(.scaled(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled).help(detail)
                    .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 28)
                    .background(Theme.Soft.field, in: field).overlay(field.strokeBorder(Theme.Hairline.border))
                    .padding(.top, Theme.Space.s3)
            }
            if !copy.paths.isEmpty {
                // Duplicates' keepers (R8): each with its file's icon, cut in the middle, whole in its tooltip.
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    ForEach(copy.paths, id: \.self) { path in
                        HStack(spacing: Theme.Space.s2) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
                                .frame(width: Self.pathIcon, height: Self.pathIcon).accessibilityHidden(true)
                            Text(FolderScopePath.display(path)).font(.scaled(.caption)).lineLimit(1).truncationMode(.middle).mayCutOff().help(path)
                        }
                    }
                    if let more = copy.pathsMore {
                        Text(more).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).padding(.leading, Self.pathIcon + Theme.Space.s2)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Theme.Space.s3)
            }
            if let added = copy.added {
                Label(added, systemImage: "checkmark").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.cleanable).numerals()
                    .fixedSize(horizontal: false, vertical: true).padding(.top, Theme.Space.s3)
            }
            if let terms = copy.terms { termList(terms).padding(.top, Theme.Space.s3) }
            if let tick = offered.tick { tickRow(tick).padding(.top, Theme.Space.s3) }
            if !copy.rows.isEmpty { rows.padding(.top, Theme.Space.s3) }
            if !copy.sections.isEmpty { VStack(spacing: Theme.Space.s2) { ForEach(copy.sections, content: sectionBox) }.padding(.top, Theme.Space.s3) }
            if let warning = copy.warning {
                Text(warning).font(.scaled(.caption)).foregroundStyle(Theme.warning.text).padding(.top, Theme.Space.s3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = copy.note {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).padding(.top, Theme.Space.s2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Last: the lines above speak of what goes, and these apps stay.
            if !copy.apps.isEmpty { apps.padding(.top, Theme.Space.s3) }
            if let note = copy.appsNote {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.warning.text).padding(.top, Theme.Space.s2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let folder = copy.trashFolder {
                Button(Self.openTrash) {
                    respond(.cancel)
                    Finder.open(folder: folder)
                }
                .buttonStyle(DialogButtonStyle(tone: .quiet)).help("Cancel, and open the Trash to take an item out first")
                .padding(.top, Theme.Space.s4)
            }
            DialogButtonRow(spacing: Theme.Space.s2) {
                Button(copy.cancelLabel) { respond(.cancel) }.buttonStyle(DialogButtonStyle(tone: .quiet))
                Button(copy.confirmLabel) { respond(isTicked ? .confirmTicked : .confirm) }
                    .buttonStyle(DialogButtonStyle(tone: copy.isDestructive ? .destructive : .primary))
            }
            .padding(.top, copy.trashFolder == nil ? Theme.Space.s4 : Theme.Space.s2)
        }
        .multilineTextAlignment(.center)
        .padding(Theme.Space.s5)
        .frame(width: copy.rows.isEmpty && copy.sections.isEmpty && copy.apps.isEmpty && offered.tick == nil && copy.terms == nil ? Self.width : Self.rowsWidth)
        // Out of look v2's scope (spec section 7): its controls stay glass on Liquid Glass.
        .environment(\.lookGlassControls, true)
        .lookSurface(.floating(.deep), in: shape)
        .lookCastShadow(radius: 24, y: 12)
        .accessibilityElement(children: .contain).accessibilityLabel(copy.title).accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { respond(.cancel) }
    }

    static let appIcon: CGFloat = 24
    /// The most apps drawn at full height. A longer list scrolls in a frame that cuts its sixth row, so that it is seen to go on.
    static let appsShown = 6
    static let appsHeight: CGFloat = 238
    /// Under `rows` the card has room for two apps and the cut third.
    static let appsUnderRows = 2
    static let appsUnderRowsHeight: CGFloat = 108

    private var appsAreShown: Bool { showsApps ?? copy.appsOpen }
    /// What goes and the open apps are both listed.
    private var isCrowded: Bool { !copy.rows.isEmpty && !copy.apps.isEmpty && appsAreShown }

    /// One quiet line for the open apps the action leaves alone; its Show lists them, a long list scrolling, without a bar.
    private var apps: some View {
        VStack(alignment: .leading, spacing: 0) {
            appsRule
            HStack(spacing: Theme.Space.s3) {
                Text(verbatim: copy.appsLine ?? "").font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).numerals()
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.s2)
                let spoken = appsAreShown ? "Hide the open apps" : "Show the open apps"
                rowButton(appsAreShown ? "Hide" : "Show") { showsApps = !appsAreShown }.help(spoken).accessibilityLabel(spoken)
            }
            .padding(.vertical, Theme.Space.s2)
            appsRule
            if appsAreShown {
                #if TINY_LOGIC_CHECKS
                appList
                #else
                if copy.apps.count > (copy.rows.isEmpty ? Self.appsShown : Self.appsUnderRows) {
                    // With a mouse connected a scroll bar would take its width from the rows and move their buttons out of line with Hide.
                    appList.lookTableScroll(rows: copy.apps.count, indicators: .never)
                        .frame(height: copy.rows.isEmpty ? Self.appsHeight : Self.appsUnderRowsHeight)
                } else {
                    appList
                }
                #endif
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var appsRule: some View { Rectangle().fill(Theme.Hairline.border).frame(height: 1).accessibilityHidden(true) }

    private var appList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(copy.apps) { app in
                appLine(app)
                appsRule
            }
        }
    }

    private func appLine(_ app: ConfirmationCopy.App) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Group {
                if let icon = app.icon {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: icon)).resizable()
                } else {
                    Image(systemName: "terminal").font(.icon(.medium)).foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(width: Self.appIcon, height: Self.appIcon).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: app.name).font(.scaled(.caption, .value)).foregroundStyle(Theme.text)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().help(app.name)
                Text(verbatim: app.caption).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                    .lineLimit(1).truncationMode(.tail).mayCutOff().help(app.caption)
            }
            Spacer(minLength: Theme.Space.s2)
            if let size = app.size {
                Text(verbatim: size).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).numerals().lineLimit(1).fixedSize()
            }
            if !app.button.isEmpty {
                rowButton(app.button) { respond(.closeApp(app.id, unticked: offered.tick != nil && !isTicked)) }.help(app.spoken).accessibilityLabel(app.spoken)
            }
        }
        .padding(.vertical, Theme.Space.s2)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func rowButton(_ title: String, action: @escaping () -> Void) -> some View {
        // The native checks compile this file without the board's controls.
        #if TINY_LOGIC_CHECKS
        Button(title, action: action).buttonStyle(.handPlain)
        #else
        BoardRowButton(title: title, action: action)
        #endif
    }

    /// `Clean for me`'s two lists. The mark says which list a line is in, so VoiceOver hears it from the list's own heading.
    private func termList(_ terms: ConfirmationCopy.Terms) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            ForEach(terms.goes, id: \.self) { termLine($0, symbol: "checkmark") }
            Text(terms.staysTitle).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).padding(.top, Theme.Space.s2)
            ForEach(terms.stays, id: \.self) { termLine($0, symbol: "xmark") }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func termLine(_ text: String, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Image(systemName: symbol).font(.icon(.small)).foregroundStyle(Theme.textSecondary).frame(width: Self.pathIcon).accessibilityHidden(true)
            Text(text).font(.scaled(.caption)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The box and its two lines, one target. The card keeps its width as it is ticked, so the box stays under the pointer.
    private func tickRow(_ tick: ConfirmationCopy.Tick) -> some View {
        let field = RoundedRectangle(cornerRadius: Theme.Radius.control)
        return Button { isTicked.toggle() } label: {
            HStack(alignment: .top, spacing: Theme.Space.s2) {
                tickBox
                VStack(alignment: .leading, spacing: 0) {
                    Text(tick.label).font(.scaled(.caption, .value)).foregroundStyle(Theme.text)
                    Text(tick.note).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(Theme.Space.s3)
            .contentShape(field)
        }
        .buttonStyle(.handPlain)
        .background(Theme.Soft.field, in: field).overlay(field.strokeBorder(Theme.Hairline.border))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tick.label).accessibilityHint(tick.note)
        .accessibilityValue(isTicked ? "ticked" : "not ticked")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isTicked.toggle() }
    }

    @ViewBuilder private var tickBox: some View {
        // The native checks compile this file without the screens' blocks.
        #if TINY_LOGIC_CHECKS
        Image(systemName: isTicked ? "checkmark" : "minus").accessibilityHidden(true)
        #else
        LookTickBox(mark: isTicked ? .on : .off)
        #endif
    }

    @ViewBuilder private var rows: some View {
        let field = RoundedRectangle(cornerRadius: Theme.Radius.control)
        Group {
            // The native checks compile this file without the screens' blocks, the shared scroll among them.
            #if TINY_LOGIC_CHECKS
            rowList
            #else
            let alone = copy.sections.isEmpty && !isCrowded
            if copy.rows.count > (alone ? Self.rowsShown : Self.rowsShownOverSections) {
                rowList.lookTableScroll(rows: copy.rows.count).frame(height: alone ? Self.rowsHeight : Self.rowsHeightOverSections)
            } else {
                rowList
            }
            #endif
        }
        .background(Theme.Soft.field, in: field).overlay(field.strokeBorder(Theme.Hairline.border))
    }

    /// One box: its title and total, the largest items by name, and what the others add up to.
    private func sectionBox(_ section: ConfirmationCopy.Section) -> some View {
        let field = RoundedRectangle(cornerRadius: Theme.Radius.control)
        return VStack(alignment: .leading, spacing: Theme.Space.s1) {
            sectionLine(section.title, section.amount, ink: section.warns ? Theme.warning.text : Theme.text, strong: true)
                .accessibilityAddTraits(.isHeader)
            ForEach(section.shown) { item in
                VStack(alignment: .leading, spacing: 0) {
                    sectionLine(item.name, section.size(of: item), ink: Theme.text).help(item.path)
                    if let caption = item.caption {
                        Text(verbatim: caption).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let rest = section.rest { sectionLine(rest.text, section.restAmount, ink: Theme.textSecondary) }
            if let caution = section.caution {
                Text(verbatim: caution).font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Soft.field, in: field).overlay(field.strokeBorder(Theme.Hairline.border))
    }

    private func sectionLine(_ name: String, _ size: String, ink: Color, strong: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            Text(verbatim: name).font(strong ? .scaled(.caption, .value) : .scaled(.caption)).foregroundStyle(ink)
                .lineLimit(1).truncationMode(.middle).mayCutOff()
            Spacer(minLength: Theme.Space.s2)
            Text(verbatim: size).font(strong ? .scaled(.caption, .value) : .scaled(.caption)).foregroundStyle(strong ? ink : Theme.textSecondary)
                .numerals().lineLimit(1).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private var rowList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(copy.rows) { row in
                if row.id != copy.rows.first?.id { Rectangle().fill(Theme.Hairline.border).frame(height: 1).accessibilityHidden(true) }
                rowLine(row)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, Theme.Space.s3)
    }

    private func rowLine(_ row: ConfirmationCopy.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            if let symbol = row.symbol { Image(systemName: symbol).font(.icon(.small)).foregroundStyle(Theme.textSecondary).accessibilityHidden(true) }
            let lines = row.symbol == nil ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Space.s2))
            lines {
                Text(verbatim: row.title).font(.scaled(.caption, .value)).foregroundStyle(row.warns ? Theme.warning.text : Theme.text)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().help(row.title)
                if let caption = row.caption {
                    Text(verbatim: caption).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                        .lineLimit(1).truncationMode(.middle).mayCutOff().help(caption)
                }
                if let warning = row.warning {
                    Text(verbatim: warning).font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Theme.Space.s2)
            if let path = row.reveal {
                BoardFinderButton(label: CleanHistory.showInTrash) { Finder.reveal(path) }
                    .accessibilityLabel("\(CleanHistory.showInTrash): \(row.title)")
            } else if let trailing = row.trailing {
                Text(verbatim: trailing).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).numerals().lineLimit(1).fixedSize()
            }
        }
        .padding(.vertical, Theme.Space.s2)
        .accessibilityElement(children: row.reveal == nil ? .combine : .contain)
    }
}

/// Cancel then the action. At equal width while both labels fit their half; else the action takes its own width and Cancel the
/// rest, so a figure on the action ("Move to Trash 16,62 GB") is never cut (FU29, FU41); when even that does not fit, the action
/// sits above Cancel, each the whole row.
struct DialogButtonRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = ideal.map(\.height).max() ?? 0
        let width = proposal.width ?? 2 * (ideal.map(\.width).max() ?? 0) + spacing
        return CGSize(width: width, height: Self.stacks(ideal, in: width, spacing: spacing) ? 2 * height + spacing : height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = ideal.map(\.height).max() ?? 0
        let (cancel, action) = (subviews[0], subviews[1])
        if Self.stacks(ideal, in: bounds.width, spacing: spacing) {
            let whole = ProposedViewSize(width: bounds.width, height: height)
            action.place(at: bounds.origin, proposal: whole)
            cancel.place(at: CGPoint(x: bounds.minX, y: bounds.minY + height + spacing), proposal: whole)
            return
        }
        let half = (bounds.width - spacing) / 2
        let actionWidth = max(half, ideal[1].width)
        let cancelWidth = bounds.width - spacing - actionWidth
        cancel.place(at: bounds.origin, proposal: ProposedViewSize(width: cancelWidth, height: height))
        action.place(at: CGPoint(x: bounds.minX + cancelWidth + spacing, y: bounds.minY),
                     proposal: ProposedViewSize(width: actionWidth, height: height))
    }

    /// Side by side needs each label whole: the action at its own width at least, Cancel at its own in what is left.
    static func stacks(_ ideal: [CGSize], in width: CGFloat, spacing: CGFloat) -> Bool {
        guard ideal.count == 2 else { return false }
        return ideal[0].width + spacing + max((width - spacing) / 2, ideal[1].width) > width
    }
}

/// The dialog's buttons: a 32 pt capsule that fills the width its row gives it. `plain` has no fill.
struct DialogButtonStyle: ButtonStyle {
    enum Tone { case quiet, primary, destructive, plain }
    let tone: Tone

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, tone: tone) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let tone: Tone

        var body: some View {
            // The native checks compile this file without the screens' blocks.
            #if TINY_LOGIC_CHECKS
            older
            #else
            LookButtonFace(filled: tone == .primary, fill: tone == .destructive ? Theme.destructiveFill : nil,
                           pressedFill: Theme.destructivePressed, bare: tone == .plain, lively: true, pressed: configuration.isPressed,
                           height: Theme.LookSize.cardFilledButton, fills: true) { configuration.label.lineLimit(1) }
                .handCursor()
            #endif
        }

        private var older: some View {
            let pressed = configuration.isPressed
            let fill: Color = switch tone {
            case .quiet: pressed ? Theme.Track.quietHover : Theme.Soft.quiet
            case .primary: pressed ? Theme.forwardPressed : Theme.forwardFill
            case .destructive: pressed ? Theme.destructivePressed : Theme.destructiveFill
            case .plain: .clear
            }
            let ink: Color = switch tone {
            case .quiet: Theme.text
            case .primary: Theme.forwardInk
            case .destructive: .white
            case .plain: Theme.textSecondary
            }
            return configuration.label.font(.scaled(.body, weight: .semibold)).lineLimit(1)
                .frame(maxWidth: .infinity).frame(height: 32)
                .foregroundStyle(ink).background(fill, in: Capsule()).contentShape(Capsule()).handCursor()
        }
    }
}
