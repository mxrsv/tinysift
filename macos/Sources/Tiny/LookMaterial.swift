import SwiftUI

// The material the surface roles draw in (section 8): one environment value, set once
// at each window root from the `Look` setting, read by `LookSurface.swift`. Nothing here draws.
//
// Public API
//   LookMaterial                       `solid` (today's fills) or `glass` (the system's glass)
//   LookMaterial.resolve(look:systemHasGlass:reduceTransparency:)
//                                      glass only for Liquid Glass, on macOS 26 or later, with Reduce Transparency off (I3, I4)
//   LookMaterial.systemHasGlass        the running macOS has the system's glass
//   EnvironmentValues.lookMaterial     what a surface draws in; `solid` where no root set it (scenes, fixtures)
//   View.lookMaterialRoot(_:)          a window root's one setter: the main window, Settings, the menu bar popover (I6) and the
//                                      confirmation panels

enum LookMaterial: Equatable, Sendable {
    case solid, glass

    /// Glass only when the person picked Liquid Glass, the system has glass (I3) and Reduce Transparency is off (I4: the system
    /// draws its own glass solid then, so ours does too).
    static func resolve(look: AppLook, systemHasGlass: Bool, reduceTransparency: Bool) -> Self {
        look == .liquidGlass && systemHasGlass && !reduceTransparency ? .glass : .solid
    }

    /// macOS 26 or later. Below it there is no `Look` row and every window is solid (I3).
    static var systemHasGlass: Bool {
        guard #available(macOS 26, *) else { return false }
        return true
    }
}

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct LookMaterialKey: EnvironmentKey {
    static let defaultValue = LookMaterial.solid
}

extension EnvironmentValues {
    var lookMaterial: LookMaterial {
        get { self[LookMaterialKey.self] }
        set { self[LookMaterialKey.self] = newValue }
    }
}

/// Reads the app's settings store and Reduce Transparency, so a change to either redraws every open window at once: each root
/// observes the same store, and SwiftUI updates the accessibility value when the system setting changes.
/// A host that already set `glass` keeps it: the scene renderer's `-glass` renders, whose stores are not the app's.
private struct LookMaterialRoot: ViewModifier {
    let settings: AppSettings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.lookMaterial) private var host

    func body(content: Content) -> some View {
        content.environment(\.lookMaterial, host == .glass ? .glass : LookMaterial.resolve(
            look: settings.look, systemHasGlass: LookMaterial.systemHasGlass, reduceTransparency: reduceTransparency))
    }
}

extension View {
    /// Sets `lookMaterial` for the whole window from the `Look` setting. Call once, at a window root, with the app's store.
    func lookMaterialRoot(_ settings: AppSettings) -> some View { modifier(LookMaterialRoot(settings: settings)) }
}
