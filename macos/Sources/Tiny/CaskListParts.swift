import AppKit
import SwiftUI

/// The pieces Get apps and Updates share: their columns, an app's icon, a group heading, the list's frame, a row's look, the
/// spinner with its stage text, and the tile above the list. Presentational only; every action comes in as a closure.
enum CaskColumns {
    static let gap: CGFloat = 14
    static let icon: CGFloat = 26
    static let installs: CGFloat = 150
    static let cask: CGFloat = 160
    static let versions: CGFloat = 190
    /// Wide enough for "Installed" and Open side by side.
    static let action: CGFloat = 168
}

/// An app's icon, by cask token. The host passes the real icon of an app this Mac has (found by `InstalledBundle`) and nothing for
/// the rest, which get the placeholder: a quiet tile with the app's first letter. No network fetch, no third-party artwork, no
/// colour per app, and never the generic bundle icon, which would pass for a real one.
struct CaskIconView: View {
    let token: String
    let name: String
    var icon: (@MainActor (String) -> NSImage?)?
    /// An app that is already on the Mac, drawn behind the apps that can still be installed.
    var dimmed = false
    var size = CaskColumns.icon

    var body: some View {
        Group {
            if let image = icon?(token) {
                Image(nsImage: image).resizable()
            } else {
                CaskIconPlaceholder(name: name, size: size)
            }
        }
        .frame(width: size, height: size).opacity(dimmed ? 0.6 : 1).accessibilityHidden(true)
    }
}

/// The icon of an app with no icon to show: a rounded neutral tile and its first letter in the quiet text colour.
struct CaskIconPlaceholder: View {
    let name: String
    let size: CGFloat

    var body: some View {
        // A real icon leaves a margin of its own, so the tile is drawn inside the frame to sit level with its neighbours.
        let tile = size * 0.88
        let shape = RoundedRectangle(cornerRadius: tile * 0.225, style: .continuous)
        shape.fill(Theme.Soft.quiet).overlay(shape.strokeBorder(Theme.Hairline.border))
            .overlay {
                Text(name.first.map { String($0).uppercased() } ?? "")
                    .font(.fitted(tile * 0.46, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            }
            .frame(width: tile, height: tile).frame(width: size, height: size)
    }
}

/// The stage's one round object, as No Homebrew, reading and failing draw it: a ring, a symbol, a rim light and a floor pool.
struct CaskStageObject: View {
    private static let diameter: CGFloat = 140

    let symbol: String
    var tint: Color = Theme.text

    var body: some View {
        ZStack {
            Circle().fill(Theme.tile)
            Circle().strokeBorder(Theme.Track.bar, lineWidth: 4)
            Image(systemName: symbol).font(.fitted(Self.diameter * 2 / 7, .text)).foregroundStyle(tint)
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .stageRim(Circle())
        .stageFloor(width: 340)
        .accessibilityHidden(true)
    }
}

/// The list's frame: a grouped inset with a column header, the rows sized to their content while they fit and scrolling when they do not.
struct CaskList<Columns: View, Rows: View>: View {
    @ViewBuilder var columns: Columns
    @ViewBuilder var rows: Rows

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: CaskColumns.gap) { columns }
                .font(.scaled(.micro, weight: .semibold)).tracking(0.8).foregroundStyle(Theme.textMuted).lineLimit(1)
                // The rows' own inset (list 4 + row 12), so each heading sits over its column.
                .padding(.horizontal, Theme.Space.s4).padding(.top, 14).padding(.bottom, Theme.Space.s1)
                .accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                list
                ScrollView { list }
            }
        }
        .groupSurface()
    }

    private var list: some View { VStack(spacing: 0) { rows }.padding(Theme.Space.s1) }
}

extension View {
    /// One list row: a quiet wash while its action runs, and a hairline under it, inset past the icon.
    func caskRow(active: Bool = false) -> some View {
        padding(.horizontal, 12).padding(.vertical, Theme.Space.s2)
            .background(active ? Theme.Soft.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 54) }
    }
}

/// A spinner and the stage in words. Loops only while Homebrew works; the words carry the meaning.
struct CaskBusyLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text(text).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A bare spinner for a tile whose figure already names the stage; VoiceOver hears that Homebrew is working.
struct CaskSpinner: View {
    var body: some View {
        ProgressView().controlSize(.small).accessibilityLabel(CaskCopy.homebrewWorking)
    }
}

/// The tile above a list: `ScreenHero`'s caption row, one figure and one line under it, without a bar. It tells VoiceOver
/// when the stage changes, since the figure is only text.
struct CaskTile<Accessory: View, Trailing: View, Note: View>: View {
    let caption: String
    let number: String
    let unit: String
    var severity: Severity = .normal
    var label: String?
    var announcement: String?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var note: Note

    var body: some View {
        ScreenHero(caption: caption, number: number, unit: unit, severity: severity, label: label) {
            accessory
        } trailing: {
            trailing
        } legend: {
            note
        }
        .task(id: announcement) { if let announcement { AccessibilityNotification.Announcement(announcement).post() } }
    }
}

/// The one line under a tile's figure.
struct CaskTileNote: View {
    let text: String

    var body: some View {
        Text(text).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The note under an update whose app TinySift could not find: one quiet warning line, not a block (the update still runs if asked).
struct CaskAppMissingNote: View {
    var body: some View {
        Label(CaskCopy.appMissingNote, systemImage: "exclamationmark.triangle").font(.scaled(.caption))
            .foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
    }
}

/// What failed and what to do about it, one entry each, with a symbol and a word besides the tone (A6). `named` puts the
/// app's name first, for a run of several apps.
struct CaskFailures: View {
    let failures: [(name: String, failure: CaskRunReport.Failure)]
    var named = true

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            ForEach(failures.indices, id: \.self) { index in
                let entry = failures[index]
                VStack(alignment: .leading, spacing: 2) {
                    Label(named ? "\(entry.name): \(entry.failure.problem)" : entry.failure.problem, systemImage: "exclamationmark.triangle")
                        .font(.scaled(.body, weight: .medium)).foregroundStyle(Theme.warning.text)
                    Text(entry.failure.recovery).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).padding(.leading, 22)
                }
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
