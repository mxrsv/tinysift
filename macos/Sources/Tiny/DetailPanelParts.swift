
import AppKit
import SwiftUI

/// A listening port as a chip that opens it in the browser (PO3).
struct PortChip: View {
    let port: UInt16

    @ViewBuilder var body: some View {
        LookChip(text: ":\(port) ↗", mono: true)
            .statsActivatable(cornerRadius: Theme.Radius.row, focusTint: Theme.Look.hover) { openInBrowser() }
            .accessibilityLabel("Open port \(port) in the browser")
    }

    private func openInBrowser() {
        if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
    }
}

