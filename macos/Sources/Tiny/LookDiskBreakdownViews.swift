import SwiftUI

struct LookDiskStrip: View {
    let strip: LookDiskRows.Strip

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            cell("Used", strip.used, mark: AnyView(LookSwatch(color: Theme.Look.idle)))
            cell("Measured", strip.measured, mark: AnyView(LookSwatch(color: LookFolderHues.color(rank: 0) ?? Theme.Look.idle)), atLeast: strip.atLeast)
            cell("Not measured", strip.notMeasured, mark: strip.warning
                 ? AnyView(Image(systemName: "exclamationmark.circle").font(.icon(.micro)).foregroundStyle(Theme.Look.warning))
                 : AnyView(LookSwatch(color: Theme.Look.hatch, hatched: true)))
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
        .padding(.top, Theme.Space.s1)
    }

    private func cell(_ label: String, _ bytes: UInt64?, mark: AnyView, atLeast: Bool = false) -> some View {
        let parts = bytes.map { StorageText.split(ResourceFormat.fileBytes($0)) }
        return VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(spacing: Theme.Space.s1) {
                mark
                Text(label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                if let parts {
                    if atLeast { Text("at least").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
                    Text(parts.number).font(.scaled(.figure, .value)).numerals()
                    Text(parts.unit).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                } else {
                    ProgressView().progressViewStyle(.circular).controlSize(.small).accessibilityLabel("Measuring")
                }
            }
            .frame(height: Theme.LookSize.control, alignment: .leading)
        }
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Look.stripe)
        .accessibilityElement(children: .combine)
    }
}
