#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Specimens of look v2's shared blocks, part B (task 07, BM4; Look v2 mock)
/// : the lane chart, the stepped bar, the ring hub, and
/// Large Files' chips, summary strip, group band and recognition slot (`LookV2BlocksLargeFilesSnapshot.swift`), and the Browsers page's
/// profile avatar and quit line (`LookV2BlocksBrowsersSnapshot.swift`). Each block on normal data
/// and on worst-case data (`-worst`): long names, huge numbers, zero, one part, a value that is not a number.
/// A scene is a render, not the running app.
extension Main {
    // Look v2 blocks B
    static let lookV2BlocksScenes: Set<SnapshotScene> = [.lookV2BlocksLanes, .lookV2BlocksLanesWorst, .lookV2BlocksBar, .lookV2BlocksBarWorst,
                                                         .lookV2BlocksHub, .lookV2BlocksHubWorst, .lookV2BlocksLargeFiles,
                                                         .lookV2BlocksLargeFilesWorst, .lookV2BlocksAvatar, .lookV2BlocksQuitLine]

    @MainActor static func renderLookV2Blocks(_ scene: SnapshotScene, to url: URL) async throws {
        let size = switch scene {
        case .lookV2BlocksHub, .lookV2BlocksHubWorst: NSSize(width: 980, height: 300)
        case .lookV2BlocksQuitLine: NSSize(width: 980, height: 330)
        case .lookV2BlocksAvatar: NSSize(width: 980, height: 520)
        case .lookV2BlocksLanes, .lookV2BlocksLanesWorst: NSSize(width: 980, height: 760)
        default: NSSize(width: 980, height: 900)
        }
        try await render(LookV2BlocksGallery(scene: scene).lookAppearance(), size: size, to: url)
    }
}

private struct LookV2BlocksGallery: View {
    let scene: Main.SnapshotScene

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s5) {
            switch scene {
            case .lookV2BlocksLanes: LookV2LaneSpecimen(worst: false)
            case .lookV2BlocksLanesWorst: LookV2LaneSpecimen(worst: true)
            case .lookV2BlocksBar: LookV2BarSpecimen(worst: false)
            case .lookV2BlocksBarWorst: LookV2BarSpecimen(worst: true)
            case .lookV2BlocksHub: LookV2HubSpecimen(worst: false)
            case .lookV2BlocksHubWorst: LookV2HubSpecimen(worst: true)
            case .lookV2BlocksLargeFilesWorst: LookV2LargeFilesSpecimen(worst: true)
            case .lookV2BlocksAvatar: LookV2AvatarSpecimen()
            case .lookV2BlocksQuitLine: LookV2QuitLineSpecimen()
            default: LookV2LargeFilesSpecimen(worst: false)
            }
        }
        .padding(LookFrame.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Look.page)
    }
}

/// A specimen's caption: what the block below shows.
struct LookV2SpecimenLabel: View {
    let text: String

    var body: some View { Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
}

/// Hand-made readings for the specimens: smooth series 10 s apart, ending at the sample clock.
@MainActor enum LookV2BlocksData {
    static let now = LookSample.now

    static func samples(seed: Double, base: Double, swing: Double, count: Int = 90) -> [(at: Date, value: Double)] {
        (0..<count).map { index in
            let t = Double(index)
            let value = base + swing * (sin(t / 7 + seed) * 0.6 + sin(t / 3.1 + seed * 2) * 0.4)
            return (now.addingTimeInterval(Double(index - count + 1) * 10), max(value, 0))
        }
    }

    static func line(_ samples: [(at: Date, value: Double)], ceiling: Double) -> LookLine {
        LookLine(runs: [samples], span: Double(max(samples.count - 1, 1)) * 10, newest: now, ceiling: ceiling)
    }

    nonisolated static let gigabyte = 1_000_000_000.0
    nonisolated static func gb(_ value: Double) -> String { ResourceFormat.fileBytes(UInt64(max(value, 0))) }
    nonisolated static func rate(_ value: Double) -> String { ResourceFormat.rate(value, unit: .bytes) }
}

// MARK: Lanes

private struct LookV2LaneSpecimen: View {
    let worst: Bool

    var body: some View {
        LookV2SpecimenLabel(text: worst ? "Lanes, worst case: critical, warning, unavailable, warming up, huge rates, a long line"
                                        : "Overview's three lanes on one time axis (mock .lanes, 60 pt charts)")
        LookLaneChart(lanes: worst ? Self.worstLanes : Self.overview, axis: ["15 min ago", "10", "5", "Now"], chartHeight: 60)
        LookV2SpecimenLabel(text: worst ? "One big lane, nothing recorded yet" : "A page's big lane (mock bigLane, 104 pt)")
        LookLaneChart(lanes: [worst ? Self.empty : Self.cpuBig], axis: ["1 h ago", "45", "30", "15", "Now"], chartHeight: 104)
    }

    private typealias Sample = LookV2BlocksData

