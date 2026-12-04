import SwiftUI
import TinyEngine

private struct FileModifiedAtKey: EnvironmentKey { static let defaultValue: @Sendable (String) -> Date? = LargeFilesDetails.modificationDate }

extension EnvironmentValues {
    /// Reads a file's modification date for the modal's age; a snapshot scene's files do not exist, so it supplies its own.
    var fileModifiedAt: @Sendable (String) -> Date? {
        get { self[FileModifiedAtKey.self] }
        set { self[FileModifiedAtKey.self] = newValue }
    }
}
