import AppKit
import SwiftUI
import TinyEngine

/// Where keyboard focus returns when a kept-path panel closes: the control that opened it.
enum ProtectionFocus: Hashable {
    case keptPaths
    case keep(String)
}

private struct ReviewHomeKey: EnvironmentKey { static let defaultValue = NSHomeDirectory() }

extension EnvironmentValues {
    /// The home folder paths are shortened against (`~`); fixtures render under `/Users/you`.
    var reviewHome: String {
        get { self[ReviewHomeKey.self] }
        set { self[ReviewHomeKey.self] = newValue }
    }
}

// MARK: Entry point

/// Opens the saved rules. It exists on the Clean screen and in the review sheet, whether or not anything is selected,
/// so a rule that names a missing path can always be reached.
struct KeptPathsButton: View {
    let clean: CleanState
    var focus: FocusState<ProtectionFocus?>.Binding
    let open: () -> Void

    var body: some View {
        let protection = clean.protection
        Button(action: open) {
            Label(CleanCopy.keptPathsTitle(protection.status == .available ? protection.rules.count : nil), systemImage: "lock.shield")
        }
        .focused(focus, equals: .keptPaths)
        .disabled(clean.phase == .scanning || clean.phase == .executing)
        .handCursor()
        .help("Paths TinySift always keeps, saved across scans")
        .accessibilityHint("Shows the paths TinySift always keeps, and lets you remove them")
    }
}

// MARK: Status

/// The saved rules cannot be read: scanning and inspection stay available, Move and saving do not.
/// Retry only reads again; nothing is reset, imported or ignored.
struct CleanProtectionBanner: View {
    let clean: CleanState
    @Environment(\.reviewHome) private var home

    var body: some View {
        let protection = clean.protection
        switch protection.status {
        case .unavailable, .failed:
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                Label(protection.blockedReason ?? CleanCopy.storeUnavailable, systemImage: "exclamationmark.triangle")
                    .font(.scaled(.caption)).foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if let location = protection.location, !location.isEmpty {
                    Text(CleanCopy.storeLocation(location, home: home)).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                HStack(spacing: Theme.Space.s2) {
                    Button("Retry") { clean.loadProtection(rebuildingPreview: true) }.buttonStyle(.handDefault)
                        .disabled(clean.phase == .scanning || clean.phase == .executing || protection.work != nil)
                        .accessibilityHint("Reads the list of kept paths again. Nothing is reset.")
                    if let location = protection.location, FileManager.default.fileExists(atPath: location) {
                        Button("Show Folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: location)]) }.buttonStyle(.handDefault)
                    }
                    if protection.work == .loading { ProgressView().controlSize(.small) }
                }.controlSize(.small)
            }
            .padding(Theme.Space.s3).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.warning.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
            .accessibilityElement(children: .contain)
        default:
            EmptyView()
        }
    }
}

/// The outcome of the last rule change, or why it did not happen. It is read aloud when it appears.
struct ProtectionNoticeLine: View {
    let clean: CleanState

    var body: some View {
        if let notice = clean.protection.notice {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Label(notice.text, systemImage: symbol(notice.tone)).font(.scaled(.caption)).foregroundStyle(color(notice.tone))
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Spacer(minLength: 8)
                Button("Dismiss") { clean.protection.post(nil) }.buttonStyle(.handDefault).controlSize(.small)
                    .accessibilityHint("Hides this message")
            }
            .task(id: notice) { AccessibilityNotification.Announcement(notice.text).post() }
        }
    }

    private func symbol(_ tone: ActionNotice.Tone) -> String {
        switch tone {
        case .success: return "checkmark.circle"
        case .info: return "info.circle"
        case .warning, .failure, .unknown: return "exclamationmark.triangle"
        }
    }

    private func color(_ tone: ActionNotice.Tone) -> Color {
        switch tone {
        case .success: return Theme.normal.text
        case .info: return Theme.textSecondary
        case .warning, .unknown: return Theme.warning.text
        case .failure: return Theme.critical.text
        }
    }
}

// MARK: Panels

extension View {
    /// Draws the open kept-path panel over this view, which stops being reachable (keyboard and VoiceOver) until it closes.
    /// Focus then returns to `focus` (the control that opened it).
    func protectionPanels(clean: CleanState, panel: Binding<ProtectionPanel>,
                          focus: FocusState<ProtectionFocus?>.Binding) -> some View {
        modifier(ProtectionPanelHost(clean: clean, panel: panel, focus: focus))
    }
}

