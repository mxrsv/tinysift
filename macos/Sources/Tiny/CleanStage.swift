import SwiftUI
import TinyEngine

/// Clean's waiting states on the stage (W1–W3): idle, scanning,
/// nothing found, and a scan that failed or was cancelled. The object is a sphere whose rim takes the Clean tone.
/// Idle it is the Scan this Mac button; scanning its ring fills with the places checked; the quiet forms carry a symbol.
enum Orb {
    static let diameter: CGFloat = 210
    static let ring: CGFloat = 4
    /// Space between the ring and the sphere's body.
    static let gap: CGFloat = 6
    /// The floor pool under the sphere.
    static let floor: CGFloat = 400
    static let number = TypeScale.Step.display
    /// The glyph inside the sphere: sized with the sphere, not on the type scale.
    static let symbol: CGFloat = diameter * 4 / 15
    static let tone = Theme.cleanStage

    static let bodyFill = Gradient(colors: [
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: 0x181C1F) : .white }),
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: 0x040506) : NSColor(hex: 0xE4E8EB) })])
}

/// The sphere's frame, ring, body, rim light and floor pool. `progress` draws the ring as a fill from the top over a bare
/// track; without it the ring is whole. `quiet` leaves the ring a bare track and its marks in `tint`.
private struct Orbit<Centre: View>: View {
    var progress: Double?
    var quiet = false
    @ViewBuilder var centre: Centre

    var body: some View {
        let gradient = AngularGradient(colors: [Orb.tone.lead, Orb.tone.trail], center: .center,
                                       startAngle: .degrees(-90), endAngle: .degrees(270))
        ZStack {
            Circle().inset(by: Orb.ring + Orb.gap).fill(RadialGradient(gradient: Orb.bodyFill, center: .top, startRadius: 0, endRadius: Orb.diameter))
                .overlay { Circle().inset(by: Orb.ring + Orb.gap).strokeBorder(Theme.Track.hairline) }
                .accessibilityHidden(true)
            Circle().inset(by: Orb.ring / 2).stroke(quiet || progress != nil ? AnyShapeStyle(Theme.Track.bar) : AnyShapeStyle(gradient), lineWidth: Orb.ring)
                .accessibilityHidden(true)
            if let progress {
                Circle().inset(by: Orb.ring / 2).trim(from: 0, to: progress).stroke(gradient, style: StrokeStyle(lineWidth: Orb.ring, lineCap: .round))
                    .rotationEffect(.degrees(-90)).accessibilityHidden(true)
            }
            centre
        }
        .frame(width: Orb.diameter, height: Orb.diameter)
        .stageRim(Circle(), lineWidth: 1.5)
        .stageFloor(width: Orb.floor)
    }
}

/// The sphere that starts the scan: a real button, labelled for VoiceOver, with one fill for hover and focus, and ⌘R.
private struct OrbButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovering = false

        var body: some View {
            let pressed = configuration.isPressed && enabled
            configuration.label
                .overlay { Circle().inset(by: Orb.ring + Orb.gap).fill(Theme.Soft.hover).opacity((hovering || focused) && enabled ? 1 : 0).allowsHitTesting(false) }
                .scaleEffect(pressed && !reduceMotion ? Theme.Motion.pressScale : 1)
                .stageAnimation(Theme.Motion.quick, value: pressed)
                .stageAnimation(Theme.Motion.quick, value: hovering)
                .opacity(enabled ? 1 : 0.5)
                .contentShape(Circle()).handCursor()
                .onHover { hovering = $0 }
        }
    }
}

/// The disk pill at the stage's top right; the caller shows it only from warning.
struct CleanDiskPill: View {
    let disk: FfiDiskCapacity?

    var body: some View {
        if let pill = CleanStageCopy.diskPill(disk) {
            StatusPill(pill.text, severity: pill.severity)
        }
    }
}

/// Clean before a scan: the sphere is the Scan this Mac button.
struct CleanIdleStage: View {
    let clean: CleanState
    let disk: FfiDiskCapacity?

