/// Whether `When space runs low` also offers `Clean for me` (spec 2026-12-27-low-space-clean L10). Not on for release: it changes the
/// promise that Clean changes nothing until the person confirms, which PRODUCT.md and the website have to say first. `Ask me` is on.
enum LowSpaceCleanSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.lowSpaceClean) }
}
