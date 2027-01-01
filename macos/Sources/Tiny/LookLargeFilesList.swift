
import SwiftUI
import TinyEngine

extension FfiLargeFile {
    /// LV-L7: a video shows its frame wherever it is listed (a Copies row also its length, which core measures for copies only and not for every video);
    /// every other row keeps `listIcon`, the installer's app or the system's icon.
    var slotIcon: ListIcon {
        guard lensKind == .video, !isCopy || lengthText == nil, !isElsewhere else { return listIcon }
        return ListIcon(sources: [.thumbnail(path)], layout: .timed, caption: nil)
    }
}

