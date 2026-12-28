import Foundation

// What a file's row leads with on a board sheet (spec 2026-12-13-widget-board, D332), as macOS's own Storage list shows it: a photo, a
// video or a PDF is its own Quick Look picture, whole and in its own shape; every other file is the icon Finder shows for it.
//
// Logic only; `FilePictureView` draws it.
//
// Public API
//   FilePicture.source(_:)   the picture for a path, by its extension alone: no disk is read

enum FilePicture {
    /// What macOS draws a picture of quickly. An MKV is left out, as everywhere: macOS has none for it.
    static let extensions = CleanReviewIcon.videoExtensions.union(CleanReviewIcon.photoExtensions).union(["pdf"])

    /// The loader falls back to Finder's icon where Quick Look has no picture and for a file that is only in iCloud.
    static func source(_ path: String) -> ItemIconSource {
        extensions.contains(URL(fileURLWithPath: path).pathExtension.lowercased()) ? .thumbnail(path) : .file(path)
    }
}
