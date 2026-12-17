import SwiftUI

// The quit line (B12, R6; task 08; look v2 BM4). Mock
// `runGate`, `extra.css` `.g.gate`: while a browser runs its page still shows
// what it holds, and this card above the parts says why nothing can be ticked: "<Browser> is open", then the quiet "Quit <Browser> to
// clean it." Its quiet `Quit <Browser>…` button asks the app's own Quit confirmation (`ActionState.request(app:)`, like ⌘Q, never
// Force Quit): the app quits a browser only after that yes (owner, 2026-11-23). Off with its reason as the tooltip when the app cannot
// name the one running copy, or another change runs; off with `Quitting…` as its tooltip while its own quit is asked or waits, the
// window's action line saying so too (its title never changes, so the line never shifts). The warning state icon in the warning
// colour leads it (the mock's icon table `warn`, the floating notice's), on the card every group of the page sits on. A long name
// wraps: the line is read whole, never cut.
//
// Public API
//   LookQuitLine(browser:quit:)   the card, `browser` the short name the page uses (`Chrome`, `Microsoft Edge`), `quit` its button
//   LookQuitLine.Quit             the button's state: the action, or why it is off, and whether its own quit runs
//   LookQuitLine.title(browser:)  its first line; `detail(browser:)` its second; `button(browser:)` the button's title

struct LookQuitLine: View {
    struct Quit {
        /// Why the browser cannot be quit from here now; nil when it can.
        var reason: String?
        /// This browser's own quit is asked or waits for it to exit.
        var quitting = false
        let action: () -> Void
    }

    let browser: String
    var quit: Quit?

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: Self.mark.symbol).font(.icon(.medium, .value)).foregroundStyle(Self.mark.color)
                .accessibilityLabel(Self.mark.spoken)
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.title(browser: browser)).font(.scaled(.base)).foregroundStyle(Theme.Look.ink)
                Text(Self.detail(browser: browser)).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let quit {
                LookButton(title: Self.button(browser: browser), action: quit.action)
                    .fixedSize()
                    .disabled(quit.quitting || quit.reason != nil)
                    .help(quit.quitting ? "Quitting \(browser)…" : quit.reason ?? Self.button(browser: browser))
            }
        }
        .padding(.horizontal, Theme.Space.card).padding(.vertical, Theme.Space.s2)
        .lookCard()
    }

    static let mark = LookFloatingNotice.Mark.warning

    static func title(browser: String) -> String { "\(browser) is open" }

    static func detail(browser: String) -> String { BrowsersCopy.quitToClean(browser) }

    static func button(browser: String) -> String { "Quit \(browser)…" }
}
