import SwiftUI

/// Apps loading on the stage (waiting-states spec, W5): real app icons appear on two interleaved half-ellipses around
/// the title as `AppBundleScan` reads each bundle, and the line under the title counts the reads.
struct AppsLoadingStage: View {
    /// Replaces the caption while core's listing waits for another operation.
    var waiting: String?
    @State private var scan = AppBundleScan()

    var body: some View {
        // "read of found" because `AppBundleScan.appPaths` lists what core's catalog lists (UninstallTests).
        AppsStage(title: "Reading installed apps", text: scan.found.map { "\(scan.read) of \($0)" },
                  slots: min(scan.found ?? 0, AppBundleScan.slots), icons: scan.icons) {
            StageCaption(waiting ?? "Sizes and last-used dates come from each app; nothing is changed.")
        }
        .task { await scan.run() }
    }
}

/// Apps failed or no apps: the arc's empty slots, still, with today's copy and actions under it.
struct AppsQuietStage<Actions: View>: View {
    let title: String
    let text: String
    var warning = false
    @ViewBuilder var actions: Actions

    var body: some View {
        AppsStage(title: title, text: text, slots: AppBundleScan.slots, icons: nil, warning: warning) {
            actions.padding(.top, StageSpacing.actions)
        }
    }
}

/// The arc in the mock's 760 × 330 box with the title in its bowl, then whatever goes under it.
private struct AppsStage<Below: View>: View {
    let title: String
    let text: String?
    let slots: Int
    /// Icons read so far, slot by slot; nil draws every slot empty (the quiet form).
    let icons: [CGImage?]?
    var warning = false
    @ViewBuilder var below: Below

    private static var size: CGSize { CGSize(width: 760, height: 330) }

    var body: some View {
        Stage(tone: Theme.appsStage) {
            ZStack(alignment: .bottom) {
                ZStack {
                    ForEach(0..<slots, id: \.self) { index in
                        Group {
                            if let icons { ArcIcon(icon: index < icons.count ? icons[index] : nil) } else { EmptySlot() }
                        }
                        .position(Self.position(index, of: slots))
                    }
                }
                .frame(width: Self.size.width, height: Self.size.height)
                .accessibilityHidden(true)
                VStack(spacing: 14) {
                    if warning {
                        Image(systemName: "exclamationmark.triangle").font(.icon(.large, weight: .medium))
                            .foregroundStyle(Theme.warning.text).accessibilityHidden(true)
                    }
                    // Narrower than the bowl's lowest inner slots, so a long message wraps before reaching them.
                    StageCopy(title: title, text: text).monospacedDigit().frame(width: 420)
                }
                .padding(.bottom, Theme.Space.s2)
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .stageFloor(width: 560, height: 96, lift: 60, contact: false)
            below
        }
    }

    /// Slot `index` of `count`, left to right: even slots on the outer half-ellipse, odd ones on the inner, which sits
    /// half a step out of phase (the mock's `arcIcons`).
    private static func position(_ index: Int, of count: Int) -> CGPoint {
        let outer = index.isMultiple(of: 2), step = Double(index / 2)
        let n = Double(outer ? (count + 1) / 2 : count / 2)
        let fraction = outer ? (n > 1 ? step / (n - 1) : 0.5) : (step + 0.5) / n
        let (rx, ry): (Double, Double) = outer ? (350, 236) : (250, 150)
        let angle = Double.pi * (1 + fraction)
        return CGPoint(x: 380 + rx * cos(angle), y: 262 + ry * sin(angle))
    }
}

/// One read icon. It fades in, sharpening from a slight blur and 0.96 scale; opacity only under reduced motion, and
/// settled at once while the window is hidden or a snapshot renders (`stageAnimation`).
private struct ArcIcon: View {
    let icon: CGImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = icon != nil, still = shown || reduceMotion
        ZStack {
            if let icon { Image(decorative: icon, scale: 2).resizable() }
        }
        .frame(width: 54, height: 54)
        .opacity(shown ? 1 : 0).scaleEffect(still ? 1 : Theme.Motion.pressScale).blur(radius: still ? 0 : 6)
        .stageAnimation(Theme.Motion.base, value: shown)
    }
}

/// A slot with nothing in it: the outline of an app icon's face, dashed like `app.dashed`, faint and decorative.
private struct EmptySlot: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Theme.outline.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            .frame(width: 44, height: 44)
    }
}
