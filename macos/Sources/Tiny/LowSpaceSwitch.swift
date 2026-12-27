/// Whether Settings › Clean offers `When space runs low` (spec 2026-12-27-low-space-clean L10). Not on for release: `Clean for me` changes
/// the promise that Clean changes nothing until the person confirms, which PRODUCT.md and the website have to say first.
enum LowSpaceSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.lowSpaceClean) }
}
