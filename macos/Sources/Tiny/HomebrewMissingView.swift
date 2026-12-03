import AppKit
import SwiftUI

/// Get apps and Updates without Homebrew, on the Apps stage (A8): one round object
/// carrying the download symbol, why the tabs are empty, Check Again as the forward action and a link to brew.sh. TinySift never
/// installs Homebrew itself; Uninstall and Quit still work, and the caption says so.
struct HomebrewMissingView: View {
    private static let brewSite = URL(string: "https://brew.sh")!

    /// A check is running, so Check Again waits.
    var checking = false
    let checkAgain: () -> Void

    var body: some View {
        Stage(tone: Theme.appsStage) {
            CaskStageObject(symbol: "arrow.down.to.line")
            StageCopy(title: CaskCopy.missingTitle, text: CaskCopy.missingText).padding(.top, StageSpacing.object)
            HStack(spacing: Theme.Space.s3) {
                Button(CaskCopy.checkAgain, action: checkAgain).buttonStyle(ForwardButtonStyle(symbol: "arrow.clockwise")).disabled(checking)
                Button(CaskCopy.openBrewSite) { NSWorkspace.shared.open(Self.brewSite) }.buttonStyle(PillButtonStyle())
                    .help("Open brew.sh in your browser")
            }
            .padding(.top, StageSpacing.actions)
            StageCaption(CaskCopy.missingCaption)
        }
    }
}
