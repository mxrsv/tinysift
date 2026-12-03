import Foundation

/// UR-G2: what the alert level field does with what is typed and stepped. Pure, so every `AlertLevel` range can be checked: the field
/// shows only digits while it is edited, commits on Return or when it loses focus, and a text that is no number leaves the level as it was.
enum AlertLevelEntry {
    /// What stays of `typed` while the field is edited: ASCII digits, no more than the range's widest bound has.
    static func digits(_ typed: String, for spec: AlertLevel) -> String {
        String(typed.filter { $0.isASCII && $0.isNumber }.prefix(String(spec.range.upperBound).count))
    }

    /// The level `text` stands for, clamped into the range; nil when it is not a whole number (empty, a sign, a letter, a decimal).
    static func parse(_ text: String, for spec: AlertLevel) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        // Digits that overflow `Int` are far above any range: its top.
        return spec.clamped(Int(trimmed) ?? spec.range.upperBound)
    }

    /// The level after the entry ends: the typed one, or `current` when the text was rejected (the field snaps back).
    static func committed(_ text: String, for spec: AlertLevel, keeping current: Int) -> Int {
        parse(text, for: spec) ?? current
    }

    /// One step up or down, held inside the range.
    static func stepped(_ value: Int, by delta: Int, for spec: AlertLevel) -> Int { spec.clamped(value + delta) }

    /// Whether a step in `delta`'s direction can change the level (the button is dimmed when it cannot).
    static func canStep(_ value: Int, by delta: Int, for spec: AlertLevel) -> Bool { stepped(value, by: delta, for: spec) != value }
}
