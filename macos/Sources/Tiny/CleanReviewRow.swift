import SwiftUI
import TinyEngine

/// One review row: name and size first, everything else one click away. Selection goes through
/// `CleanState`; expanding or sorting never touches it. What a kept path says about the row comes from
/// Rust's projection (`protection.guards`), never from Swift's own path comparison.
struct CleanReviewRow: View {
    let row: ReviewRow
    let category: FfiCleanCategory
    let clean: CleanState
    /// Shows the path in Finder; it can only reveal, never reach cleanup.
    let reveal: (String) -> Void
    /// The selected preview item that moves this one along, and its display name.
    let parent: FfiPreviewItem?
    let parentName: String?
    @Binding var expanded: Bool
    let openKeep: (String) -> Void
    let openRules: () -> Void
    var focus: FocusState<ProtectionFocus?>.Binding
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.reviewHome) private var home

    private var candidate: FfiCleanCandidate { row.candidate }
    private var guards: [FfiProtectionGuard] { clean.protection.guards(for: candidate.id) }
    private var held: Bool { !guards.isEmpty }
    private var selectable: Bool { CleanState.isSelectable(category) }
    /// A saved rule is among the reasons, so Kept paths can release it.
    private var ruleHeld: Bool { guards.contains { if case .kept = $0 { true } else if case .holdsKept = $0 { true } else { false } } }
    private var sizeLabel: String { CleanCopy.reviewSize(row.size) }
    private var sizeSpoken: String { CleanCopy.spokenReviewSize(row.size) }
    /// A simulator runtime: its path is a placeholder, so there is nothing to show in Finder.
    private var runtime: (identifier: String, name: String)? {
        for case let .simulatorRuntime(identifier, _, _) in candidate.evidence { return (identifier, row.name) }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .top, spacing: Theme.Space.s2) {
                Toggle("\(row.name), \(sizeSpoken)", isOn: Binding(
                    get: { !held && (parent != nil || clean.selection.contains(candidate.id)) },
                    set: { _ in clean.toggle(candidate: candidate.id) }))
                    .tickBoxToggleStyle().labelsHidden().handCursor()
                    .disabled(parent != nil || held || !selectable || clean.protection.isWriting)
                    .accessibilityHint(held ? "Held by a kept path, so it cannot be selected. Open the details to see why."
                                       : selectable ? "" : "TinySift only reports this item; it cannot be selected.")
                Button(action: toggleExpanded) {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 16, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.handPlain).foregroundStyle(Theme.textSecondary)
                .accessibilityLabel("Details for \(row.name)").accessibilityValue(expanded ? "expanded" : "collapsed")
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(row.name).font(.scaled(.body, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        if CleanState.isSensitive(candidate) { Pill(text: "PRIVATE", tint: Theme.warning.text, fill: Theme.warning.fill) }
                        // Protection is not a risk: its pills use the brand tint, never the Review tone.
                        ForEach(Array(guards.enumerated()), id: \.offset) { _, reason in Pill(text: CleanCopy.protectionPill(reason)) }
                    }
                    Text(row.parentPath).font(.scaled(.caption, design: .monospaced)).foregroundStyle(Theme.textSecondary)
                        .lineLimit(1).truncationMode(.middle).help(candidate.path)
                    notes
                }
                Spacer(minLength: 8)
                Text(sizeLabel).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(row.size.bucket == .measured ? Theme.text : Theme.textSecondary)
            }
            if expanded {
                details.padding(.leading, 50)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -Theme.Motion.distance / 2)))
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
    }

    private func toggleExpanded() {
        withAnimation(reduceMotion ? Theme.Motion.base : Theme.Motion.quick) { expanded.toggle() }
    }

    // MARK: Always-visible notes

    @ViewBuilder private var notes: some View {
        if let reason = CleanCopy.sensitiveReason(candidate) {
            Label(reason, systemImage: "exclamationmark.triangle").font(.scaled(.caption)).foregroundStyle(Theme.warning.text).lineLimit(2)
        }
        if candidate.risk != .safe {
            Text(CleanCopy.reviewItemNote(rebuilt: [.rebuilt, .buildOutput].contains(CleanState.group(of: category)), ticked: clean.selection.contains(candidate.id)))
                .font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
        }
        ForEach(Array(guards.enumerated()), id: \.offset) { _, reason in
            Label(CleanCopy.protection(reason, home: home, notDone: "Not cleaned"), systemImage: "lock.shield").font(.scaled(.caption))
                .foregroundStyle(CleanCopy.protectionIsPlainFact(reason) ? Theme.textSecondary : Theme.warning.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !held {
            if let parent {
                HStack(spacing: Theme.Space.s2) {
                    Text("Moves with \(parentName ?? URL(fileURLWithPath: parent.path).lastPathComponent).")
                        .font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                    if let target = CleanReviewPresentation.deselectTarget(for: candidate.id, preview: clean.preview, selection: clean.selection) {
                        Button(CleanCopy.deselectParent(parentName ?? "parent")) { deselect(target) }.buttonStyle(.handDefault)
                            .controlSize(.small).help("Keeps this item: deselects the folder that carries it")
                    }
                }
            } else if let excluded = clean.preview?.excluded.first(where: { $0.candidateId == candidate.id && $0.blocksReview }) {
                Text(clean.exclusionText(excluded)).font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
            } else if let excluded = clean.preview?.excluded.first(where: { $0.candidateId == candidate.id }) {
                if case .duplicate = excluded.reason {
                    Text(CleanCopy.exclusion(excluded.reason)).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                } else if excluded.isProtected {
                    // Rust held it back although the last reading did not: the sheet reads the rules again.
                    Label(CleanCopy.exclusion(excluded.reason), systemImage: "lock.shield").font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        if row.sharesPath { Text(CleanCopy.samePath).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary) }
    }

    private func deselect(_ id: String) {
        clean.toggle(candidate: id)
        clean.requestPreview()
    }

    // MARK: Details

    private var details: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if let runtime {
                detail("Runtime") { Text(runtime.identifier).font(.scaled(.caption, design: .monospaced)).textSelection(.enabled) }
            } else {
                detail("Path") { Text(candidate.path).font(.scaled(.caption, design: .monospaced)).textSelection(.enabled) }
            }
            if held {
                detail("Kept paths") {
                    ForEach(Array(guards.enumerated()), id: \.offset) { _, reason in Text(CleanCopy.protection(reason, home: home, notDone: "Not cleaned")) }
                    if ruleHeld {
                        Text(CleanCopy.protectionHowToRelease).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            detail("Why TinySift lists it") {
                Text(category.inclusionReason)
                // A runtime's own fact is already the row's name.
                ForEach(candidate.evidence.compactMap { runtime == nil ? CleanCopy.evidence($0) : nil }, id: \.self) {
                    Text($0).foregroundStyle(Theme.textSecondary)
                }
            }
            detail("If you clean it") {
                let lines = CleanCopy.ifCleaned(category.comesBack, permanent: clean.isPermanent(candidate: candidate.id, in: category))
                Text(lines[0])
                Text(lines[1]).foregroundStyle(Theme.textSecondary)
            }
            if let note = CleanCopy.sizeExplanation(row.size) {
                detail("Size") { Text(note) }
            }
            HStack(spacing: Theme.Space.s2) {
                if runtime == nil {
                    Button { reveal(candidate.path) } label: { Label("Show in Finder", systemImage: "folder") }.buttonStyle(.handDefault)
                        .accessibilityLabel(CleanCopy.revealLabel(row.name))
                }
                keepControl
            }.controlSize(.small)
        }
        .font(.scaled(.caption))
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }

    /// "Always keep…" where Rust offers a scope; otherwise a way to the rules that hold this row.
    @ViewBuilder private var keepControl: some View {
        let protection = clean.protection
        if protection.isKept(candidate.id) {
            Label("Always kept", systemImage: "lock.fill").foregroundStyle(Theme.textSecondary)
        } else if protection.keepScope(for: candidate.id) != nil {
            Button { openKeep(candidate.id) } label: { Label("Always keep…", systemImage: "lock") }.buttonStyle(.handDefault)
                .focused(focus, equals: .keep(candidate.id))
                .disabled(!clean.canKeep(candidate.id))
                .help(clean.scanElsewhere() ?? "")
                .accessibilityLabel("Always keep \(row.name)")
                .accessibilityHint(clean.canKeep(candidate.id) ? "Asks what the rule will cover before saving it"
                                   : protection.blockedReason ?? clean.scanElsewhere() ?? ActionCopy.busy.text)
        }
        if ruleHeld {
            Button(action: openRules) { Label("Kept paths…", systemImage: "lock.shield") }.buttonStyle(.handDefault)
                .accessibilityHint("Shows the saved rules, where you can remove one")
        }
    }

    private func detail(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.scaled(.caption).weight(.semibold)).foregroundStyle(Theme.textSecondary)
            content().fixedSize(horizontal: false, vertical: true)
        }
    }
}
