import Carbon.HIToolbox
import Foundation
import Observation

/// The modifier keys of a shortcut, in a layout of our own so the store and the checks never depend on AppKit or Carbon flags.
struct ShortcutModifiers: OptionSet, Hashable, Sendable {
    let rawValue: UInt32
    static let command = ShortcutModifiers(rawValue: 1 << 0)
    static let option = ShortcutModifiers(rawValue: 1 << 1)
    static let control = ShortcutModifiers(rawValue: 1 << 2)
    static let shift = ShortcutModifiers(rawValue: 1 << 3)

    /// GN3: a shortcut has to hold Command, Control or Option; Shift alone would fire while typing.
    var holdsPrimary: Bool { !isDisjoint(with: [.command, .option, .control]) }

    /// The flags `RegisterEventHotKey` takes.
    var carbon: UInt32 {
        var flags: UInt32 = 0
        if contains(.command) { flags |= UInt32(cmdKey) }
        if contains(.option) { flags |= UInt32(optionKey) }
        if contains(.control) { flags |= UInt32(controlKey) }
        if contains(.shift) { flags |= UInt32(shiftKey) }
        return flags
    }
}

/// One key combination: a virtual key code and its modifiers (GN3). What `AppSettings.globalShortcut` keeps.
struct KeyShortcut: Hashable, Sendable {
    let keyCode: UInt16
    let modifiers: ShortcutModifiers

    /// "⌃⌥Space": the symbols in macOS's order, then the key.
    var display: String { Self.symbols(modifiers) + Self.keyName(keyCode) }

    /// What VoiceOver reads: "Control Option Space".
    var spoken: String {
        var words: [String] = []
        if modifiers.contains(.control) { words.append("Control") }
        if modifiers.contains(.option) { words.append("Option") }
        if modifiers.contains(.shift) { words.append("Shift") }
        if modifiers.contains(.command) { words.append("Command") }
        words.append(Self.spokenKey(keyCode))
        return words.joined(separator: " ")
    }

    private static func symbols(_ modifiers: ShortcutModifiers) -> String {
        (modifiers.contains(.control) ? "⌃" : "") + (modifiers.contains(.option) ? "⌥" : "")
            + (modifiers.contains(.shift) ? "⇧" : "") + (modifiers.contains(.command) ? "⌘" : "")
    }

    /// GN3: Command or Option (with Shift at most) on a character key takes a key every app uses (⌘C, ⌘Q, ⌘⇧Z) or types a special
    /// character (⌥E), so it is refused. Control, Command with Option or Control, and keys that are no character (Space, Return,
    /// Tab, arrows, F-keys) are free.
    var takesEverydayKey: Bool {
        guard Self.named[Int(keyCode)] == nil, !modifiers.contains(.control) else { return false }
        return !(modifiers.contains(.command) && modifiers.contains(.option))
    }

