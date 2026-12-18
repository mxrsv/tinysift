import SwiftUI

/// The marks a CLEAN sidebar row draws for its feature's work (SR1, SD28): the
/// system's loading spinner while it runs, with the count of its jobs from two (SD23); neutral ink, orange only for a failure.
struct SidebarRunningMark: View {
    var count = 1

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            // The small spinner at the row's 13 pt text size: the mini one reads as a speck beside the name.
            ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 14, height: 14)
            if count > 1 { Text("\(count)").font(.scaled(.caption)).numerals().foregroundStyle(Theme.textMuted) }
        }
        .accessibilityHidden(true)
    }
}



/// The orange triangle of a job that failed while another page was open (SD19); the words live on the page.
struct SidebarFailedMark: View {
    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(.icon(.small)).foregroundStyle(Theme.warning.lit).accessibilityHidden(true)
    }
}
