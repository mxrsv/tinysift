import SwiftUI

// Storage Explorer's `Clean inside this folder` (FS4, FS5; owner's pick, entry A). Mock
// `.k-sub` and `.k-opt`: under the detail card's `Open in Finder` and `Quick
// Look`, a quiet label, then one row per tool with its sidebar icon in its CLEAN identity tone, its title, one quiet line and a chevron.
// A row only opens its page on this folder; Storage removes nothing. Where the folder cannot be scanned the rows dim: outside the home the
// label itself says why; otherwise the row's tooltip does.
//
// Public API
//   LookFolderOption                        one row: tool, whether it can run, why not, and what it opens
//   LookFolderOptions(label:options:)       the label and the rows

struct LookFolderOption: Identifiable {
    typealias Tool = FolderScopeEntry.Tool

    let tool: Tool
    var enabled = true
    /// Why the row is dim, as its tooltip; nil when the label already says it.
    var help: String?
    let open: () -> Void

    var id: Tool { tool }

    var title: String {
        switch tool {
        case .smartClean: AppState.Screen.smartClean.title
        case .largeFiles: AppState.Screen.largeFiles.title
        case .duplicates: AppState.Screen.duplicates.title
        }
    }

    var line: String {
        switch tool {
        case .smartClean: FolderScopeCopy.smartCleanOption
        case .largeFiles: FolderScopeCopy.largeFilesOption
        case .duplicates: FolderScopeCopy.duplicatesOption
        }
    }

    var screen: AppState.Screen {
        switch tool {
        case .smartClean: .smartClean
        case .largeFiles: .largeFiles
        case .duplicates: .duplicates
        }
    }
}

struct LookFolderOptions: View {
    /// `Clean inside this folder`, or the home-only sentence when the folder is outside the home (FS5).
    let label: String
    /// The label says why the rows are dim: it wraps and reads in `ink2`.
    var explains = false
    /// Why one row is dim for the kind of folder (FS15), as the home-only sentence reads: under the label, wrapping, in `ink2`.
    var note: String?
    let options: [LookFolderOption]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.LookSize.detailActionGap) {
            Text(label).font(.scaled(.caption)).foregroundStyle(explains ? Theme.Look.ink2 : Theme.Look.ink3)
                .lineLimit(explains ? 3 : 1).truncationMode(.tail).fixedSize(horizontal: false, vertical: explains)
                .padding(.top, Theme.Space.s1)
            if let note {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(options) { LookFolderOptionRow(option: $0) }
        }
    }
}

private struct LookFolderOptionRow: View {
    let option: LookFolderOption
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.group)
        HStack(spacing: Theme.Space.s3) {
            GlyphImage(option.screen.glyph, icon: .medium).foregroundStyle(Theme.Look.pageTile(option.screen))
                .frame(width: Theme.LookSize.folderOptionIcon, height: Theme.LookSize.folderOptionIcon).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(option.title).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1)
                Text(option.line).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.LookSize.folderOptionInset)
        .lookSurface(.control(hovering && option.enabled ? .lit : .quiet), in: shape)
        .contentShape(shape)
        .opacity(option.enabled ? 1 : LookRing.dim)
        .onHover { hovering = $0 }
        .modifier(LookActivation<Int>(enabled: option.enabled, cornerRadius: Theme.Radius.group, action: option.open))
        .help(option.help ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(option.title), \(option.line)")
        .accessibilityHint(option.enabled ? "" : option.help ?? "")
        .accessibilityAddTraits(.isButton)
    }
}
