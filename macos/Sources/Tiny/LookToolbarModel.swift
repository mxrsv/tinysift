import SwiftUI

// The page toolbar's model (LV-B1, LV-B4; plan task 07): its sizes, a page's status and its one
// filled button, apart from their drawing in `LookToolbar.swift`, so the native checks compile them. Look v2 mock
// `.ntb`, `pageStatus` and its icon table.

/// The toolbar's sizes, from `Theme` tokens (BM3): the mock's 30 pt control is `cardButton`, its 54 pt bar a control with `s3` above
/// and below, and the content starts `s1` under it (the mock's 58).
enum LookToolbarLayout {
    static let control = Theme.LookSize.cardButton
    static let height = control + 2 * Theme.Space.s3
    static let under = Theme.Space.s1
    /// A tile in the primary button (Projects' Clean): 20 pt inside the 28 pt control.
    static let tile: CGFloat = 20
    /// What the toolbar takes from the top of the page: the bar and the room under it.
    static let drawn = height + under
}

/// A page's status after its name (LV-B4): a state icon in its state colour and a short sentence in quiet text. `none` draws the
/// sentence alone (`Not scanned yet`, `Scanning…`); `symbol` a neutral icon that is not a state (`arrow.down.circle`, updates).
struct LookPageStatus: Equatable {
    enum Mark: Equatable {
        case none, ok, warning, critical
        case symbol(String)
    }

    let mark: Mark
    let text: String
    /// The tooltip, and what VoiceOver reads after the sentence, where the sentence alone is not the whole state: the folders a scan
    /// left unread (R1). Nil shows the sentence.
    var help: String?

    init(_ mark: Mark = .none, _ text: String, help: String? = nil) {
        self.mark = mark
        self.text = text
        self.help = help
    }

    /// The mark for a reading's severity: `ok` while normal, so a fine page says so.
    static func severity(_ severity: Severity, _ text: String) -> Self {
        switch severity {
        case .normal: Self(.ok, text)
        case .warning: Self(.warning, text)
        case .critical: Self(.critical, text)
        }
    }
}

extension LookPageStatus.Mark {
    /// The mock's icon table (`page=icons`): `okc`, `warn`, `crit`; a state icon is always coloured (FE-C3).
    var symbol: String? {
        switch self {
        case .none: nil
        case .ok: "checkmark.circle"
        case .warning: "exclamationmark.circle"
        case .critical: "exclamationmark.octagon.fill"
        case .symbol(let name): name
        }
    }

    var color: Color {
        switch self {
        case .none, .symbol: Theme.Look.ink3
        case .ok: Theme.Look.ok
        case .warning: Theme.Look.warning
        case .critical: Theme.Look.critical
        }
    }

    /// What VoiceOver says before the sentence, so the state never rests on colour alone.
    var spoken: String? {
        switch self {
        case .none, .symbol: nil
        case .ok: "OK"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }
}

/// The page's one filled button (LV-B1). `figure` follows the title in the rounded numerals (`Clean` `3.26 GB+`, LV-S1, LV-T1).
/// While it cannot act it draws the quiet face in `ink3` and says why on hover and to VoiceOver.
struct LookToolbarPrimary {
    let title: String
    var figure: CleanFigure?
    /// What the press takes besides `figure`, in counts, each after a middle dot: `492 cookies` (Browsers' Clean).
    var more: [String] = []
    var symbol: String?
    var enabled = true
    var help: String?
    /// A glyph in place of `symbol` (Smart Clean's broom, LV-I3); nil draws `symbol`.
    var glyph: Glyph?
    /// Its press leaves an open detail panel open (Smart Clean's Clean: the confirmation's Cancel keeps Review, AC-R6).
    var keepsPanel = false
    /// The glyph wears a tile in this tone, as the sidebar's rows do (Projects' Clean, owner 2026-12-06; DESIGN.md).
    var tile: Color?
    let action: () -> Void

    /// What draws before the title: `glyph`, else `symbol`.
    var drawnGlyph: Glyph? { glyph ?? symbol.map(Glyph.symbol) }

    /// The figure and what follows it as the button writes them: "2.2 GB+ · 492 cookies"; nil with neither.
    var written: String? { Self.written(figure: figure?.text, more: more) }
    /// The same in VoiceOver's words: "at least 2.2 GB · 492 cookies".
    var spoken: String? { Self.written(figure: figure?.spoken, more: more) }

    static func written(figure: String?, more: [String]) -> String? {
        let parts = [figure].compactMap { $0 } + more
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
