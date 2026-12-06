import AppKit
import SwiftUI

// The welcome page's two previews (LG-U10, LG-U12, I5 as revised): the main window's
// top-left corner (sidebar, page header, the first two reading cards, the top of `Top Processes`) drawn live from the app's own blocks
// on sample readings, zoomed as the approved mock zooms it, over a backdrop. Live, not a still image: an offscreen render cannot draw
// glass (it draws the tints flat), and the scenes' fixtures are not in a release build, so a picture would show Liquid Glass without
// its glass. Each preview sets its own `lookMaterial`; the glass one bends the backdrop behind it, as the window bends the desktop.
//
// Public API
//   WelcomeLookPreview(look:backdrop:)   one preview, the window corner in `look` over `backdrop`, at `WelcomeLookLayout.preview`
//   WelcomeLookBackdrop                  what is behind the window: the person's desktop picture, or one drawn from tokens
//   LookSample                           the scenes' sample Mac readings (`NewLookFixture` reads them too)

/// The previews' sizes, in points.
@MainActor enum WelcomeLookLayout {
    /// A preview on the page, as the mock draws it.
    static let preview = CGSize(width: 360, height: 246)
    /// The window the corner is cut from: the smallest the app opens at, so its cards are as narrow as the mock's.
    static let window = CGSize(width: WindowLayout.minimumWidth, height: WindowLayout.minimumHeight)
    /// The desktop showing above and left of the window, in window points (the mock's 10 and 16 px).
    static let margin = CGSize(width: Theme.Space.s3, height: Theme.Space.s4)
    /// The titlebar's safe area over the window's content (`.hiddenTitleBar`).
    static let titlebar: CGFloat = 32
    /// The window's corner: concentric with the content panel inside it.
    static let windowRadius = WindowLayout.panelRadius + WindowLayout.panelInset

    /// The width of a reading card in the window's top row, as `LookColumns` shares it out.
    static var cardWidth: CGFloat {
        let shares: [CGFloat] = [1, 1, 1, LookOverviewLayout.networkShare]
        let inner = window.width - AppState.defaultSidebarWidth - WindowLayout.panelInset - 2 * LookFrame.side
        return (inner - CGFloat(shares.count - 1) * LookFrame.gap) / shares.reduce(0, +)
    }

    /// The zoom: the corner from the desktop margin to just past the second card fills the preview's width.
    static var scale: CGFloat {
        let corner = margin.width + AppState.defaultSidebarWidth + LookFrame.side + 2 * cardWidth + 2 * LookFrame.gap
        return preview.width / corner
    }
}

/// What the window sits on in a preview.
enum WelcomeLookBackdrop: Equatable {
    /// The person's desktop picture, already read and scaled down.
    case picture(NSImage)
    /// Drawn from the app's colour tokens: no desktop picture could be read quietly, and in scene renders.
    case drawn

    /// The current desktop picture when it is a still image that can be read without a privacy prompt, scaled to `pixels` on its long
    /// side, off the main actor; `drawn` otherwise. Never bundles or copies a picture.
    @MainActor static func current(pixels: Int = 1200) async -> Self {
        guard let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen), url.isFileURL,
              FirstRunLook.quietlyReadable(url.path, home: NSHomeDirectory()) else { return .drawn }
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
                                            kCGImageSourceCreateThumbnailWithTransform: true]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }.value
        return image.map { .picture(NSImage(cgImage: $0, size: .zero)) } ?? .drawn
    }
}

/// One preview: the backdrop, and on it the window's corner in `look`, zoomed and cut to the preview's frame.
struct WelcomeLookPreview: View {
    let look: AppLook
    let backdrop: WelcomeLookBackdrop

