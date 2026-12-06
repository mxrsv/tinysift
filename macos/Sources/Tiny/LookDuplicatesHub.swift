import SwiftUI

// Duplicates with no list (mock `hub`): the 140 pt ring centred in the page, as Large Files' hub. Before a scan the ring is in the
// page's olive with its symbol and `Find Duplicates`, the page's one filled button; while one runs a stretch of the olive turns over a
// neutral ring, the stage is the title and its three figures (Checked, Candidates, Read) sit over Stop; an empty result is a neutral ring
// with the state's check, a sentence naming what was checked and what could not be read, and Scan Again; a failure says why.
// The block is one fixed height laid out from its top, so the ring and the title keep their place in every state.
//
// Public API
//   LookDuplicatesHub(page:folder:)   the page's body while it shows no list

struct LookDuplicatesHub: View {
    let page: DuplicatesState
    /// The folder a folder's scan lists (`~/Projects`); nil on the whole home.
    let folder: String?
    /// Find Duplicates is under the pointer: the hero's glow brightens.
    @State private var hovering = false

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            ring.padding(.bottom, Theme.Space.s1)
            Text(title).font(.scaled(LookScanHeroLayout.titleStep, .title)).lineLimit(1).accessibilityAddTraits(.isHeader)
            ForEach(sentences, id: \.self) { sentence in
                Text(sentence).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2)
                    .lineLimit(LookLargeFilesHub.sentenceLines).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
                    .help(sentence)
            }
            if page.isScanning { figures }
            actions
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(height: LookScanHeroLayout.blockHeight, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if page.isScanning {
                LookShortcutButton(title: DuplicatesCopy.stop, key: .cancelAction) { page.cancel() }
            }
        }
    }

    // MARK: The ring

    @ViewBuilder private var ring: some View {
        let spoken = AppState.Screen.duplicates.title
        let symbol = AppState.Screen.duplicates.icon
        switch page.phase {
        case .notScanned:
            LookRingHub(phase: .idle, spoken: spoken, hero: .duplicates(scanning: false), lit: hovering, symbol: symbol)
        case .scanning:
            LookRingHub(phase: .counting, spoken: spoken, value: DuplicatesCopy.stageTitle(page.progress.stage), hero: .duplicates(scanning: true),
                        symbol: symbol)
        case .failed:
            LookRingHub(phase: .flagged(.warning), spoken: spoken, symbol: "exclamationmark.triangle.fill")
        default:
            // A finished state never takes the page's tone: a neutral ring around the state's check (mock `ring('empty')`).
            LookRingHub(phase: .idle, spoken: spoken, value: DuplicatesCopy.noneFound) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.Look.ok)
            }
        }
    }

    // MARK: Words

    private var title: String {
        switch page.phase {
        case .notScanned: DuplicatesCopy.findTitle
        case .scanning: DuplicatesCopy.stageTitle(page.progress.stage)
        case .failed(let message): message == DuplicatesCopy.busyMessage ? DuplicatesCopy.busyTitle : DuplicatesCopy.failedTitle
        default: blocked ? DuplicatesCopy.emptyBlockedTitle : DuplicatesCopy.emptyTitle
        }
    }

    private var blocked: Bool { !page.unreadableFolders.isEmpty || !page.unreadFiles.isEmpty }

    private var sentences: [String] {
        switch page.phase {
        case .notScanned: [folder == nil ? DuplicatesCopy.findLine : DuplicatesCopy.folderLine, DuplicatesCopy.neverLine]
        case .scanning: []
        case .failed(let message): [message == DuplicatesCopy.busyMessage ? DuplicatesCopy.busyLine : message]
        default:
            [DuplicatesCopy.emptyLine(checked: page.filesChecked, folder: page.root, unreadFolders: page.unreadableFolders.count,
                                      unreadFiles: page.unreadFiles.count, shared: page.sharedGroups)]
        }
    }

    /// Checked, Candidates and Read (R10): each figure keeps its room before core's first count, so nothing moves when it comes.
    private var figures: some View {
        let progress = page.progress
        return HStack(spacing: Theme.Space.s6) {
            LookHubFigure(figure: ScanHeroFigure(value: DuplicatesCopy.count(progress.checked), label: DuplicatesCopy.checked))
            LookHubFigure(figure: ScanHeroFigure(value: DuplicatesCopy.count(progress.candidates), label: DuplicatesCopy.candidates,
                                                 shown: progress.stage != .listing))
            LookHubFigure(figure: ScanHeroFigure(value: DuplicatesCopy.read(progress.read, of: max(progress.toRead, 1)), label: DuplicatesCopy.read,
                                                 shown: progress.stage == .reading))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DuplicatesCopy.checked) \(DuplicatesCopy.count(progress.checked))")
    }

    // MARK: Actions

    @ViewBuilder private var actions: some View {
        let held = page.scanBlocked ? page.scanElsewhere() ?? DuplicatesCopy.busyTitle : nil
        switch page.phase {
        case .notScanned:
            // The page's one forward button, near-white as the hero's (mock `.fwd`; DESIGN.md "Primary is neutral").
            LookButtonFace(filled: true, fill: Theme.accentFill, pressedFill: Theme.forwardPressed, ink: Theme.accentInk, lively: true, enabled: held == nil, height: LookButtonFace<EmptyView>.forwardHeight, font: .heading) {
                HStack(spacing: Theme.Space.s2) {
                    Image(systemName: "magnifyingglass").font(.icon(.small, .value))
                    Text(DuplicatesCopy.findTitle)
                }
                .lineLimit(1)
            }
            .modifier(LookActivation<Int>(enabled: held == nil, cornerRadius: Theme.Radius.controlFace, offIsButton: true, filledFace: true) {
                page.scan()
            })
            .help(held ?? "")
            .accessibilityElement(children: .ignore).accessibilityLabel(DuplicatesCopy.findTitle).accessibilityHint(held ?? "")
            .onHover { hovering = $0 }
        case .scanning:
            LookButton(title: DuplicatesCopy.stop, leading: "stop.fill") { page.cancel() }
        default:
            // Review Permissions stays in the toolbar, beside the pill that says what could not be read.
            LookButton(title: DuplicatesCopy.scanAgainHub, leading: "arrow.clockwise") { page.scan() }
                .disabled(held != nil).help(held ?? "")
        }
    }
}
