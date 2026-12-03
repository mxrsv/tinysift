import AppKit
import SwiftUI
import TinyEngine

/// Per-path review before the final confirmation: name and size first, details one click away.
/// Unchecking excludes a path; the preview is rebuilt by Rust from candidate IDs, never from paths.
/// Kept paths (the saved rules, Always keep) are managed from here too; `fixture` only seeds the fixture scenes.
struct CleanReviewSheet: View {
    static let defaultSize = CGSize(width: 780, height: 660)
    static let minimumSize = CGSize(width: 640, height: 560)

    let clean: CleanState
    let actions: ActionState
    let fixture: ReviewFixtureContext?
    @Environment(\.reviewHome) private var home
    @State private var expanded: Set<String>
    @State private var revealNote: String?
    @State private var panel: ProtectionPanel
    @FocusState private var focus: ProtectionFocus?

    init(clean: CleanState, actions: ActionState, fixture: ReviewFixtureContext? = nil) {
        self.clean = clean
        self.actions = actions
        self.fixture = fixture
        _expanded = State(initialValue: fixture?.expanded ?? [])
        _panel = State(initialValue: fixture?.panel ?? .none)
    }

    var body: some View {
        sheet.protectionPanels(clean: clean, panel: $panel, focus: $focus)
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            reviewList
            if let note = revealNote {
                Label(note, systemImage: "info.circle").font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            previewSection
            if clean.previewUsesFinder {
                FinderConsentNote(removesForGood: clean.removesForGood, emptiesTrash: clean.previewEmptiesTrash)
            }
            ReviewSheetFooter(moveTitle: moveTitle, symbol: clean.removesForGood ? "sparkles" : "trash",
                              canMove: clean.preview?.items.isEmpty == false && !clean.previewLoading && clean.protection.permitsCleanup,
                              cancel: { clean.closeReview() }, move: confirm)
        }
        .padding(22)
        .frame(minWidth: Self.minimumSize.width, idealWidth: Self.defaultSize.width, maxWidth: .infinity,
               minHeight: Self.minimumSize.height, idealHeight: Self.defaultSize.height, maxHeight: .infinity)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline) {
                Text(clean.removesForGood ? "Review items to clean" : "Review items to move to the Trash")
                    .font(.scaled(.title, weight: .semibold, design: .rounded))
                Spacer()
                KeptPathsButton(clean: clean, focus: $focus) { panel = .rules }
            }
            Text("Uncheck anything you want to keep. Sizes were measured during the scan.")
                .font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
            ProtectionNoticeLine(clean: clean)
            CleanProtectionBanner(clean: clean)
        }
    }

    // MARK: Review list

    @ViewBuilder private var reviewList: some View {
        let sections = CleanReviewPresentation.sections(clean.reviewedCategories, home: home)
        let parents = CleanReviewPresentation.coveringParents(clean.preview)
        let names = Dictionary(sections.flatMap { $0.blocks.flatMap(\.rows) }.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        if sections.isEmpty {
            Text(CleanCopy.nothingToReview).foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.blocks) { block in
                            if let note = CleanCopy.bucketNote(block.bucket) {
                                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                                    .listRowSeparator(.hidden).padding(.top, 6)
                            }
                            ForEach(block.rows) { row in
                                CleanReviewRow(row: row, category: section.category, clean: clean, reveal: reveal,
                                               parent: parents[row.id], parentName: parents[row.id].flatMap { names[$0.candidateId] },
                                               expanded: Binding(get: { expanded.contains(row.id) },
                                                                 set: { if $0 { expanded.insert(row.id) } else { expanded.remove(row.id) } }),
                                               openKeep: { panel = .keep(candidateID: $0) }, openRules: { panel = .rules }, focus: $focus)
                            }
                        }
                    } header: {
                        // Where this category's items go; the rows below do not repeat it.
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                            Text(section.category.label)
                            Text(route(section.category)).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 160)
        }
    }

    @ViewBuilder private var previewSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error = clean.error {
                Label(error.message, systemImage: "exclamationmark.triangle").font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if clean.previewLoading {
                HStack { ProgressView().controlSize(.small); Text("Checking the selection…").foregroundStyle(Theme.textSecondary) }
            } else if let preview = clean.preview {
                let split = clean.selectionSplit
                Text(CleanCopy.previewSummary(preview, uncertainty: split.uncertainty)).font(.scaled(.body, .title, today: .bold, lookV2: false)).monospacedDigit()
                Text(CleanCopy.splitLine(split)).font(.scaled(.caption)).monospacedDigit()
                if split.uncertainty.unreadable && split.uncertainty.upperBound {
                    Text(CleanCopy.combinedSizeExplanation).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                }
                if let expires = clean.previewExpiresAt {
                    Text("This review expires at \(expires.formatted(date: .omitted, time: .shortened)); after that, scan again.")
                        .font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                }
                let blocked = preview.excluded.filter(\.blocksReview).count
                let kept = preview.excluded.filter(\.isProtected).count
                // Each row already says why; the summary only counts.
                if blocked > 0 {
                    Label("\(blocked) \(blocked == 1 ? "folder is" : "folders are") not cleaned: \(blocked == 1 ? "it contains" : "they contain") unselected review items. The rows say why.",
                          systemImage: "exclamationmark.triangle").font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
                }
                if kept > 0 {
                    Label(CleanCopy.protectedExcluded(kept), systemImage: "lock.shield").font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                }
                let merged = preview.excluded.count - blocked - kept
                if merged > 0 {
                    Text(CleanCopy.merged(merged)).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                }
            } else if clean.selection.isEmpty {
                Text(CleanCopy.nothingSelectedInReview).foregroundStyle(Theme.textSecondary)
            } else if !clean.protection.permitsCleanup {
                // Nothing moves until Rust has read the rules; Retry sits in the banner above the list.
                Text(rulesUnreadable ? CleanCopy.moveWaitsForRules : clean.protection.blockedReason ?? CleanCopy.protectionNotLoaded)
                    .foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack {
                    Text(clean.error == nil ? "The selection changed." : "Change the selection to try again.").foregroundStyle(Theme.textSecondary)
                    Button("Update Preview") { clean.requestPreview() }.buttonStyle(.handDefault).disabled(!clean.canUpdatePreview)
                }
            }
        }
        .padding(Theme.Space.s3).frame(maxWidth: .infinity, alignment: .leading)
        .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }

    /// Finder only shows the path; nothing here can reach cleanup. Fixtures record a note instead.
    private func reveal(_ path: String) {
        if let fixture { revealNote = fixture.revealNote(path); return }
        guard (try? FileManager.default.attributesOfItem(atPath: path)) != nil else { revealNote = CleanCopy.revealMissing; return }
        revealNote = nil
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    /// The banner above the list already carries the reason and Retry.
    private var rulesUnreadable: Bool {
        switch clean.protection.status {
        case .unavailable, .failed: return true
        case .notLoaded, .available: return false
        }
    }

    private var moveTitle: String {
        let forGood = clean.removesForGood
        guard let preview = clean.preview else { return forGood ? "Clean…" : "Move to Trash…" }
        return forGood ? "Clean \(CleanCopy.items(preview.items.count))…" : "Move \(CleanCopy.items(preview.items.count)) to Trash…"
    }

    /// From the category's preview items once there are any, so a folder Rust keeps on the Trash route says so.
    private func route(_ category: FfiCleanCategory) -> String {
        let items = clean.preview?.items.filter { $0.categoryId == category.id } ?? []
        if items.contains(where: \.permanent), !items.allSatisfy(\.permanent) { return CleanCopy.mixedRoute }
        let permanent = items.first?.permanent ?? CleanState.isPermanent(category, mode: clean.deleteMode)
        return CleanCopy.route(category, permanent: permanent)
    }

    private func confirm() { clean.presentConfirmation() }
}

extension CleanState {
    /// The last step of a Clean: one confirmation for the current preview, then it runs. Nothing runs without the
    /// confirmation, and a missing window says why instead.
    func presentConfirmation() {
        guard let copy = requestMove(), let previewId = pendingConfirmation else { return }
        showConfirmation(copy, previewId)
    }

    /// The hero's version: a preview that has gone stale is renewed first (`confirmPreview`).
    func presentHeroConfirmation() {
        confirmPreview { self.showConfirmation($0, $1) }
    }

    private func showConfirmation(_ copy: ConfirmationCopy, _ previewId: String) {
        ConfirmDialog.confirmMove(copy, unavailable: { self.confirmationUnavailable(previewId) },
                                  finish: { self.finishConfirmation($0, previewId: previewId) })
    }
}

/// What the fixture windows and `review-*` scenes seed. Production passes none. Fixture paths do not exist,
/// so Finder is never asked to show them.
struct ReviewFixtureContext {
    var expanded: Set<String> = []
    var panel: ProtectionPanel = .none
    /// The result's first tab (`CleanReportView.firstTab`).
    var reportTab: CleanOutcome?
    let revealNote: (String) -> String
}