    private static func percent(_ value: Double) -> String { ResourceFormat.percent(value) }

    private static func cpu(_ seed: Double, base: Double, figure: String, second: String, severity: Severity = .normal) -> LookLaneChart.Lane {
        let line = Sample.line(Sample.samples(seed: seed, base: base, swing: 12), ceiling: 100)
        return LookLaneChart.Lane(name: "CPU", symbol: "cpu", reading: LookReading(figure: figure, second: second, severity: severity, line: line),
                                  series: [.init(name: "CPU", line: line, tone: Theme.Look.cpu, format: percent)], unit: "%", open: {})
    }

    private static func memory(figure: String, second: String, severity: Severity = .normal) -> LookLaneChart.Lane {
        let line = Sample.line(Sample.samples(seed: 2, base: 15, swing: 2), ceiling: 24)
        return LookLaneChart.Lane(name: "Memory", symbol: "memorychip",
                                  reading: LookReading(figure: figure, second: second, severity: severity, line: line),
                                  series: [.init(name: "Memory", line: line, tone: Theme.Look.Ramp.memory(.main), format: { "\(ResourceFormat.decimal($0, digits: 1)) GB" })],
                                  unit: "GB", open: {})
    }

    private static func network(down: Double, up: Double, severity: Severity = .normal) -> LookLaneChart.Lane {
        let downs = Sample.samples(seed: 4, base: down, swing: down / 2), ups = Sample.samples(seed: 7, base: up, swing: up / 2)
        let ceiling = LookLine.networkCeiling([downs, ups])
        let unit = Sample.rate(down).split(separator: " ").last.map(String.init)
        let figure = { (rate: Double) in Sample.rate(rate).split(separator: " ").first.map(String.init) ?? "—" }
        return LookLaneChart.Lane(name: "Network", symbol: "network", reading: LookReading(severity: severity), series: [
            .init(name: "Download", line: Sample.line(downs, ceiling: ceiling), tone: Theme.Look.download, format: Sample.rate,
                  symbol: "arrow.down", figure: figure(down)),
            .init(name: "Upload", line: Sample.line(ups, ceiling: ceiling), tone: Theme.Look.upload, format: Sample.rate,
                  symbol: "arrow.up", figure: figure(up)),
        ], unit: unit)
    }

    private static var overview: [LookLaneChart.Lane] { [
        cpu(1, base: 34, figure: "36", second: "12 cores"),
        memory(figure: "15.2", second: "of 24 GB"),
        network(down: 12_400_000, up: 1_200_000),
    ] }

    private static var worstLanes: [LookLaneChart.Lane] { [
        cpu(1, base: 92, figure: "100", second: "12 cores · every core busy for 14 minutes and counting", severity: .critical),
        memory(figure: "23.9", second: "of 24 GB · pressure warning · swap 12.4 GB", severity: .warning),
        network(down: 987_654_321, up: 456_789_012, severity: .warning),
        LookLaneChart.Lane(name: "Disk", symbol: "internaldrive", reading: LookReading(unavailable: true), series: [
            .init(name: "Disk", line: .empty, tone: Theme.Look.storage, format: percent)]),
        LookLaneChart.Lane(name: "A reading with a very long name that must not push its chart", symbol: "gauge.with.dots.needle.33percent",
                           reading: LookReading(), series: [.init(name: "Long", line: .empty, tone: Theme.Look.cpu, format: percent)]),
    ] }

    private static var cpuBig: LookLaneChart.Lane {
        let line = Sample.line(Sample.samples(seed: 3, base: 40, swing: 20, count: 360), ceiling: 100)
        return LookLaneChart.Lane(name: "Usage", symbol: "cpu", reading: LookReading(figure: "42", second: "of 12 cores", line: line),
                                  series: [.init(name: "CPU", line: line, tone: Theme.Look.cpu, format: percent)], unit: "%")
    }

    private static var empty: LookLaneChart.Lane {
        LookLaneChart.Lane(name: "Usage", symbol: "cpu", reading: LookReading(second: "Collecting data…"),
                           series: [.init(name: "CPU", line: .empty, tone: Theme.Look.cpu, format: percent)])
    }
}

// MARK: Stepped bar

private struct LookV2BarSpecimen: View {
    let worst: Bool

    private typealias Sample = LookV2BlocksData