    var body: some View {
        let scale = WelcomeLookLayout.scale
        let window = WelcomeLookLayout.window
        ZStack(alignment: .topLeading) {
            WelcomeLookBackdropView(backdrop: backdrop)
            WelcomeLookWindow()
                .frame(width: window.width, height: window.height)
                .clipShape(RoundedRectangle(cornerRadius: WelcomeLookLayout.windowRadius))
                .overlay { RoundedRectangle(cornerRadius: WelcomeLookLayout.windowRadius).strokeBorder(Theme.Look.border) }
                .shadow(color: Theme.Look.shadow, radius: Theme.Space.s5, y: Theme.Space.s2)
                .offset(x: WelcomeLookLayout.margin.width, y: WelcomeLookLayout.margin.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: WelcomeLookLayout.preview.width, height: WelcomeLookLayout.preview.height, alignment: .topLeading)
                .environment(\.lookMaterial, look == .liquidGlass ? .glass : .solid)
        }
        .frame(width: WelcomeLookLayout.preview.width, height: WelcomeLookLayout.preview.height)
        .clipped()
        // A picture: nothing in it answers the pointer, takes focus or speaks; the preview's own control does.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WelcomeLookBackdropView: View {
    let backdrop: WelcomeLookBackdrop

    var body: some View {
        switch backdrop {
        case .picture(let image): Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        case .drawn:
            ZStack {
                LinearGradient(colors: [Theme.Look.dataDeep, Theme.Look.memory, Theme.Look.parts[3]], startPoint: .topLeading,
                               endPoint: .bottomTrailing)
                RadialGradient(colors: [Theme.Look.parts[2], .clear], center: .topLeading, startRadius: 0,
                               endRadius: WelcomeLookLayout.preview.width)
            }
        }
    }
}

/// The window, drawn as `ProcessesView` draws it on Overview, from the same blocks, on sample readings. Only its top-left corner shows.
private struct WelcomeLookWindow: View {
    var body: some View {
        HStack(spacing: 0) {
            WelcomeLookSidebar()
            VStack(alignment: .leading, spacing: 0) {
                LookPageHeader(title: "Overview") {
                    LookAttentionLine(attention: LookAttention([])) { _ in }
                } controls: {
                    EmptyView()
                }
                LookColumns(shares: [1, 1, 1, LookOverviewLayout.networkShare], spacing: LookFrame.gap) {
                    LookReadingCard(symbol: "cpu", label: "CPU", reading: LookSample.cpu, color: Theme.Look.data,
                                    format: { ResourceFormat.percent($0) })
                    LookReadingCard(symbol: "memorychip", label: "Memory", reading: LookSample.memory, color: Theme.Look.memory,
                                    format: { ResourceFormat.bytes($0) })
                    Color.clear
                    Color.clear
                }
                .frame(height: LookReadingCard<LookReadingFigure>.height)
                // The top of `Top Processes`: its title, as `LookTable` draws it.
                Text("Top Processes").font(.scaled(.heading, weight: .medium)).lineLimit(1)
                    .padding(Theme.Space.s5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .lookCard()
                    .padding(.top, LookFrame.underTop)
            }
            .padding(.horizontal, LookFrame.side)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .lookPanel(cornerRadius: WindowLayout.panelRadius)
            .padding([.top, .trailing, .bottom], WindowLayout.panelInset)
        }
        .padding(.top, WelcomeLookLayout.titlebar)
        .background { WindowShell() }
        // A picture of a window inside this one: its shell's glass must bend the backdrop, never make this window transparent.
        .environment(\.shellShowsDesktop, false)
        .environment(\.lookActive, true)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(Theme.text)
    }
}

/// The sidebar as `Sidebar` lays it out with the card navigation, Overview picked, on the sample readings.
private struct WelcomeLookSidebar: View {
    var body: some View {
        VStack(alignment: .leading, spacing: SidebarLayout.blockSpacing) {
            SidebarBrand()
                .padding(.horizontal, Theme.Space.s3).padding(.top, Theme.Space.s4)
            VStack(alignment: .leading, spacing: SidebarLayout.listSpacing) {
                SidebarSearchFace()
                SidebarSectionStack(listed: NavigationSections.listed.filter { $0 != .battery }) { screen in
                    SidebarRowFace(glyph: screen.glyph, title: screen == .memory ? NewLookPage.memoryTitle : screen.navigationTitle,
                                   value: LookSample.sidebarValues[screen], mark: LookSample.sidebarMarks[screen], severity: .normal,
                                   selected: screen == .overview, tone: Theme.Look.pageTile(screen))
                }
            }
        }
        .padding([.top, .horizontal], SidebarLayout.edge)
        .frame(width: AppState.defaultSidebarWidth, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The sample Mac of the scenes: 12 cores, 24 GB, 20 minutes of history at the record's 10 s pace, ending at a fixed time.
@MainActor enum LookSample {
    static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 13, minute: 22)) ?? Date()
    static let gibibyte = Double(1 << 30)

    /// `minutes` of CPU and memory readings, in waves around 36% and 14.8 GB.
    static func record(minutes: Int) -> MachineRecord {
        var record = MachineRecord()
        let steps = minutes * 6
        for step in 0...max(steps, 0) where minutes > 0 {
            let at = now.addingTimeInterval(Double(step - steps) * MachineRecord.sampleInterval)
            let wave = sin(Double(step) / 7)
            record.append(MachineSample(at: at, cpu: 34 + 6 * wave, memoryUsed: UInt64((14.6 + 0.4 * wave) * gibibyte)))
        }
        return record
    }

    static func cpu(_ record: MachineRecord, history: LookHistory) -> LookReading {
        let span = history.drawnSpan(for: .hour)
        return LookReading(figure: "36%", second: "4.3 of 12 cores",
                           line: LookLine(runs: record.runs(last: span) { $0.cpu }, span: span, newest: history.newest, ceiling: 100))
    }

    static func memory(_ record: MachineRecord, history: LookHistory) -> LookReading {
        let span = history.drawnSpan(for: .hour)
        return LookReading(figure: "61%", second: "14.8 of 24 GB",
                           line: LookLine(runs: record.runs(last: span) { sample in sample.memoryUsed.map { Double($0) } }, span: span,
                                          newest: history.newest, ceiling: 24 * gibibyte))
    }

    private static let twenty = record(minutes: 20)
    static let cpu = cpu(twenty, history: LookHistory(twenty))
    static let memory = memory(twenty, history: LookHistory(twenty))

    /// The sidebar's readings on the scenes' Mac (`NewLookPageFixture`): CPU, memory pressure, the network's two rates, the agents at
    /// work, and Smart Clean's last scan.
    static let sidebarValues: [AppState.Screen: String] = [
        .cpu: "36%", .memory: "Normal", .network: ResourceFormat.rate(14_500_000, unit: .bytes), .agents: "3 working",
    ]
    static let sidebarMarks: [AppState.Screen: SidebarMark] = [.smartClean: .result(CleanSizeMark.atLeast.write(CleanCopy.bytes(4_380_000_000)))]
}
