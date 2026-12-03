import Carbon.HIToolbox
import Foundation

/// The system's hot key (GN3): `RegisterEventHotKey` needs no Accessibility permission and works with the window closed and TinySift in
/// the background. The only file that names Carbon's hot key calls; checks and scenes use `FakeHotKeyRegistrar`.
@MainActor final class CarbonHotKeyRegistrar: HotKeyRegistrar {
    var onPress: (@MainActor () -> Void)?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    /// What the handler's `userData` points at: a box that holds the registrar weakly, so a press that is already queued on the main queue
    /// when the registrar goes finds nothing instead of a freed object. Retained once for the handler and released after it is removed.
    private var box: Unmanaged<WeakRegistrar>?
    private final class WeakRegistrar: @unchecked Sendable {
        weak var registrar: CarbonHotKeyRegistrar?
        init(_ registrar: CarbonHotKeyRegistrar) { self.registrar = registrar }
    }
    nonisolated private static let signature: OSType = 0x5453_4654   // "TSFT"

    isolated deinit {
        unregister()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        box?.release()
        box = nil
    }

    /// False when macOS refuses: a combination another app already holds through the same API, one of macOS's own shortcuts that is switched
    /// on (Spotlight, Mission Control, screenshots), or any error the call itself returns. Nothing stays registered then.
    func register(_ shortcut: KeyShortcut) -> Bool {
        unregister()
        guard !Self.isReservedBySystem(shortcut), installHandler() else { return false }
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.modifiers.carbon, EventHotKeyID(signature: Self.signature, id: 1),
                                         GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else { return false }
        hotKey = reference
        return true
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    /// One handler for the process, installed with the first registration; it forwards a press of our hot key to `onPress`.
    private func installHandler() -> Bool {
        guard handler == nil else { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let retained = Unmanaged.passRetained(WeakRegistrar(self))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let read = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                         MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard read == noErr, id.signature == CarbonHotKeyRegistrar.signature else { return OSStatus(eventNotHandledErr) }
            // A strong reference to the box for the queued block; the registrar behind it may be gone by then, and then nothing happens.
            let box = Unmanaged<WeakRegistrar>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { MainActor.assumeIsolated { box.registrar?.onPress?() } }
            return noErr
        }, 1, &spec, retained.toOpaque(), &handler)
        guard status == noErr else {
            retained.release()
            return false
        }
        box = retained
        return true
    }

    /// macOS's own symbolic hot keys that are switched on: registering the same combination would succeed and never fire.
    private static func isReservedBySystem(_ shortcut: KeyShortcut) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains {
            ($0[kHISymbolicHotKeyEnabled as String] as? Bool) == true
                && ($0[kHISymbolicHotKeyCode as String] as? Int) == Int(shortcut.keyCode)
                && ($0[kHISymbolicHotKeyModifiers as String] as? Int).map { UInt32($0) & Self.modifierMask } == shortcut.modifiers.carbon
        }
    }

    private static let modifierMask = UInt32(cmdKey | shiftKey | optionKey | controlKey)
}
