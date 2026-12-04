import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A detail card action (NL-F53): its title, symbol, whether it can act now and why not.
struct LookFolderAction: Identifiable {
    let title: String
    let symbol: String
    var enabled = true
    var help: String?
    /// The symbol's colour in place of the title's: `Review Permissions`' lock in the warning tone
    /// (R12).
    var tint: Color?
    let perform: () -> Void
    var id: String { title }
}

/// A card that holds one state in words (NL-F85): before a scan, scanning, stopped, failed, a folder macOS refused. The app's own copy and
/// controls, in the new look's type and quiet buttons; no filled button (NL-U05).
struct LookMessageCard<Extra: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    var text: String?
    var caption: String?
    let actions: [LookFolderAction]
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            Image(systemName: symbol).font(.icon(.large, weight: .medium)).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).font(.scaled(.heading, .title)).multilineTextAlignment(.center)
            if let text {
                Text(text).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            extra
            HStack(spacing: Theme.Space.s2) {
                ForEach(actions) { action in
                    LookButton(title: action.title, leading: action.symbol, leadingTint: action.tint, action: action.perform).disabled(!action.enabled).help(action.help ?? "")
                }
            }
            .padding(.top, Theme.Space.s1)
            if let caption { Text(caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: LookMessageCard.textWidth)
        .padding(Theme.Space.s5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .lookCard()
    }

    static var textWidth: CGFloat { 460 }
}

/// A file's or folder's icon by its kind (a folder, a disk image, a video): the system's icon for the type, read from the name alone, so
/// nothing on disk is touched to draw a row.
struct LookItemIcon: View {
    let name: String
    let directory: Bool
    let size: CGFloat

    var body: some View {
        Image(nsImage: LookItemIcons.icon(name: name, directory: directory)).resizable().interpolation(.high)
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

@MainActor enum LookItemIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(name: String, directory: Bool) -> NSImage {
        let type: UTType = directory ? .folder : (name.split(separator: ".").count > 1 ? UTType(filenameExtension: (name as NSString).pathExtension) : nil) ?? .data
        if let hit = cache[type.identifier] { return hit }
        let image = NSWorkspace.shared.icon(for: type)
        cache[type.identifier] = image
        return image
    }
}
