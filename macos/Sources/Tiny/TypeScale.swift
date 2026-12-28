import AppKit
import SwiftUI

/// The app's type scale. A view names a step, never a number: `.font(.scaled(.title, .title))` for text, `.font(.icon(.small))`
/// for an SF Symbol. The steps are design sizes, and every one is drawn at `factor` (90%) of its base size.
/// Frames, paddings and system controls keep their size. `scripts/test-native.sh` fails on a font size written anywhere else.
///
/// One standardized set of steps across the whole app: previously 27 sizes were in use and one role had a different size on
/// each page. Weight is not part of a step: a word is regular, a figure heavy, and controls and pills keep theirs
/// (DESIGN.md, "Words regular, figures heavy"). A site names its weight by role (`Weight`, LV-T2), and the smallest drawn text
/// is raised to `floor` (LV-T3).
enum TypeScale {
    static let factor: CGFloat = 0.9

    /// The twelve text steps. The seven of 2026-11-15 are 1.2 to 1.25 apart up to `lead` and about 1.5 apart above it; `caption` and
    /// `body` are the one closer pair, kept because the owner set both: 12 for a tile's quiet lines (SP104) and 13, the macOS body
    /// size, for Settings' controls beside 12 pt supporting text (2026-10-25). `label`, `heading`, `subfigure` and `figure` are the
    /// new look's (tokens.md section 1, DS60); only its pages use them. `hero` is Smart Clean's new page's
    /// (section 4); only that page uses it.
    enum Step: CGFloat, CaseIterable, Sendable {
        /// The smallest label: a chart's axis, a tracked small-capitals label, a number inside a cell.
        case micro = 10
        /// A quiet line under or beside something else, a chip or pill label, a path, a note.
        case caption = 12
        /// What is read or pressed: a row's name and value, a button's label, a sentence.
        case body = 13
        /// New look (NL-U60): a reading card's label, a sidebar item, a Breakdown's figure.
        case label = 14
        /// A line that leads its tile, card or dialog: Overview's list rows and rates, a card's name, a dialog's title, a labelled
        /// fact's value.
        case lead = 15
        /// New look: a table's title, Network's two rates.
        case heading = 17
        /// New look: Storage's used figure on Overview.
        case subfigure = 19
        /// A page's or sheet's title, the verdict's sentence, and a tile's own figure (Battery's percent, Disk's free space, a limit).
        case title = 22
        /// New look: a page's title and a reading card's figure.
        case figure = 28
        /// A card's, panel's or hero's lead figure: Overview's CPU and RAM totals.
        case total = 34
        /// Smart Clean's new page: its hero titles (`Scan this Mac`) and the results band's figure.
        case hero = 42
        /// The one figure a page is about: the verdict's total, Smart Clean's reading, the number inside a scan's ring.
        case display = 52

        /// The design size, for what follows a text size without being a font: tracking, line spacing, a gap.
        var points: CGFloat { rawValue }

        /// The unit beside a figure of this step (`38 %`, `41.2 of 64 GB`): about 0.42 of the figure, on the nearest step.
        var unit: Step {
            switch self {
            case .display: .title
            case .hero: .heading
            case .total: .lead
            case .figure, .title, .subfigure, .heading, .lead: .caption
            case .label, .body, .caption, .micro: .micro
            }
        }
    }

    /// The four sizes of an SF Symbol set beside text. They are their own set, so a text step can move without resizing an icon.
    enum Icon: CGFloat, CaseIterable, Sendable {
        /// A disclosure mark: a chevron, an arrow after a link, the check inside a tick box, a lock inside a chip.
        case micro = 9
        /// A symbol beside a caption or body line, and a small button's glyph.
        case small = 12
        /// A symbol that leads a row, a field or a banner.
        case medium = 15
        /// A symbol that stands alone: beside a title, above an empty state's words.
        case large = 22

        var points: CGFloat { rawValue }
    }

