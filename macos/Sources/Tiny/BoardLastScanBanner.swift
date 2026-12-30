import SwiftUI

// The line over a sheet's list from a scan before this launch (spec 2026-12-13-widget-board, D353).
//
// Public API
//   BoardLastScanBanner(age:) { button }   a clock, `Results from 2 days ago`, what to do, and the sheet's Scan Again

struct BoardLastScanBanner<Action: View>: View {
    let age: String
    /// Why Scan Again cannot act now, in the second line's place (D152).
    var held: String?
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "clock").font(.icon(.medium)).foregroundStyle(Theme.Look.Board.value).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(LastScanLook.bannerTitle(age)).font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value)
                Text(held ?? LastScanLook.bannerText).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.s3)
            action
        }
        .padding(.horizontal, BoardLayout.sheetCard)
        .padding(.vertical, Theme.Space.s2)
        .background(Theme.Look.Board.button, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
