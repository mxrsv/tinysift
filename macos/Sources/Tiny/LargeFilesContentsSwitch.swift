import Foundation

/// The switch for Large Files reading files of one size to say which have a copy (docs/internals/clean.md, "Compared by content"): on in
/// development and canary builds only until the maintainer turns it on for release (`DevFlags`). Off, the scan compares only videos of one
/// name and the page reads as before. Checks set `override`.
enum LargeFilesContentsSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.largeFilesContents) }
}