    /// The drawn size of a step, for code that measures text outside SwiftUI. No text step draws under `floor` (LV-T3): `micro` draws
    /// 10 pt, not 9.
    static func size(_ step: Step) -> CGFloat { size(step, lookV2: true) }

    /// The drawn size of a step; `lookV2: false` gives the older type value, without `floor`, for the surfaces drawn at the older type
    /// values (`Font`'s `lookV2:` doors below) and for the native checks.
    static func size(_ step: Step, lookV2: Bool) -> CGFloat {
        let drawn = step.rawValue * factor
        return lookV2 ? max(drawn, floor) : drawn
    }

    /// The smallest drawn text size of look v2 (LV-T3). Text only: an icon token and a size that
    /// follows a frame (`Font.fitted`) keep theirs.
    static let floor: CGFloat = 10

    /// The three weights of look v2 (LV-T2), named by the role of the text, never by `.semibold`
    /// typed at a site (BM2).
    enum Weight: CaseIterable, Sendable {
        /// A title and a key figure: a page's, card's, table's or panel's title; the figure a card or page is about.
        case title
        /// A value standing alone (a row's size, a tooltip's figure) and a control's label (a tab, a chip, a link).
        case value
        /// Everything else: a row's name, a sentence, a unit beside a figure, a quiet line.
        case text

        /// The SwiftUI weight of the role.
        var font: Font.Weight {
            switch self {
            case .title: .semibold
            case .value: .medium
            case .text: .regular
            }
        }

        /// The same weight for AppKit, for code that measures text the way SwiftUI draws it.
        var appKit: NSFont.Weight {
            switch self {
            case .title: .semibold
            case .value: .medium
            case .text: .regular
            }
        }
    }

    /// The weight a site draws: its role's.
    static func weight(_ role: Weight) -> Font.Weight { role.font }

    /// The weight a site draws; `lookV2: false` keeps `today`, the older weight, on a surface drawn at the older type values (`Font`'s
    /// `lookV2:` doors below), and the native checks hold both.
    static func weight(_ role: Weight, today: Font.Weight?, lookV2: Bool) -> Font.Weight {
        guard let today, !lookV2 else { return role.font }
        return today
    }

    /// `weight(_:)` for AppKit.
    static func appKitWeight(_ role: Weight) -> NSFont.Weight { role.appKit }

    /// `weight(_:today:lookV2:)` for AppKit; `lookV2: false` on a surface drawn at the older type values (`Font`'s `lookV2:` doors
    /// below).
    static func appKitWeight(_ role: Weight, today: NSFont.Weight?, lookV2: Bool) -> NSFont.Weight {
        guard let today, !lookV2 else { return role.appKit }
        return today
    }

    /// The drawn size of a design size that follows a frame (`Font.fitted`), for code that measures text outside SwiftUI.
    static func size(fitted design: CGFloat) -> CGFloat { design * factor }
}

