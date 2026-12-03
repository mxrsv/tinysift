import SwiftUI

/// Get apps and Updates while their list is read, and when it could not be read, on the Apps stage (states the approved mock did
/// not draw). The same round object as No Homebrew carries the tab's symbol; reading adds a bare spinner under the title and a
/// caption, failing swaps in the warning symbol, the message in the core's words and Try Again as the forward action.
struct CaskListStage: View {
    enum Phase {
        case loading
        /// The state's message: what went wrong and what to do, never naming the list (the title does).
        case failed(String)
    }

    let tab: AppsTab
    let phase: Phase
    /// Try Again; ignored while reading.
    var retry: () -> Void = {}

    var body: some View {
        Stage(tone: Theme.appsStage) {
            switch phase {
            case .loading:
                CaskStageObject(symbol: tab.symbol)
                StageCopy(title: CaskCopy.listLoadingTitle(tab)).padding(.top, StageSpacing.object)
                CaskSpinner().padding(.top, StageSpacing.actions)
                StageCaption(CaskCopy.listLoadingCaption)
            case .failed(let message):
                CaskStageObject(symbol: "exclamationmark.triangle", tint: Theme.warning.text)
                StageCopy(title: CaskCopy.listFailedTitle(tab), text: message).padding(.top, StageSpacing.object)
                Button(CaskCopy.tryAgain, action: retry).buttonStyle(ForwardButtonStyle(symbol: "arrow.clockwise"))
                    .padding(.top, StageSpacing.actions)
            }
        }
    }
}
