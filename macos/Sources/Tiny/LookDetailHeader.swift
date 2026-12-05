import SwiftUI

/// The head of a detail card (mock `dd-hd`): the item's icon, its name in `subfigure` on two lines at most (NL-F84), then what the page
/// puts under it (a size, a `Running` chip); a hairline under it.
struct LookDetailHeader<Icon: View, Below: View>: View {
    let name: String
    @ViewBuilder var icon: Icon
    @ViewBuilder var below: Below
    @Environment(\.lookDetailCompact) private var compact

    var body: some View {
        // Compact (mock `.ins .hd2`, index.html:398-399): the tile and the name side by side, the size and state on one quiet line
        // under the name, no rule under the head.
        HStack(spacing: compact ? Theme.Space.s3 : Theme.Space.s4) {
            icon
            VStack(alignment: .leading, spacing: compact ? 0 : Theme.Space.s1) {
                Text(name).font(.scaled(.groupTitle, .title)).lineLimit(2).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                if compact {
                    HStack(spacing: Theme.Space.s2) { below }.font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
                } else {
                    below
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.bottom, compact ? 0 : Theme.Space.s4)
        .overlay(alignment: .bottom) { if !compact { LookHairline() } }
        .accessibilityElement(children: .combine)
    }
}

/// A detail card's facts (mock `dd-kvs`): one `LookFact` a line, with a hairline under them.
struct LookFacts<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.lookDetailCompact) private var compact

    var body: some View {
        // Compact (mock `.kv`, index.html:402-403): 12 above and below, no rule under the facts.
        VStack(alignment: .leading, spacing: Theme.Space.s2) { content }
            .padding(.vertical, compact ? Theme.Space.s3 : Theme.Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { if !compact { LookHairline() } }
    }
}

/// A labelled fact in a detail card: `Last used`, `Install source`, `Version`, `App path` (NL-F42). The label sits in a fixed column in
/// `ink3`, the value beside it, and an optional control after it (the path's copy button).
struct LookFact<Value: View, Accessory: View>: View {
    let label: String
    @ViewBuilder var value: Value
    @ViewBuilder var accessory: Accessory
    @Environment(\.lookDetailCompact) private var compact

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            // Compact (mock `.kv`): a 92 pt label column in 10.8, the value Regular.
            Text(label).font(compact ? .scaled(.second) : nil).foregroundStyle(Theme.Look.ink3)
                .frame(width: compact ? Theme.LookSize.factLabelCompact : Theme.LookSize.factLabel, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            value.fontWeight(compact ? .text : .value).foregroundStyle(Theme.Look.ink).frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            accessory
        }
        .font(.scaled(.base))
    }
}

extension LookFact where Accessory == EmptyView {
    init(label: String, @ViewBuilder value: () -> Value) {
        self.init(label: label, value: value) { EmptyView() }
    }
}

/// A paragraph in a detail card under its facts (mock `dd-ab`): `About this app` with its text, or a note in a state's colour (the
/// Updates card's `warning` note, NL-F44).
struct LookDetailText: View {
    var title: String?
    let text: String
    var tone: Color?
    @Environment(\.lookDetailCompact) private var compact

    var body: some View {
        // Compact (mock `.ins p`, index.html:405): a note in 10.8, quiet, 9 under what is above it.
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if let title { Text(title).font(.scaled(.groupTitle, .title)).accessibilityAddTraits(.isHeader) }
            Text(text).font(compact ? .scaled(.second) : .scaled(.base)).foregroundStyle(tone ?? (compact ? Theme.Look.ink3 : Theme.Look.ink2))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, compact ? Theme.Space.s2 : Theme.Space.s4)
    }
}

/// The new look's 1 pt `hairline`, across its container.
struct LookHairline: View {
    var body: some View { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
}

private struct LookDetailCompactKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// A detail card in look v2's compact form (`LookDetailCard(compact:)`): its head, facts and notes draw the mock's `.ins` sizes.
    var lookDetailCompact: Bool {
        get { self[LookDetailCompactKey.self] }
        set { self[LookDetailCompactKey.self] = newValue }
    }
}
