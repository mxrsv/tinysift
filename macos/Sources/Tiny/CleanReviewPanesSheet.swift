import AppKit
import SwiftUI
import TinyEngine

/// The one place with checkboxes: three panes over a Clean screen, its groups, the chosen group's categories, the chosen
/// category's items, and a footer that cleans the ticked items of that category. Items a row's Clean leaves out start
/// unticked. Clean does not run anything here: `onClean` hands the owner the footer it is showing (its IDs and its
/// figures), so the confirmation names exactly what the footer names.
struct CleanReviewPanesSheet: View {
    static let defaultSize = CGSize(width: 1080, height: 640)
    static let minimumSize = CGSize(width: 900, height: 500)
    private static let groupPane: CGFloat = 220, categoryPane: CGFloat = 300

    let clean: CleanState
    let screen: CleanCatalog.Screen
    let onClean: (_ categoryID: String, _ footer: CleanReviewPanesModel.Footer) -> Void
    let onClose: () -> Void

    @State private var cache: CleanReviewPanesCache
    @State private var groupID: String
    @State private var categoryID: String?
    @State private var ticked: Set<String>
    /// Every item ID the ticks have been decided for; a scan that finishes while the sheet is open brings new IDs for what it rescanned.
    @State private var known: Set<String>
    @State private var revealNote: String?
    @Environment(\.reviewHome) private var home

    init(clean: CleanState, screen: CleanCatalog.Screen, groupID: String?, onClean: @escaping (_ categoryID: String, _ footer: CleanReviewPanesModel.Footer) -> Void,
         onClose: @escaping () -> Void) {
        let cache = CleanReviewPanesCache()
        let model = cache.model(for: clean, screen: screen)
        let group = model.defaultGroupID(preferred: groupID) ?? ""
        self.clean = clean
        self.screen = screen
        self.onClean = onClean
        self.onClose = onClose
        _cache = State(initialValue: cache)
        _groupID = State(initialValue: group)
        _categoryID = State(initialValue: model.defaultCategoryID(in: group))
        _ticked = State(initialValue: model.startTicked)
        _known = State(initialValue: Self.itemIDs(of: clean))
    }

    private static func itemIDs(of clean: CleanState) -> Set<String> { Set(clean.categories.flatMap(\.candidates).map(\.id)) }

    /// The user's ticks stay on items that are still there; items new to the sheet start as a row's Clean would take them (CS2).
    private func reseed(_ model: CleanReviewPanesModel) {
        let all = Self.itemIDs(of: clean)
        ticked = ticked.intersection(all).union(all.subtracting(known).intersection(model.startTicked))
        known = all
    }

    private var model: CleanReviewPanesModel { cache.model(for: clean, screen: screen, home: home) }

    var body: some View {
        let model = model
        let group = model.groups.first { $0.id == groupID }?.id ?? model.defaultGroupID(preferred: nil) ?? ""
        let categories = model.categories(in: group)
        let category = categories.first { $0.id == categoryID }?.id ?? model.defaultCategoryID(in: group)
        let groups = model.groups
        VStack(spacing: 0) {
            header(title: screen.title)
            hairline
            HStack(spacing: 0) {
                groupsPane(model, groups: groups, selected: group).frame(width: Self.groupPane)
                verticalHairline
                categoriesPane(categories, selected: category).frame(width: Self.categoryPane)
                verticalHairline
                itemsPane(model, category: category).frame(maxWidth: .infinity)
            }
            hairline
            footer(model, category: category)
        }
        .frame(minWidth: Self.minimumSize.width, idealWidth: Self.defaultSize.width, maxWidth: .infinity,
               minHeight: Self.minimumSize.height, idealHeight: Self.defaultSize.height, maxHeight: .infinity)
        .lookSurface(.floating(.sheet))
        .foregroundStyle(Theme.text)
        .onChange(of: clean.discoveryVersion) { reseed(model) }
    }

    private var hairline: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
    private var verticalHairline: some View { Rectangle().fill(Theme.hairline).frame(width: 1) }

    // MARK: Header

