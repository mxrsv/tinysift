import SwiftUI

/// Drags the window from behind a sheet's or the board's top row. The titlebar's own band stays 32 pt (`contentLayoutRect`), so the
/// board adds the rest. Behind the controls, which keep their clicks. macOS 15 and later; on 14 the titlebar's band alone drags.
struct LookWindowDragArea: View {
    var body: some View {
        if #available(macOS 15, *) {
            Color.clear.contentShape(Rectangle()).gesture(WindowDragGesture()).allowsWindowActivationEvents(true)
        }
    }
}