    /// Keys that have a name of their own, by virtual key code (the same on every layout).
    private static let named: [Int: (symbol: String, spoken: String)] = [
        kVK_Space: ("Space", "Space"), kVK_Return: ("↩", "Return"), kVK_Tab: ("⇥", "Tab"),
        kVK_LeftArrow: ("←", "Left Arrow"), kVK_RightArrow: ("→", "Right Arrow"),
        kVK_UpArrow: ("↑", "Up Arrow"), kVK_DownArrow: ("↓", "Down Arrow"),
        kVK_Home: ("↖", "Home"), kVK_End: ("↘", "End"), kVK_PageUp: ("⇞", "Page Up"), kVK_PageDown: ("⇟", "Page Down"),
        kVK_ForwardDelete: ("⌦", "Forward Delete"), kVK_Delete: ("⌫", "Delete"),
        kVK_F1: ("F1", "F1"), kVK_F2: ("F2", "F2"), kVK_F3: ("F3", "F3"), kVK_F4: ("F4", "F4"), kVK_F5: ("F5", "F5"),
        kVK_F6: ("F6", "F6"), kVK_F7: ("F7", "F7"), kVK_F8: ("F8", "F8"), kVK_F9: ("F9", "F9"), kVK_F10: ("F10", "F10"),
        kVK_F11: ("F11", "F11"), kVK_F12: ("F12", "F12"), kVK_F13: ("F13", "F13"), kVK_F14: ("F14", "F14"),
        kVK_F15: ("F15", "F15"), kVK_F16: ("F16", "F16"), kVK_F17: ("F17", "F17"), kVK_F18: ("F18", "F18"),
        kVK_F19: ("F19", "F19"), kVK_F20: ("F20", "F20"),
        // Keys whose layout character is a control character, or the same as a top-row key: named so the row never shows an
        // invisible character or two shortcuts that look alike (⌃⌥1 and ⌃⌥ keypad 1).
        kVK_ANSI_KeypadEnter: ("⌤", "Keypad Enter"), kVK_ANSI_KeypadClear: ("⌧", "Keypad Clear"), kVK_Help: ("Help", "Help"),
        kVK_ANSI_Keypad0: ("Keypad 0", "Keypad 0"), kVK_ANSI_Keypad1: ("Keypad 1", "Keypad 1"), kVK_ANSI_Keypad2: ("Keypad 2", "Keypad 2"),
        kVK_ANSI_Keypad3: ("Keypad 3", "Keypad 3"), kVK_ANSI_Keypad4: ("Keypad 4", "Keypad 4"), kVK_ANSI_Keypad5: ("Keypad 5", "Keypad 5"),
        kVK_ANSI_Keypad6: ("Keypad 6", "Keypad 6"), kVK_ANSI_Keypad7: ("Keypad 7", "Keypad 7"), kVK_ANSI_Keypad8: ("Keypad 8", "Keypad 8"),
        kVK_ANSI_Keypad9: ("Keypad 9", "Keypad 9"), kVK_ANSI_KeypadDecimal: ("Keypad .", "Keypad Decimal"),
        kVK_ANSI_KeypadPlus: ("Keypad +", "Keypad Plus"), kVK_ANSI_KeypadMinus: ("Keypad −", "Keypad Minus"),
        kVK_ANSI_KeypadMultiply: ("Keypad ×", "Keypad Multiply"), kVK_ANSI_KeypadDivide: ("Keypad ÷", "Keypad Divide"),
        kVK_ANSI_KeypadEquals: ("Keypad =", "Keypad Equals"),
    ]

    static func keyName(_ code: UInt16) -> String { named[Int(code)]?.symbol ?? layoutCharacter(code) ?? "Key \(code)" }
    private static func spokenKey(_ code: UInt16) -> String { named[Int(code)]?.spoken ?? layoutCharacter(code) ?? "Key \(code)" }

    /// The character the current keyboard layout puts on a key, upper case.
    private static func layoutCharacter(_ code: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        var dead: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
            UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, characters.count, &length, &characters)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length)
        // A control character (keypad Enter gives U+0003) draws nothing: the caller falls back to "Key <code>".
        guard !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return nil }
        return text.uppercased()
    }
}

/// What a key press means while `Record Shortcut` waits (GN3).
enum ShortcutKeyPress: Equatable, Sendable {
    /// Not a shortcut yet (no Command, Control or Option): recording goes on.
    case ignored
    /// Escape: the shortcut stays as it was.
    case cancel
    /// Delete: no shortcut.
    case clear
    case take(KeyShortcut)
    /// A combination that would take an everyday key (`KeyShortcut.takesEverydayKey`): said in words, recording goes on.
    case refuse(KeyShortcut)

    static func interpret(keyCode: UInt16, modifiers: ShortcutModifiers) -> ShortcutKeyPress {
        if Int(keyCode) == kVK_Escape { return .cancel }
        if [kVK_Delete, kVK_ForwardDelete].contains(Int(keyCode)), !modifiers.holdsPrimary { return .clear }
        guard modifiers.holdsPrimary else { return .ignored }
        let shortcut = KeyShortcut(keyCode: keyCode, modifiers: modifiers)
        return shortcut.takesEverydayKey ? .refuse(shortcut) : .take(shortcut)
    }
}

/// The system's hot key registration, behind a protocol so checks and scenes register nothing (GN3).
@MainActor protocol HotKeyRegistrar: AnyObject {
    /// Told when the registered combination is pressed, in any app.
    var onPress: (@MainActor () -> Void)? { get set }
    /// Registers `shortcut`, replacing any earlier one. False when macOS refuses it; then nothing is registered.
    func register(_ shortcut: KeyShortcut) -> Bool
    func unregister()
}

