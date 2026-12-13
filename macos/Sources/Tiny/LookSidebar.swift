import SwiftUI

// The sidebar: a floating card inset from the window, radius 14, `group` in Default and glass with a lit rim on
// Liquid Glass; its top row holds the window buttons (placed by `LookWindowChrome`) and Hide Sidebar; then Search,
// the Monitor and Clean sections and the foot. The logo sits under the top row.
//
// Public API
//   LookSidebar(state:)      the card in its column: `state.sidebarWidth` wide, the card inset `LookWindowLayout.cardInset` from the
//                            window's edges; the page's own margin is the gap after it; the card's trailing edge is the resize handle

struct LookSidebar: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The window buttons sit over this row's leading end (`LookWindowLayout.buttonsInCard`).
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                // The board's way home while a tile's page is open (spec 2026-12-13-widget-board, step 2).
                if WidgetBoardSwitch.isOn { BoardBackButton(state: state) }
                LookSidebarToggle(state: state)
            }
            .frame(height: LookWindowLayout.topRow)
            .padding(.trailing, LookWindowLayout.topRowTrailing)
            .background { LookWindowDragArea() }
            .padding(.bottom, LookWindowLayout.underTopRow)
            SidebarLogo()
                .padding(.horizontal, LookWindowLayout.topRowLeading).padding(.bottom, Theme.Space.s3)
            if state.shows(.search) { SidebarSearchButton(state: state).padding(.bottom, Theme.Space.s1) }
            // The list scrolls when the window is too low, so the foot stays.
            ScrollView { SidebarSectionList(state: state) }
                .scrollIndicators(.never)
                .frame(maxHeight: .infinity, alignment: .top)
            SidebarRail()
        }
        .padding(.top, LookWindowLayout.cardTop).padding(.horizontal, LookWindowLayout.cardSide).padding(.bottom, LookWindowLayout.cardSide)
        .frame(maxHeight: .infinity)
        .lookSurface(.shell(.sidebar), in: RoundedRectangle(cornerRadius: LookWindowLayout.cardRadius))
        // The sidebar's controls may be glass on Liquid Glass, as the toolbar's (mock `:is(.ntb,.nmenu,.nsb) .nc`).
        .environment(\.lookGlassControls, true)
        .padding([.leading, .top, .bottom], LookWindowLayout.cardInset)
        .frame(width: state.sidebarWidth)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .trailing) {
            SidebarResizeHandle { state.sidebarWidth = $0 } end: {
                UserDefaults.standard.set(Double(state.sidebarWidth), forKey: AppState.sidebarWidthKey)
            }
            .frame(width: LookWindowLayout.cardInset)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar navigation")
    }
}