    private func header(title: String) -> some View {
        HStack {
            Text("Review · \(title)").font(.scaled(.title, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            // Escape closes: the cancel action sits on the close button, which is always in the sheet.
            Button(action: onClose) {
                Image(systemName: "xmark").font(.icon(.small, weight: .semibold)).foregroundStyle(Theme.textMuted)
                    .frame(width: 24, height: 24).contentShape(Circle())
            }
            .buttonStyle(.handPlain).keyboardShortcut(.cancelAction).help("Close").accessibilityLabel("Close")
        }
        .padding(.horizontal, Theme.Space.s5).padding(.vertical, Theme.Space.s4)
    }

    // MARK: Panes

    private func groupsPane(_ model: CleanReviewPanesModel, groups: [CleanReviewPanesModel.Group], selected: String) -> some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(groups) { group in
                    let on = group.id == selected
                    PaneRow(selected: on, label: group.title, value: group.amount) { select(group: group.id, model: model) } content: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 2).fill(Theme.cleanTone(screen)).frame(width: 8, height: 8).opacity(on ? 1 : 0.35)
                            Text(group.title).font(.scaled(.body)).lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            Text(group.amount).font(.scaled(.body, weight: .medium)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                                .lineLimit(1).fixedSize()
                        }
                    }
                }
            }
            .padding(10)
        }
    }

    private func categoriesPane(_ categories: [CleanReviewPanesModel.Category], selected: String?) -> some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(categories) { category in
                    PaneRow(selected: category.id == selected, label: category.name, value: category.amount) { categoryID = category.id } content: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(category.name).font(.scaled(.body)).lineLimit(2).multilineTextAlignment(.leading)
                                if let tool = category.tool {
                                    Text(tool).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(category.amount).font(.scaled(.body, weight: .medium)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                                .lineLimit(1).fixedSize()
                        }
                    }
                }
            }
            .padding(10)
        }
    }

    private func itemsPane(_ model: CleanReviewPanesModel, category: String?) -> some View {
        let items = category.map(model.items(in:)) ?? []
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let note = revealNote ?? category.flatMap(model.note(for:)) {
                    Text(note).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).padding(.vertical, 10).padding(.horizontal, 6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(items) { item in
                    itemRow(item)
                    hairline
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
        }
    }

    private func itemRow(_ item: CleanReviewPanesModel.Item) -> some View {
        let on = ticked.contains(item.id)
        return HStack(spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s3) {
                if item.showsCheckbox {
                    CleanCheckbox(state: item.canTick ? (on ? .on : .off) : .disabled, label: "\(item.name), \(item.size)") { toggle(item) }
                } else {
                    Color.clear.frame(width: CleanCheckbox.width, height: 1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.scaled(.body, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(item.path).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).lineLimit(1).truncationMode(.middle).help(item.fullPath)
                }
                Spacer(minLength: 8)
                if !item.fact.isEmpty {
                    Text(item.fact).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).lineLimit(1).fixedSize()
                }
                Text(item.size).font(.scaled(.body, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize()
            }
            .contentShape(Rectangle())
            .onTapGesture { if item.canTick { toggle(item) } }
            if item.canReveal {
                Button { reveal(item.fullPath) } label: {
                    Image(systemName: "folder").font(.icon(.small)).foregroundStyle(Theme.textMuted).frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.handPlain).help("Show in Finder").accessibilityLabel(CleanCopy.revealLabel(item.name))
            } else {
                Color.clear.frame(width: 22, height: 22)
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 6)
    }

    // MARK: Footer

    private func footer(_ model: CleanReviewPanesModel, category: String?) -> some View {
        let footer = category.map { model.footer(for: $0, ticked: ticked) }
        let blocked = blockedReason
        return HStack(spacing: Theme.Space.s3) {
            if let footer {
                if footer.isReportOnly {
                    Text("Report only in \(footer.categoryName)").foregroundStyle(Theme.textSecondary)
                } else {
                    (Text(footer.summary).fontWeight(.semibold).foregroundStyle(Theme.text) + Text(" in \(footer.categoryName)").foregroundStyle(Theme.textSecondary))
                        .monospacedDigit()
                }
            }
            Spacer(minLength: Theme.Space.s3)
            CleanTextButton(title: "Done", action: onClose)
            Button(footer?.cleanTitle ?? "Clean…") {
                if let category, let footer { onClean(category, footer) }
            }
            .buttonStyle(PillButtonStyle(tone: .primary))
            .disabled(footer == nil || footer?.candidateIDs.isEmpty != false || blocked != nil)
            .help(blocked ?? "")
        }
        .font(.scaled(.body)).lineLimit(1)
        .padding(.horizontal, Theme.Space.s5).padding(.vertical, Theme.Space.s3)
    }

    /// Why Clean is inert, said in its tooltip rather than in a caption (SN6).
    private var blockedReason: String? {
        if clean.scanBlocked { return CleanReviewPanelModel.lockedReason }
        if let scan = clean.scanElsewhere() { return scan }
        if !clean.protection.permitsCleanup { return clean.protection.blockedReason ?? CleanCopy.protectionNotLoaded }
        return nil
    }

    // MARK: Actions

    private func select(group id: String, model: CleanReviewPanesModel) {
        groupID = id
        categoryID = model.defaultCategoryID(in: id)
    }

    private func toggle(_ item: CleanReviewPanesModel.Item) {
        if !ticked.insert(item.id).inserted { ticked.remove(item.id) }
    }

    /// Finder only shows the path; nothing here can reach cleanup.
    private func reveal(_ path: String) {
        guard (try? FileManager.default.attributesOfItem(atPath: path)) != nil else { revealNote = CleanCopy.revealMissing; return }
        revealNote = nil
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

/// One row of the group or category pane: the chosen row has the selection fill, hover and keyboard focus the quieter one.
private struct PaneRow<Content: View>: View {
    let selected: Bool
    let label: String
    let value: String
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var hovering = false

    init(selected: Bool, label: String, value: String, action: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.selected = selected
        self.label = label
        self.value = value
        self.action = action
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(selected ? Theme.Selection.pickRow : hovering ? Theme.Soft.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .onHover { hovering = $0 }
            .accessibilityElement(children: .ignore).accessibilityLabel("\(label), \(value)")
            .statsActivatable(cornerRadius: Theme.Radius.control, focusTint: Theme.Soft.hover, action: action)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