private struct ProtectionPanelHost: ViewModifier {
    let clean: CleanState
    @Binding var panel: ProtectionPanel
    var focus: FocusState<ProtectionFocus?>.Binding
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let open = panel != .none
        content
            .disabled(open)
            .accessibilityHidden(open)
            .overlay { if open { CleanProtectionPanel(clean: clean, panel: $panel) } }
            .animation(Theme.Motion.panel(reduceMotion: reduceMotion), value: open)
            .onChange(of: panel) { old, new in
                guard new == .none else { return }
                let origin: ProtectionFocus? = switch old {
                case .none: nil
                case .rules: .keptPaths
                case .keep(let id): .keep(id)
                }
                // The content is enabled again only after this update.
                Task { @MainActor in focus.wrappedValue = origin }
            }
    }
}

private enum PanelFocus: Hashable { case cancel, done, remove(String) }

/// Scrim and card for the saved rules or the scope confirmation. It draws inside its host (not as a popover)
/// so the same view renders offscreen; every fact comes from `CleanState.protection`.
struct CleanProtectionPanel: View {
    private static let panelInset: CGFloat = 24
    /// Title, footer, card padding and spacing stay outside the scrolling content.
    private static let rulesChromeHeight: CGFloat = 116
    private static let maximumRulesContentHeight: CGFloat = 380
    let clean: CleanState
    @Binding var panel: ProtectionPanel
    @Environment(\.reviewHome) private var home
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: PanelFocus?
    /// The rule being removed and the list as it was, to move focus on once Rust has answered.
    @State private var removing: (id: String, order: [String])?
    @State private var listHeight: CGFloat = 0