    var body: some View {
        Stage(tone: Orb.tone) {
            Button { clean.scan() } label: {
                Orbit {
                    Image(systemName: "magnifyingglass").font(.fitted(Orb.symbol, .text)).foregroundStyle(Theme.text)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(OrbButtonStyle()).focusEffectDisabled()
            .keyboardShortcut("r", modifiers: .command).disabled(clean.scanBlocked)
            .accessibilityLabel(CleanStageCopy.idleTitle)
            .accessibilityHint("Reads only. Nothing moves until you confirm.")
            StageCopy(title: CleanStageCopy.idleTitle, text: CleanStageCopy.idleText(places: clean.placeCount))
                .padding(.top, StageSpacing.object)
            if let kept = clean.lastScan?.summary(at: clean.currentDate) {
                Text(kept).font(Theme.caption).monospacedDigit().foregroundStyle(Theme.textSecondary).padding(.top, 10)
            }
            Text("⌘R").font(.scaled(.micro, weight: .medium, design: .monospaced)).foregroundStyle(Theme.textMuted)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.Track.hairline, lineWidth: 1))
                .padding(.top, 14).accessibilityHidden(true)
        }
        .overlay(alignment: .topTrailing) { CleanDiskPill(disk: disk) }
    }
}

/// Clean while it scans: the ring fills by places checked, the percent and "*n* of *total*" in the centre.
struct CleanScanStage: View {
    let clean: CleanState

    var body: some View {
        let progress = clean.progress
        Stage(tone: Orb.tone) {
            Orbit(progress: progress?.fraction ?? 0) {
                if let percent = CleanStageCopy.percent(progress), let count = CleanStageCopy.count(progress) {
                    VStack(spacing: 6) {
                        Text("\(percent)%").font(Theme.number(Orb.number)).lineLimit(1).minimumScaleFactor(0.5)
                        Text(count).font(.scaled(.body)).foregroundStyle(Theme.textSecondary).monospacedDigit()
                    }
                    .frame(maxWidth: Orb.diameter - 3 * (Orb.ring + Orb.gap))
                } else {
                    Image(systemName: "magnifyingglass").font(.fitted(Orb.symbol, .text)).foregroundStyle(Theme.textSecondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Scan progress")
            .accessibilityValue(CleanStageCopy.count(progress) ?? "")
            StageCopy(title: progress.map(\.message).flatMap { $0.isEmpty ? nil : $0 } ?? CleanStageCopy.scanningTitle,
                      text: CleanStageCopy.scanningText)
                .padding(.top, StageSpacing.object)
            Button("Stop") { clean.cancel() }.buttonStyle(PillButtonStyle()).keyboardShortcut(.cancelAction)
                .padding(.top, StageSpacing.actions)
            StageCaption(CleanStageCopy.scanningCaption)
        }
    }
}

/// A finished scan that found nothing to move, and the quiet forms of a scan that did not finish: the sphere with a
/// symbol, the title and its text, then Scan Again as the forward action.
struct CleanQuietStage: View {
    enum Kind { case nothing, failed(message: String), cancelled }

    let clean: CleanState
    let kind: Kind

    var body: some View {
        Stage(tone: Orb.tone) {
            Orbit(quiet: !isNothing) {
                Image(systemName: symbol).font(.fitted(Orb.symbol, .text)).foregroundStyle(tint).accessibilityHidden(true)
            }
            StageCopy(title: title, text: text).padding(.top, StageSpacing.object)
            Button("Scan Again") { clean.scan() }
                .buttonStyle(ForwardButtonStyle(symbol: "arrow.clockwise"))
                .keyboardShortcut("r", modifiers: .command).disabled(clean.scanBlocked)
                .padding(.top, StageSpacing.actions)
        }
    }

    private var isNothing: Bool { if case .nothing = kind { true } else { false } }

    private var symbol: String {
        switch kind {
        case .nothing: "checkmark"
        case .failed: "xmark"
        case .cancelled: "minus"
        }
    }

    private var tint: Color {
        switch kind {
        case .nothing, .cancelled: Theme.text
        case .failed: Theme.critical.lit
        }
    }

    private var title: String {
        switch kind {
        case .nothing: CleanStageCopy.nothingTitle
        case .failed: CleanStageCopy.failedTitle
        case .cancelled: CleanStageCopy.cancelledTitle
        }
    }

    private var text: String {
        switch kind {
        case .nothing: CleanStageCopy.nothingText(places: clean.placeCount)
        case .failed(let message): message
        case .cancelled: CleanStageCopy.cancelledText
        }
    }
}
