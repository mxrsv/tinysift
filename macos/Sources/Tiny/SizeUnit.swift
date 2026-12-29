import Foundation
import Observation
import os

// Settings › Monitor › Sizes (Settings spec S7): the unit every size in the app is written in.
//
// Public API
//   SizeUnit.current             the unit in use; a view that writes a size with it is drawn again when it changes
//   SizeUnit.apply(_:)           `AppState` writes it from the store, at launch and on every change
//   ResourceFormat.kb, mb, gb, tb    the unit names now

/// `gb` is what macOS shows: disk sizes in thousands, as Finder counts them, and memory in steps of 1,024, both called GB. `gib` counts both in
/// steps of 1,024 and says so.
enum SizeUnit: String, CaseIterable, Sendable {
    case gb, gib

    static let rowTitle = "Sizes"

    var title: String { self == .gb ? "GB" : "GiB" }
    /// Bytes to a KB of disk, and so on up.
    var diskStep: UInt64 { self == .gb ? 1_000 : 1_024 }
    func name(_ prefix: String) -> String { self == .gb ? prefix + "B" : prefix + "iB" }

    static var current: SizeUnit { SizeUnitInUse.shared.unit }
    static func apply(_ unit: SizeUnit) { SizeUnitInUse.shared.unit = unit }
}

/// The unit in use, read from any thread by the formatters. It is observed, so the board's hidden strips and the menu bar item follow a change
/// made in Settings without waiting for their next reading.
private final class SizeUnitInUse: Observable, Sendable {
    static let shared = SizeUnitInUse()
    private let registrar = ObservationRegistrar()
    private let held = OSAllocatedUnfairLock(initialState: SizeUnit.gb)

    var unit: SizeUnit {
        get {
            registrar.access(self, keyPath: \.unit)
            return held.withLock { $0 }
        }
        set {
            guard newValue != held.withLock({ $0 }) else { return }
            registrar.withMutation(of: self, keyPath: \.unit) { held.withLock { $0 = newValue } }
        }
    }
}

extension ResourceFormat {
    static var kb: String { SizeUnit.current.name("K") }
    static var mb: String { SizeUnit.current.name("M") }
    static var gb: String { SizeUnit.current.name("G") }
    static var tb: String { SizeUnit.current.name("T") }
}
