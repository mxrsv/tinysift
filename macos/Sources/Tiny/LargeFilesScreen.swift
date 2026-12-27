import SwiftUI

private struct FindLargeFilesKey: EnvironmentKey { static let defaultValue: (@MainActor () -> Void)? = nil }

extension EnvironmentValues {
    /// Opens the Large Files page from Storage Explorer's capacity card; nil where the page is not offered.
    var findLargeFiles: (@MainActor () -> Void)? {
        get { self[FindLargeFilesKey.self] }
        set { self[FindLargeFilesKey.self] = newValue }
    }
}
