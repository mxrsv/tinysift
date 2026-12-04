import SwiftUI
import TinyEngine

/// The older sidebar's column spacing, which the welcome page's preview draws its sidebar with: between the logo and the list,
/// between the search field and the sections, and its edge inset.
enum SidebarLayout {
    static let blockSpacing: CGFloat = 26, listSpacing: CGFloat = 10, edge: CGFloat = 14
}

/// The sidebar's logo; a development build adds its label under it (`DevBuildLabel`), the shipped app shows the logo alone.
struct SidebarLogo: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SidebarBrand()
            if let text = DevBuildLabel.windowText {
                Text(text)
                    .font(.scaled(.caption))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1).truncationMode(.middle)
                    .help(text)
            }
        }
    }
}

/// The logo and the word `Sift`: the sidebar's, and the welcome page's picture of the window.
struct SidebarBrand: View {
    var body: some View {
        Label {
            // The mark carries "Tiny".
            Text("Sift").accessibilityLabel("TinySift")
        } icon: {
            // Vector mark filling its frame; the bundle icon's margin made it too small here.
            LogoMark().frame(width: 30, height: 30)
        }
        .font(.scaled(.title, .title))
        .tracking(-0.5)
        .foregroundStyle(Theme.text)
        .fixedSize()
    }
}

/// The drag handle on the sidebar's right edge. AppKit holds the column-resize cursor for the whole drag, which a SwiftUI
/// hover cannot. The width follows the pointer within `AppState.sidebarWidths`; content reflows inside the same window.
struct SidebarResizeHandle: NSViewRepresentable {
    let resize: (CGFloat) -> Void
    let end: () -> Void

    init(resize: @escaping (CGFloat) -> Void, end: @escaping () -> Void) {
        self.resize = resize
        self.end = end
    }

    func makeNSView(context: Context) -> HandleView {
        let view = HandleView()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.splitter)
        view.setAccessibilityLabel("Sidebar width")
        return view
    }

    func updateNSView(_ view: HandleView, context: Context) {
        view.resize = resize
        view.end = end
    }

    final class HandleView: NSView {
        var resize: (CGFloat) -> Void = { _ in }
        var end: () -> Void = {}

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        // Takes the press so the drag that follows is delivered here.
        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            guard let window, let content = window.contentView else { return }
            let width = AppState.clampSidebar(content.convert(event.locationInWindow, from: nil).x)
            resize(width)
        }

        override func mouseUp(with event: NSEvent) { end() }
    }
}

extension Theme {
    /// Clean's stage tone (`Theme.cleanStage` runs mint to cyan) as a status tone: an opportunity, never the warning tone.
    static let cleanTone = StatusTone(.systemCyan, darkText: 0.55, lightText: 0.55, darkFill: 0.18, lightFill: 0.14, lightLit: 0.35)
}