/// A registrar that keeps what it is asked in memory: the checks' and the scenes'. `refused` combinations fail like macOS's.
@MainActor final class FakeHotKeyRegistrar: HotKeyRegistrar {
    var onPress: (@MainActor () -> Void)?
    var refused: Set<KeyShortcut> = []
    private(set) var registered: KeyShortcut?
    private(set) var registrations = 0

    func register(_ shortcut: KeyShortcut) -> Bool {
        registered = nil
        guard !refused.contains(shortcut) else { return false }
        registered = shortcut
        registrations += 1
        return true
    }

    func unregister() { registered = nil }

    /// The user presses the registered combination.
    func press() { if registered != nil { onPress?() } }
}

/// GN3 at work: keeps the stored shortcut registered, records a new one, and says in words what macOS refused. A refused combination is
/// never stored, and the earlier shortcut keeps working.
@MainActor @Observable
final class GlobalShortcutController {
    enum Phase: Equatable { case idle, recording }

    let settings: AppSettings
    private(set) var phase = Phase.idle
    /// Why the last attempt failed, in words; cleared by the next success, a clear or a new recording.
    private(set) var message: String?
    @ObservationIgnored private let registrar: any HotKeyRegistrar
    /// What the registrar holds now.
    @ObservationIgnored private var registered: KeyShortcut?
    /// The popover's toggle; set by the app.
    @ObservationIgnored var onPress: @MainActor () -> Void = {}

    init(settings: AppSettings, registrar: any HotKeyRegistrar) {
        self.settings = settings
        self.registrar = registrar
    }

    var isRecording: Bool { phase == .recording }

    /// Registers the stored shortcut and follows the store from then on, so Reset takes it back too.
    func start() {
        registrar.onPress = { [weak self] in self?.onPress() }
        sync()
        observe()
    }

    func toggleRecording() { isRecording ? cancelRecording() : beginRecording() }

    /// While it waits the current shortcut is off, so pressing it records it instead of toggling the popover.
    func beginRecording() {
        guard !isRecording else { return }
        phase = .recording
        message = nil
        registrar.unregister()
        registered = nil
    }

    func cancelRecording() {
        guard isRecording else { return }
        phase = .idle
        sync()
    }

    /// UR-G1: no shortcut, from the row's clear button; Delete while recording does the same. A recording in progress ends too.
    func clear() {
        settings.globalShortcut = nil
        message = nil
        cancelRecording()
        sync()
    }

    /// One key press while recording; true when it was taken (every press is, so no menu or field sees it). Escape cancels, Delete
    /// clears, a combination with Command, Control or Option is tried with the system.
    @discardableResult
    func handle(keyCode: UInt16, modifiers: ShortcutModifiers) -> Bool {
        guard isRecording else { return false }
        switch ShortcutKeyPress.interpret(keyCode: keyCode, modifiers: modifiers) {
        case .ignored: break
        case .cancel: cancelRecording()
        case .clear: clear()
        case .take(let shortcut): commit(shortcut)
        case .refuse(let shortcut): message = Self.everydayRefusal(shortcut)
        }
        return true
    }

    private func commit(_ shortcut: KeyShortcut) {
        phase = .idle
        if registrar.register(shortcut) {
            registered = shortcut
            settings.globalShortcut = shortcut
            message = nil
        } else {
            sync()
            message = Self.refusal(shortcut)
        }
    }

    /// Makes the registrar hold exactly what is stored. A stored shortcut macOS now refuses stays stored and is said in words.
    private func sync() {
        guard !isRecording else { return }
        let wanted = settings.globalShortcut
        guard wanted != registered else { return }
        registrar.unregister()
        registered = nil
        guard let wanted else {
            message = nil
            return
        }
        if registrar.register(wanted) {
            registered = wanted
        } else {
            message = Self.refusal(wanted)
        }
    }

    private func observe() {
        withObservationTracking {
            _ = settings.globalShortcut
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.sync()
                self?.observe()
            }
        }
    }

    /// Why a Command or Option combination on a character key is not taken: it is the apps' or the keyboard's.
    static func everydayRefusal(_ shortcut: KeyShortcut) -> String {
        if shortcut.modifiers.contains(.command) {
            return "\(shortcut.display) is used by apps for everyday shortcuts such as Copy and Quit. Add Control or Option."
        }
        return "\(shortcut.display) types a special character. Add Control or Command."
    }

    static func refusal(_ shortcut: KeyShortcut) -> String {
        "macOS does not accept \(shortcut.display): another app or macOS uses it. Try a different combination."
    }
}