    var body: some View {
        if worst {
            bar("One part only", LookSteps(parts: [.init(name: "Package Caches", value: 3.2 * Sample.gigabyte)], tones: .action))
            bar("Nothing ticked: all of it is the unselected rest", LookSteps(parts: [], tones: .action,
                                                                             rest: .init(name: "Not selected", value: 4.1 * Sample.gigabyte)))
            bar("Nothing at all", LookSteps(parts: [], tones: .action))
            bar("Twelve parts with long names, huge figures, a tiny one, a zero and a value that is not a number",
                LookSteps(parts: Self.many, tones: .action, rest: .init(name: "Not selected", value: 120_000 * Sample.gigabyte),
                          more: { "\($0) more categories" }), lit: "7 more categories")
            bar("Storage Explorer: nine folders, hues past the fourth are idle", LookSteps(parts: Self.folders(9), tones: .folders), lit: "Library")
        } else {
            bar("Smart Clean: three ticked in the action steps, the rest as track (LV-S3)",
                LookSteps(parts: Self.ticked(3), tones: .action, rest: .init(name: "Not selected", value: 1.3 * Sample.gigabyte)), lit: "Homebrew")
            bar("Smart Clean: seven ticked, the smallest four as one part",
                LookSteps(parts: Self.ticked(7), tones: .action, rest: .init(name: "Not selected", value: 0.4 * Sample.gigabyte),
                          more: { "\($0) more categories" }), lit: "4 more categories")
            bar("Memory's breakdown: steps of its ramp, macOS as idle (LV-C2)",
                LookSteps(parts: [.init(name: "Apps", value: 9.8), .init(name: "Agents", value: 1.6), .init(name: "Compressed", value: 1.2)],
                          tones: .ramp(.memory), rest: .init(name: "macOS", value: 2.2), restTone: Theme.Look.idle),
                format: { "\(ResourceFormat.decimal($0, digits: 1)) GB" })
            bar("Storage Explorer: a hue per folder, Other idle (LV-C5)",
                LookSteps(parts: Self.folders(4), tones: .folders, rest: .init(name: "Other", value: 31 * Sample.gigabyte), restTone: Theme.Look.idle))
        }
    }

    private func bar(_ label: String, _ steps: LookSteps, lit: String? = nil, format: @escaping (Double) -> String = Sample.gb) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            LookV2SpecimenLabel(text: label)
            // The legend reads the same parts; a lit part shows the hover tooltip the pointer would.
            LookSteppedBar(steps: steps, format: format, lit: .constant(lit), spoken: label)
                .padding(.top, lit == nil ? 0 : Theme.Space.s6 + Theme.Space.s3)
            LookLegend(items: LookSteppedBar.legend(steps, format: format), lit: .constant(lit))
        }
        .padding(Theme.Space.card)
        .lookCard()
    }

    private static func ticked(_ count: Int) -> [LookSteps.Part] {
        let all: [(String, Double)] = [("Package Caches", 1.24), ("Homebrew", 0.81), ("AI & Automation", 0.62), ("Old Downloads", 0.33),
                                       ("Chat & Streaming", 0.18), ("App Caches", 0.07), ("Logs & Crash Reports", 0.01)]
        return all.prefix(count).map { LookSteps.Part(name: $0.0, value: $0.1 * Sample.gigabyte) }
    }

    private static let many: [LookSteps.Part] = (1...12).map { index in
        let value: Double = switch index {
        case 1: 987_654 * Sample.gigabyte
        case 11: 0
        case 12: .nan
        default: Double(13 - index) * 0.37 * Sample.gigabyte
        }
        return LookSteps.Part(name: "A category with a long name, number \(index)", value: index == 10 ? 0.000_01 * Sample.gigabyte : value)
    }

    private static func folders(_ count: Int) -> [LookSteps.Part] {
        let all: [(String, Double)] = [("Library", 84), ("Developer", 61), ("Movies", 40), ("Downloads", 22), ("Documents", 12),
                                       ("Pictures", 9), ("Music", 4), ("Desktop", 2), ("Public", 0.4)]
        return all.prefix(count).map { LookSteps.Part(name: $0.0, value: $0.1 * Sample.gigabyte) }
    }
}

// MARK: Ring hub

private struct LookV2HubSpecimen: View {
    let worst: Bool

    var body: some View {
        LookV2SpecimenLabel(text: worst ? "Hub, worst case: scanning 0, cleaning done 100%, a share that is not a number, a share past 1"
                                        : "Smart Clean's hub: idle, scanning, cleaning, done, done with nothing freed (`paintbrush.pointed` stands in for the broom, task 06b)")
        HStack(alignment: .top, spacing: Theme.Space.s6) {
            ForEach(Array(phases.enumerated()), id: \.offset) { _, item in
                VStack(spacing: Theme.Space.s3) {
                    LookRingHub(phase: item.1, spoken: "Smart Clean", symbol: "paintbrush.pointed")
                    LookV2SpecimenLabel(text: item.0)
                }
            }
        }
    }

    private var phases: [(String, LookRingHub<LookRingSymbol>.Phase)] {
        worst ? [("Scanning 0%", .scanning(0)), ("Cleaning 100%", .cleaning(1)), ("Cleaning NaN", .cleaning(.nan)), ("Scanning 150%", .scanning(1.5))]
            : [("Idle", .idle), ("Scanning 40%", .scanning(0.4)), ("Cleaning 62%", .cleaning(0.62)), ("Done", .done(freed: true)),
               ("Done, nothing", .done(freed: false))]
    }
}
#endif
