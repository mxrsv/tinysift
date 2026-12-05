import SwiftUI

/// The tallest height reported inside a scroll view, so the view can size to its content up to a cap.
struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
