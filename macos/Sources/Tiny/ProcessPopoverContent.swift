import SwiftUI

/// PO2 inside the shared frame: an app or a process, with the opening page's measure leading. On CPU a 5-minute strip with the
/// one-core line follows the lead; the other measure takes one line; then the facts and the busiest or largest processes.
struct ProcessPopoverContent: View {
    let model: ProcessPopoverModel
    let icon: StatsRowIcon
    /// The group's 5-minute CPU series; drawn only when CPU leads.
    var cpuSeries: ResourceSeries?
    var ended = false
    let perform: (PopoverAction) -> Void

    var body: some View {
        DetailPopoverFrame(title: model.title, kind: model.kind, actions: model.actions, ended: ended, perform: perform) {
            StatsRowIconView(icon: icon, size: 26)
        } content: {
            PopoverLeadView(figure: model.figure, unit: model.unit, stats: model.stats)
            // The lead takes the hue of the measure it shows (open question 17), wherever the popover opens from.
            if model.lead == .cpu, let cpuSeries { FiveMinuteStrip(series: cpuSeries, oneCore: true).readingHue(.cpu) }
            PopoverRuledLine(label: model.other.label, value: model.other.value)
            PopoverFacts(items: model.facts)
            if !model.children.isEmpty { PopoverList(items: model.children, more: model.moreChildren) }
        }
    }
}
