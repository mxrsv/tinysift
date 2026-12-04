#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Large Files' look v2 blocks (LV-L5, LV-L7, section 5): the summary strip, the kind chips, the group
/// band and the recognition slot, laid as the mock's found screen stacks them (`.lgsum`, `.lgchips`, `.lgg>.lgh`, `lgPic`), on hand-made
/// figures. The rows here only place the slot; the row itself is task 10's. A render, not the running app.
struct LookV2LargeFilesSpecimen: View {
    let worst: Bool
    @State private var shown: LookV2Kind?

    var body: some View {
        LookV2SpecimenLabel(text: worst ? "Large Files blocks, worst case: huge total, one file, zero counts, long names, a narrow column (chips wrap, the band compact)"
                                        : "Large Files blocks: summary strip, kind chips (All, Video picked, the size filter at the end), group bands and recognition slots")
        LookSummaryStrip(total: CleanFigure(bytes: worst ? 987_654_321_098_765 : 48_230_000_000, mark: .upTo), files: worst ? 1 : 1_204,
                         picked: worst ? "12,345 picked · 987.65 TB" : nil)
        LookKindChips(chips: worst ? LookV2Kind.worstChips : LookV2Kind.chips, shown: worst ? nil : (shown ?? .video),
                      size: LookKindSizeFilter(label: worst ? "1,000 GB or larger" : "500 MB or larger", items: [])) { shown = $0 }
            .frame(maxWidth: worst ? 520 : .infinity, alignment: .leading)
        HStack(alignment: .top, spacing: LookFrame.gap) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                if worst {
                    LookGroupBand(title: "Other large files with a very long group title that has to give way", note: "500 MB or more, untouched for 90 days, in folders nobody opened",
                                  picked: "987.65 TB picked", total: "987.65 TB", totalMark: .upTo, compact: true) {
                        LookButton(title: "Clear", leading: "xmark", height: Theme.LookSize.smallControl) {}
                    }
                    rows(LookV2Slots.worst)
                } else {
                    LookGroupBand(title: "Installers", note: "Their apps are installed", picked: "2.31 GB picked", total: "3.08 GB") {
                        LookButton(title: "Pick all", leading: "checkmark", height: Theme.LookSize.smallControl) {}
                    }
                    rows(LookV2Slots.installers)
                    LookGroupBand(title: "Remove these elsewhere", note: "Listed only: the app that owns each one removes it", total: nil)
                        .padding(.top, Theme.Space.s2)
                    rows(LookV2Slots.elsewhere, picks: false)
                }
            }
            .padding(Theme.Space.card)
            .frame(maxWidth: worst ? 520 : .infinity)
            .lookCard()
            if worst { Color.clear.frame(maxWidth: .infinity) }
        }
    }

    private func rows(_ slots: [(name: String, reason: String, size: String, icon: ListIcon)], picks: Bool = true) -> some View {
        ForEach(Array(slots.enumerated()), id: \.offset) { _, row in
            HStack(spacing: Theme.Space.s3) {
                // The pick cell keeps its width in group 5, which has no pick, so every slot starts at one left edge (LV-L7).
                Circle().strokeBorder(Theme.Look.ink3, lineWidth: LookTickBox.edge).frame(width: LookLargeFilesMetrics.pick, height: LookLargeFilesMetrics.pick)
                    .opacity(picks ? 1 : 0)
                    .frame(width: Theme.Space.s6 + Theme.Space.s1)
                LookRecognitionSlot(icon: row.icon)
                VStack(alignment: .leading, spacing: LookLargeFilesMetrics.nameGap) {
                    Text(row.name).font(.scaled(.body)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.middle)
                    // A video's length sits after its reason, as on the page's rows: the frame at the row-mark size has no room for it (RM9).
                    Text([row.reason, row.icon.layout == .timed ? row.icon.caption : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                }
                Spacer(minLength: Theme.Space.s2)
                Text(row.size).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
            }
            .padding(.horizontal, Theme.Space.s2)
            .frame(height: LookLargeFilesMetrics.row)
        }
    }
}

/// The specimen's kinds (mock `LG_KIND`).
enum LookV2Kind: Hashable {
    case video, disk, archive, machine, audio, other

    static var chips: [LookKindChips<LookV2Kind>.Chip] { [
        .init(kind: .video, symbol: "play.rectangle", name: "Video", fullName: "Video", count: 12),
        .init(kind: .disk, symbol: "opticaldiscdrive", name: "Disk images", fullName: "Installer or disk image", count: 4),
        .init(kind: .archive, symbol: "archivebox", name: "Archives", fullName: "Archive", count: 3),
        .init(kind: .machine, symbol: "macwindow", name: "Virtual machines", fullName: "Virtual machine", count: 2,
              note: "listed only, not in the total"),
        .init(kind: .audio, symbol: "waveform", name: "Audio", fullName: "Audio", count: 0),
        .init(kind: .other, symbol: "doc", name: "Other", fullName: "Other", count: 7),
    ] }

    static var worstChips: [LookKindChips<LookV2Kind>.Chip] { [
        .init(kind: .video, symbol: "play.rectangle", name: "Video", fullName: "Video", count: 123_456),
        .init(kind: .disk, symbol: "opticaldiscdrive", name: "Disk images", fullName: "Installer or disk image", count: 0),
        .init(kind: .archive, symbol: "archivebox", name: "Archives", fullName: "Archive", count: 1),
        .init(kind: .machine, symbol: "macwindow", name: "Virtual machines", fullName: "Virtual machine", count: 0,
              note: "listed only, not in the total"),
        .init(kind: .audio, symbol: "waveform", name: "Audio", fullName: "Audio", count: 0),
        .init(kind: .other, symbol: "doc", name: "Other", fullName: "Other", count: 9_999),
    ] }
}

/// Rows for the slot: real paths on any Mac, so the system draws its own icons; the video frames have no file and show the frame's
/// placeholder with their length.
enum LookV2Slots {
    static let home = NSHomeDirectory()
    static let safari = ItemIconSource.app(bundlePath: "/Applications/Safari.app")

    static let installers: [(name: String, reason: String, size: String, icon: ListIcon)] = [
        ("Xcode_16.2.xip", "Xcode is installed in Applications", "2.31 GB", .single(.app(bundlePath: "/Applications/Xcode.app"))),
        ("Safari Technology Preview.dmg", "Safari is installed", "512 MB", .single(safari)),
        ("Screen Recording 2026-11-18.mov", "Only copy on this Mac", "1.84 GB", .timed(.thumbnail("/nonexistent/Screen Recording.mov"), length: "19:55")),
        ("Notes.pdf", "A preview becomes the system's icon", "180 MB", .single(.thumbnail("/System/Library/Desktop Pictures/.thumbnails"))),
    ]

    static let elsewhere: [(name: String, reason: String, size: String, icon: ListIcon)] = [
        ("Library", "A folder, as Finder draws it", "84.2 GB", .single(.file(home + "/Library"))),
        ("Ubuntu 24.04.utm", "Remove it in UTM", "64.0 GB", .marked(.file(home + "/Library"), app: safari)),
        ("SystemVersion.plist", "A file, the type's own icon", "120 MB", .single(.file("/System/Library/CoreServices/SystemVersion.plist"))),
    ]

    static let worst: [(name: String, reason: String, size: String, icon: ListIcon)] = [
        ("A very long file name from a camera export that goes on and on until it must truncate in the middle.mov",
         "Only copy on this Mac", "987.65 TB", .timed(.thumbnail("/nonexistent/long.mov"), length: "123:45:06")),
        ("Missing app.dmg", "The app it installs is gone", "1 KB", .single(.app(bundlePath: "/Applications/Missing App.app"))),
        ("No picture", "No source at all", "0 MB", ListIcon(sources: [], layout: .single)),
        ("Two apps sharing one row", "The row kit's own drawing", "2 GB", .overlap([safari, .file(home)])),
    ]
}
#endif