    private var canDismiss: Bool { !clean.protection.isWriting }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Theme.scrim.onTapGesture(perform: dismiss).accessibilityHidden(true)
                Group {
                    switch panel {
                    case .none: EmptyView()
                    case .rules: rules(availableHeight: geometry.size.height - Self.panelInset * 2)
                    case .keep(let id): keep(id)
                    }
                }
                .padding(Theme.Space.s5).frame(maxWidth: 520, alignment: .leading)
                .lookSurface(.floating(.deep), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
                .lookCastShadow(radius: 24, y: 12)
                .padding(Self.panelInset)
            }
        }
        // Over a Review panel, a click here (Cancel, Always Keep, the scrim) keeps that panel open; inert on a page with no panel.
        .keepsDetailPanelOpen()
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: Theme.Motion.distance / 2)))
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, dismiss)
        .onAppear { focus = panel == .rules ? .done : .cancel }
    }

    private func dismiss() { if canDismiss { panel = .none } }

    private func working(_ text: String) -> some View {
        HStack(spacing: Theme.Space.s2) { ProgressView().controlSize(.small); Text(text).foregroundStyle(Theme.textSecondary) }.font(.scaled(.caption))
    }

    // MARK: Saved rules

    private func rules(availableHeight: CGFloat) -> some View {
        let protection = clean.protection
        let limit = max(80, min(Self.maximumRulesContentHeight, availableHeight - Self.rulesChromeHeight))
        return VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Text("Kept paths").font(.scaled(.title, weight: .semibold)).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    Text(CleanCopy.rulesIntro).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    ProtectionNoticeLine(clean: clean)
                    CleanProtectionBanner(clean: clean)
                    if protection.work == .loading {
                        working(CleanCopy.rulesLoading)
                    } else if protection.status == .available {
                        if protection.rules.isEmpty {
                            Text(CleanCopy.noRules).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                        } else {
                            VStack(alignment: .leading, spacing: 0) { ForEach(protection.rules, id: \.id, content: ruleRow) }
                        }
                    } else if protection.status == .notLoaded {
                        Text(CleanCopy.rulesNotLoaded).foregroundStyle(Theme.textSecondary)
                    }
                    if protection.work == .removing { working("Removing the rule…") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GeometryReader { Color.clear.preference(key: ContentHeightKey.self, value: $0.size.height) })
            }
            .scrollIndicators(.visible)
            .frame(height: listHeight > 0 ? min(listHeight, limit) : min(120, limit))
            .onPreferenceChange(ContentHeightKey.self) { listHeight = $0 }
            HStack {
                if listHeight > limit + 1 {
                    Label("Scroll for more", systemImage: "arrow.up.and.down")
                        .font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(PillButtonStyle())
                    .focused($focus, equals: .done).disabled(!canDismiss)
            }
        }
        .task { if protection.status == .notLoaded { clean.loadProtection(rebuildingPreview: false) } }
        .onChange(of: protection.work) { _, work in if work == nil { moveFocusAfterRemoval() } }
    }

    private func ruleRow(_ rule: FfiProtectionRule) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(CleanReviewPresentation.abbreviate(rule.path, home: home))
                        .font(.scaled(.caption, design: .monospaced)).lineLimit(2).truncationMode(.middle).help(rule.path)
                    Text(CleanCopy.ruleScope(rule.scope)).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                    if !rule.pathExists {
                        Label(CleanCopy.missingRule, systemImage: "questionmark.folder").font(.scaled(.caption))
                            .foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                // UR-G4: the app's own small quiet button, centred on the rule it removes.
                LookButton(title: "Remove Rule", height: Theme.LookSize.smallControl) { remove(rule) }.fixedSize().disabled(!clean.canUnkeep(rule.id))
                    .help(clean.scanElsewhere() ?? "")
                    .focused($focus, equals: .remove(rule.id))
                    .accessibilityLabel(CleanCopy.removeRuleLabel(rule.path))
                    .accessibilityHint("Stops keeping this path. Nothing is selected or cleaned.")
            }
            .padding(.vertical, Theme.Space.s2)
            .accessibilityElement(children: .contain)
            Divider()
        }
    }

    private func remove(_ rule: FfiProtectionRule) {
        removing = (rule.id, clean.protection.rules.map(\.id))
        if clean.unkeep(rule: rule.id) == nil { removing = nil }
    }

    /// A removal ended (saved or not): focus the same rule if it is still there, else its neighbour, else Done.
    private func moveFocusAfterRemoval() {
        guard let removing else { return }
        self.removing = nil
        let remaining = clean.protection.rules.map(\.id)
        if remaining.contains(removing.id) { focus = .remove(removing.id); return }
        focus = CleanReviewPresentation.focusAfterRemoving(removing.id, from: removing.order, remaining: remaining).map { .remove($0) } ?? .done
    }

    // MARK: Scope confirmation

    @ViewBuilder private func keep(_ id: String) -> some View {
        let protection = clean.protection
        if let candidate = clean.categories.flatMap(\.candidates).first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                Text("Always keep this path?").font(.scaled(.title, weight: .semibold, design: .rounded)).accessibilityAddTraits(.isHeader)
                if let scope = protection.keepScope(for: id), !protection.isKept(id) {
                    // UI review 2026-12-07: one sentence that names the path and what the rule covers, then one quiet line for what
                    // else stays and what saving does (it was the path, then three paragraphs).
                    Text(CleanCopy.keepScope(candidate.path, scope: scope, home: home)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Text("\(CleanCopy.keepAncestors) \(CleanCopy.keepOutcome)").font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(candidate.path).font(.scaled(.caption, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(protection.isKept(id) ? "This path is already kept." : CleanCopy.keepNotAllowed).foregroundStyle(Theme.textSecondary)
                }
                ProtectionNoticeLine(clean: clean)
                CleanProtectionBanner(clean: clean)
                if protection.work == .saving { working("Saving…") }
                keepButtons(id)
            }
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                Text(CleanCopy.keepNotListed).fixedSize(horizontal: false, vertical: true)
                HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(PillButtonStyle()) }
            }
        }
    }

    private func keepButtons(_ id: String) -> some View {
        HStack {
            Spacer()
            Button("Cancel") { dismiss() }.buttonStyle(PillButtonStyle()).keyboardShortcut(.cancelAction).focused($focus, equals: .cancel).disabled(!canDismiss)
            Button("Always Keep") { confirmKeep(id) }.buttonStyle(PillButtonStyle(tone: .primary)).disabled(!clean.canKeep(id))
                .help(clean.scanElsewhere() ?? "")
                .accessibilityHint("Saves the rule. It takes this item out of the selection and never moves it.")
        }
    }

    /// The panel closes only once Rust's saved list shows the rule; a refused or failed save leaves it open with the reason.
    private func confirmKeep(_ id: String) {
        guard let task = clean.keep(candidate: id) else { return }
        Task { @MainActor in
            await task.value
            if clean.protection.isKept(id) { panel = .none }
        }
    }
}
