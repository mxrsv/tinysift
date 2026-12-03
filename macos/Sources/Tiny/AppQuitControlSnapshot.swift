#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The `app-quit-control` scene (UR-X1): the shared Quit control in both faces, with a short and a very long app name, with the label the
/// sentence's own name allows (`Quit` alone) and with no running app behind it. Nothing is clicked: no Quit is ever sent.
extension Main {
    static let appQuitControlScenes: Set<SnapshotScene> = [.appQuitControl]

    @MainActor static func renderAppQuitControl(markers: URL, to url: URL) async throws {
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        let long = "An application whose name is far too long for one line of a detail card"
        func group(_ name: String) -> AppGroup { AppGroup(id: name, name: name, bundlePath: "/Applications/\(name).app", members: []) }
        let view = VStack(alignment: .leading, spacing: Theme.Space.s6) {
            specimen("Card face, in a detail card's width (250 pt)") {
                AppQuitButton(name: "Discord", group: group("Discord"), actions: actions)
                AppQuitButton(name: long, group: group(long), actions: actions)
                AppQuitButton(name: "Discord", group: nil, actions: actions)
            }
            .frame(width: LookDetailCard<EmptyView, EmptyView>.minimumWidth)
            specimen("Pill face, beside a sentence that names the app") {
                HStack(spacing: Theme.Space.s2) {
                    Text("Quit Google Chrome to scan Browser Caches.").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                    AppQuitButton(name: "Google Chrome", group: group("Google Chrome"), actions: actions, face: .pill, namesApp: true).fixedSize()
                }
                HStack(spacing: Theme.Space.s2) {
                    Text("Pill face with the app named on it").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                    AppQuitButton(name: "Xcode", group: group("Xcode"), actions: actions, face: .pill).fixedSize()
                    AppQuitButton(name: long, group: group(long), actions: actions, face: .pill).frame(maxWidth: 300)
                    AppQuitButton(name: "Xcode", group: nil, actions: actions, face: .pill).fixedSize()
                }
            }
        }
        .padding(LookFrame.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lookAppearance()
        .lookPanel(cornerRadius: WindowLayout.panelRadius)
        .background { WindowShell() }
        try await render(view, size: NSSize(width: 760, height: 420), to: url)
        print("Rendered \(SnapshotScene.appQuitControl.rawValue) to \(url.path)")
    }

    @MainActor private static func specimen<Content: View>(_ caption: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            content()
        }
    }
}
#endif
