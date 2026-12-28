import SwiftUI

/// A file's picture, or its app's or Finder's icon, centred in the column every row of the list shares.
struct FilePictureView: View {
    let source: ItemIconSource
    /// The owning app, small at the lower right (Large Files' group 5).
    var owner: ItemIconSource?

    /// The size a source is loaded and drawn at: a preview may take the column's whole width, an icon is square.
    static func size(of source: ItemIconSource) -> CGSize {
        if case .thumbnail = source { return BoardLayout.sheetFilePicture }
        return CGSize(width: BoardLayout.sheetFilePicture.height, height: BoardLayout.sheetFilePicture.height)
    }

    var body: some View {
        ItemIcon(source: source, size: Self.size(of: source), whole: true)
            // On the picture's own box, before the wider column: a square icon keeps its mark on its corner.
            .overlay(alignment: .bottomTrailing) {
                if let owner {
                    ItemIcon(source: owner, size: CGSize(width: BoardLayout.sheetOwnerMark, height: BoardLayout.sheetOwnerMark))
                        .offset(LookLargeFilesMetrics.markOffset)
                }
            }
            .frame(width: BoardLayout.sheetFilePicture.width, height: BoardLayout.sheetFilePicture.height)
    }
}
