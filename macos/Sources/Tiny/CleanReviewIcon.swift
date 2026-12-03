import Foundation

/// What a Review row shows so the user recognises the item (RP7, as Large Files RW1): a Quick Look
/// frame for a video, with its length; a thumbnail for a photo; the Finder icon for anything else (folder, archive, disk image, PDF, Xcode
/// archive, simulator device); a quiet symbol for a runtime or a tool's placeholder, which name no file. Logic only: which source, never
/// the image; `ItemIcon` loads it, for rows on screen only, and nothing is written to disk.
enum CleanReviewIcon: Equatable {
    case video(String)
    case photo(String)
    case finder(String)
    case symbol(String)

    /// What Quick Look draws a frame of. An MKV is left out: macOS has no thumbnail for it (as in Large Files' Copies).
    static let videoExtensions: Set<String> = ["mov", "mp4", "m4v"]
    static let photoExtensions: Set<String> = ["heic", "heif", "jpg", "jpeg", "png", "gif", "tif", "tiff", "webp", "bmp"]

    /// A video frame is wide; every other icon fills the 32 pt square.
    static let videoSize = CGSize(width: 32, height: 20)
    static let photoSize = CGSize(width: 28, height: 28)
    static let iconSize = CGSize(width: 32, height: 32)

    /// `path` is the item's path, or core's placeholder (`<simulator-runtime:…>`, `<docker:images>`) for one with no file. A file whose
    /// content lives only in iCloud (dataless) keeps its Finder icon: a frame or a length would make macOS download it.
    static func of(path: String, isDataless: (String) -> Bool = CleanReviewIcon.isDataless) -> CleanReviewIcon {
        if path.hasPrefix("<") { return .symbol(path.hasPrefix("<simulator-runtime:") ? "iphone" : "shippingbox") }
        if isDataless(path) { return .finder(path) }
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        if videoExtensions.contains(ext) { return .video(path) }
        if photoExtensions.contains(ext) { return .photo(path) }
        return .finder(path)
    }

    /// `SF_DATALESS` from <sys/stat.h>: the file's data is not on this Mac.
    static let datalessFlag: UInt32 = 0x4000_0000

    static func isDataless(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_flags & datalessFlag != 0
    }

    var source: ItemIconSource {
        switch self {
        case .video(let path), .photo(let path): .thumbnail(path)
        case .finder(let path): .file(path)
        case .symbol(let name): .symbol(name)
        }
    }

    var size: CGSize {
        switch self {
        case .video: Self.videoSize
        case .photo: Self.photoSize
        case .finder, .symbol: Self.iconSize
        }
    }

    /// Only a video reads its length, off the main actor, when its row is on screen.
    var videoPath: String? {
        if case .video(let path) = self { return path }
        return nil
    }
}
