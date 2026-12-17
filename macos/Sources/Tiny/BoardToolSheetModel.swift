import Foundation

// The plain values the board's tool sheets pass their shared blocks (`BoardToolSheet.swift`), kept apart from the views so the checks
// compile them. Logic only.
//
// Public API
//   BoardToolChip   one chip of the filter row: its title, count, note and whether it is the selected one
//   BoardToolMark   what a result line's leading mark is

/// One chip: a kind (or `All`) with its count and a note, or any other filter a tool has.
struct BoardToolChip: Identifiable, Equatable {
    let id: String
    let title: String
    /// `All` has none (D105).
    var count: Int?
    /// A gray word after the count (`listed only, not in the total`).
    var note: String?
    var selected = false
    /// VoiceOver's name when the title alone is not enough.
    var spoken: String?
}

/// What a result line's leading mark is: a move under way, a glyph, or the orange triangle.
enum BoardToolMark: Equatable {
    case running
    case symbol(String)
    case warning
}

/// One count of a scan that runs in stages (Duplicates' Checked, Candidates, Read); not `shown` until its stage has a figure.
struct BoardToolCount: Identifiable, Equatable {
    let label: String
    let value: String
    var shown = true
    var id: String { label }
}