extension Font {
    /// Text at a step of the app's type scale.
    static func scaled(_ step: TypeScale.Step, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: TypeScale.size(step), weight: weight, design: design)
    }

    /// Text at a step, its weight named by role (LV-T2): `.scaled(.lead, .title)`.
    static func scaled(_ step: TypeScale.Step, _ role: TypeScale.Weight, design: Font.Design = .default) -> Font {
        .scaled(step, weight: role.font, design: design)
    }

    /// Text at a step on a tile the board draws enlarged (`BoardTileSize.scale`): the whole tile grows, so its text does too.
    static func scaled(_ step: TypeScale.Step, _ role: TypeScale.Weight = .text, by scale: CGFloat) -> Font {
        .system(size: TypeScale.size(step) * scale, weight: role.font)
    }

    /// An SF Symbol on such a tile.
    static func icon(_ icon: TypeScale.Icon, _ role: TypeScale.Weight = .text, by scale: CGFloat) -> Font {
        .system(size: icon.rawValue * TypeScale.factor * scale, weight: role.font)
    }

    // The surfaces drawn at the older type values (section 7: the menu bar item and its popover,
    // sheets, dialogs, the welcome page) pass `lookV2: false`: the older size, weight and digits. Moving one of them to the app's type
    // is the owner's decision.

    /// `scaled(_:weight:design:)`; with `lookV2: false` only `micro` differs, drawn under `TypeScale.floor`.
    static func scaled(_ step: TypeScale.Step, weight: Font.Weight = .regular, design: Font.Design = .default, lookV2: Bool) -> Font {
        .system(size: TypeScale.size(step, lookV2: lookV2), weight: weight, design: design)
    }

    /// `scaled(_:_:today:design:)`; with `lookV2: false` it draws `today`'s weight at the older size.
    static func scaled(_ step: TypeScale.Step, _ role: TypeScale.Weight, today: Font.Weight?, design: Font.Design = .default,
                       lookV2: Bool) -> Font {
        .scaled(step, weight: TypeScale.weight(role, today: today, lookV2: lookV2), design: design, lookV2: lookV2)
    }

    /// `icon(_:_:today:)`; with `lookV2: false` it draws `today`'s weight.
    static func icon(_ icon: TypeScale.Icon, _ role: TypeScale.Weight, today: Font.Weight?, lookV2: Bool) -> Font {
        .icon(icon, weight: TypeScale.weight(role, today: today, lookV2: lookV2))
    }

    /// An SF Symbol at one of the icon sizes.
    static func icon(_ icon: TypeScale.Icon, weight: Font.Weight = .regular) -> Font {
        .system(size: icon.rawValue * TypeScale.factor, weight: weight)
    }

    /// An SF Symbol whose weight follows a role.
    static func icon(_ icon: TypeScale.Icon, _ role: TypeScale.Weight) -> Font {
        .icon(icon, weight: role.font)
    }

    /// The one door for a size that is not a step, because it follows a frame: a glyph drawn inside a ring, an orb or an icon tile,
    /// a letter inside a placeholder tile, a key that shrinks to fit its well. `size` comes from that frame's geometry, never from
    /// a number chosen for the text. `scripts/test-native.sh` lists the files that may call it.
    static func fitted(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: TypeScale.size(fitted: size), weight: weight, design: design)
    }

    /// `fitted` with its weight named by role.
    static func fitted(_ size: CGFloat, _ role: TypeScale.Weight) -> Font {
        .fitted(size, weight: role.font)
    }
}

extension Text {
    /// A number in the Text's font: tabular digits in the rounded numeral face (LV-T1). A sentence or a name with a digit in it keeps
    /// `.monospacedDigit()`: text stays SF Pro.
    func numerals() -> Text {
        monospacedDigit().fontDesign(.rounded)
    }

    /// A weight named by role over the Text's own font.
    func fontWeight(_ role: TypeScale.Weight) -> Text {
        fontWeight(role.font)
    }
}

extension View {
    /// `Text.numerals()` for a view that draws a number in the environment's font (a count-up, a figure built by a closure).
    func numerals() -> some View {
        monospacedDigit().fontDesign(.rounded)
    }

    /// A weight named by role over the environment's font.
    func fontWeight(_ role: TypeScale.Weight) -> some View {
        fontWeight(role.font)
    }
}

// Look v2 controls (mock match, 2026-11-22; S3, S4). The mock's text has seven sizes
// (`#stage`, index.html:207): no 11.7 (`body`) and no 10 (`micro`). These roles draw the mock's step.
extension TypeScale.Step {
    /// Body text: a row's name and figure, a control's, a segment's and a chip's label, a sentence (mock `--t-label` 12.6, `.nw`, `.nc`,
    /// :211, :249): `label`.
    static var base: Self { .label }
    /// A second line and a quiet value under or beside body text (mock `--t-cap` 10.8, `.q`, :280): `caption`.
    static var second: Self { .caption }
    /// A card's or table's title (mock `.gh` 12.6, :288, :481): `label`.
    static var groupTitle: Self { .label }
}
// End look v2 controls.
