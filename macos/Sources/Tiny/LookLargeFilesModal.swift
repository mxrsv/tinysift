import SwiftUI
import TinyEngine

// The Large Files details modal (RM3, RM4, RM7; mock `~/scratch/tiny-cli/review-modal/mock.html`, Large
// Files axes): a row's `›` or Return opens it over the page, in the Review modal's shell (`LookReviewModalCard`, 360 pt). The header is the
// file's own icon, its name (the one semibold text) and kind; the body the size figure with its Modified age, the facts, what the file
// is and what removing it does, and for group 5 the app that is running; the foot two icon buttons (Quick Look, Reveal in Finder) and
// `Move to Trash…` for that one file, or `Open in <app>` for group 5. There is no preview box and no `Pick`: a row click picks.
// Every sentence, action and rule is `LargeFilesDetails`'s; the text sits one step below the page, every weight regular but the title.
//
// Public API
//   LookLargeFilesModal(details:busy:moveBlocked:close:quickLook:reveal:moveToTrash:openOwner:)   the card, hosted by `lookReviewModal`

struct LookLargeFilesModal: View {
    let details: LargeFilesDetails
    /// A move, undo or scan holds core's one operation: Move to Trash… waits.
    let busy: Bool
    /// Why no move can start now (another scan or write holds the action guard); the bar's rule, so the button never does nothing.
    var moveBlocked: String? = nil
    let close: () -> Void
    let quickLook: () -> Void
    let reveal: () -> Void
    let moveToTrash: () -> Void
    /// Group 5's main action: opens the app that owns the item.
    var openOwner: () -> Void = {}

    private var file: FfiLargeFile { details.file }

    var body: some View {
        LookReviewModalCard(title: file.title, width: LookReviewModalLayout.largeFilesWidth, subtitle: details.kind,
                            spoken: "\(file.title), details", refocusKey: AnyHashable(file.id), onClose: close) {
            ItemIcon(source: markSource, size: CGSize(width: Theme.LookSize.modalIcon, height: Theme.LookSize.modalIcon)).accessibilityHidden(true)
        } trailing: {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                lead
                VStack(alignment: .leading, spacing: Theme.Space.s1) { facts }
                    .padding(.vertical, Theme.Space.s2)
                    .overlay(alignment: .bottom) { LookHairline() }
                    .padding(.bottom, Theme.Space.s2)
                paragraph("What it is", details.whatItIs)
                paragraph("If you remove it", details.ifRemoved)
                if file.isElsewhere, file.appRunning, let app = file.appName {
                    Text(verbatim: "\(app) is running").font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                }
            }
            .padding(.top, Theme.Space.s1)
        } footer: {
            actions
        }
    }

    // MARK: Header icon

    /// An installer shows the app it installs; another file shows the system's icon (LV-L7, mock `lgSys`). A file that frees nothing
    /// is not the app's: its own icon, not the app that holds its twin.
    private var markSource: ItemIconSource {
        file.freesNothing ? .file(file.path) : .app(URL(fileURLWithPath: file.matchedAppPath ?? file.path))
    }

    // MARK: Figure and facts (mock `.facts`, `.kv`)

    private var lead: some View {
        HStack(alignment: .lastTextBaseline) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                if !details.figureLead.isEmpty {
                    Text(verbatim: details.figureLead).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3)
                }
                Text(verbatim: details.figureNumber).font(.scaled(.heading, .text)).numerals().foregroundStyle(Theme.Look.ink)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: details.figureUnit).foregroundStyle(Theme.Look.ink2)
                    if !details.figureTrail.isEmpty { Text(verbatim: details.figureTrail).foregroundStyle(Theme.Look.ink3) }
                }
                .font(.scaled(.caption, .text))
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let age = details.age {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: LargeFilesDetails.ageLabel).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3)
                    Text(verbatim: age).font(.scaled(.body, .text)).foregroundStyle(Theme.Look.ink)
                }
                .lineLimit(1)
            }
        }
        .padding(.bottom, Theme.Space.s2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frees \(details.figure.spoken)\(details.age.map { ", modified \($0)" } ?? "")")
    }

    @ViewBuilder private var facts: some View {
        if let goes = details.goes, let stays = details.stays {
            // CP1: both files side by side, the one that goes and the one that stays, with their lengths.
            fact("Goes") { mono(goes).help(file.path) }
            fact("Stays") { mono(stays).help(file.keeperPath ?? "") }
        } else {
            fact("File") { mono(details.fileName).help(file.path) }
        }
        if let onDisk = details.onDisk {
            fact("On disk") { Text(verbatim: onDisk).lineLimit(2) }
        }
        if let from = details.from {
            fact("From") { Text(verbatim: from).lineLimit(1).truncationMode(.middle).help(from) }
        }
        fact("Where") { Text(verbatim: details.folder).lineLimit(1).truncationMode(.head).help(details.folder) }
    }

    private func fact<Value: View>(_ label: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Text(label).foregroundStyle(Theme.Look.ink3).frame(width: Theme.LookSize.modalFactLabel, alignment: .leading)
            value().foregroundStyle(Theme.Look.ink).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .font(.scaled(.body, .text))
    }

    private func mono(_ text: String) -> some View {
        Text(verbatim: text).font(.scaled(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
    }

    private func paragraph(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            Text(title).foregroundStyle(Theme.Look.ink).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .font(.scaled(.body, .text))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, Theme.Space.s2)
    }

    // MARK: Foot (mock `.mf`)

    private var actions: some View {
        HStack(spacing: Theme.Space.s2) {
            LookIconButton(symbol: "eye", label: "Quick Look \(file.title)", boxed: true, height: Theme.LookSize.modalControl, action: quickLook)
                .help("Quick Look")
            LookIconButton(symbol: "folder", label: "Reveal \(file.title) in Finder", boxed: true, height: Theme.LookSize.modalControl, action: reveal)
                .help("Reveal in Finder")
            Spacer(minLength: Theme.Space.s2)
            if file.isElsewhere {
                // OW1, FN1: nothing here moves it; the app that owns it (or holds its twin) does.
                if let title = details.openTitle {
                    LookButton(title: title, leading: LookLargeFilesCopy.openSymbol, height: Theme.LookSize.modalControl, font: .body, action: openOwner)
                        .accessibilityLabel("\(title) for \(file.title)")
                }
            } else {
                LookButton(title: "Move to Trash…", leading: "trash", height: Theme.LookSize.modalControl, font: .body, action: moveToTrash)
                    .disabled(busy || moveBlocked != nil).help(moveBlocked ?? "")
                    .accessibilityLabel("Move \(file.title) to the Trash")
            }
        }
    }
}
