import Foundation

/// GN3 over a fake registrar: what a key press means while recording, what is stored, that
/// a refused combination is not saved and leaves the earlier shortcut working, and that the registration follows the store (Reset).
@MainActor enum GlobalShortcutTests {
    static func run() async throws {
        try recordingRules()
        try theStoreKeepsAShortcutAndResetClearsIt()
        try await recordingRegistersAndPressToggles()
        try await aRefusedCombinationIsNotSavedAndTheOldOneKeepsWorking()
        try await escapeKeepsAndDeleteClears()
        try clearButtonRemovesItAndEndsARecording()
        try await theStoredShortcutIsRegisteredAtStartAndResetTakesItBack()
        print("PASS: 7 global shortcut checks (a modifier is needed, Escape and Delete, the store and Reset, record then press toggles, a refused combination is not saved and the old one keeps working, Escape keeps and Delete clears, the clear button removes it and ends a recording, start registers and Reset unregisters)")
    }

    private static let space: UInt16 = 49
    private static let escape: UInt16 = 53
    private static let delete: UInt16 = 51
    private static let letterA: UInt16 = 0
    private static let fiveFunction: UInt16 = 96
    private static let leftArrow: UInt16 = 123
    private static let returnKey: UInt16 = 36
    private static let tab: UInt16 = 48
    private static let controlOption: ShortcutModifiers = [.control, .option]

    private static func suite() -> (AppSettings, () -> Void) {
        let name = "tinysift-shortcut-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (AppSettings(defaults: defaults), { defaults.removePersistentDomain(forName: name) })
    }

    private static func make(_ settings: AppSettings) -> (GlobalShortcutController, FakeHotKeyRegistrar) {
        let registrar = FakeHotKeyRegistrar()
        let controller = GlobalShortcutController(settings: settings, registrar: registrar)
        controller.start()
        return (controller, registrar)
    }

    /// GN3: only a combination with Command, Control or Option is taken; Shift alone and a bare key are not; Escape cancels; a bare Delete
    /// clears.
    private static func recordingRules() throws {
        typealias Press = ShortcutKeyPress
        try check(Press.interpret(keyCode: letterA, modifiers: []) == .ignored, "a bare key is not a shortcut")
        try check(Press.interpret(keyCode: letterA, modifiers: [.shift]) == .ignored, "Shift alone is not enough")
        try check(Press.interpret(keyCode: space, modifiers: [.command]) == .take(KeyShortcut(keyCode: space, modifiers: [.command])), "Command with Space is enough")
        try check(Press.interpret(keyCode: space, modifiers: [.control]) == .take(KeyShortcut(keyCode: space, modifiers: [.control])), "Control is enough")
        try check(Press.interpret(keyCode: space, modifiers: [.option, .shift]) == .take(KeyShortcut(keyCode: space, modifiers: [.option, .shift])),
                  "Option with Shift is enough")
        // Everyday keys: Command or Option (with Shift at most) on a character key is refused; Control, Command with Option or Control, and
        // keys that are no character are free.
        for (name, modifiers) in [("⌘A", ShortcutModifiers.command), ("⇧⌘A", [.command, .shift]), ("⌥A", .option), ("⌥⇧A", [.option, .shift])] {
            let combination = KeyShortcut(keyCode: letterA, modifiers: modifiers)
            try check(Press.interpret(keyCode: letterA, modifiers: modifiers) == .refuse(combination), "\(name) takes an everyday key and is refused")
        }
        for (name, key, modifiers) in [("⌃A", letterA, ShortcutModifiers.control), ("⌥⌘A", letterA, [.command, .option]), ("⌃⌘A", letterA, [.command, .control]),
                                       ("⌘Space", space, [.command]), ("⌥Space", space, [.option]), ("⌘F5", fiveFunction, [.command]),
                                       ("⌘←", leftArrow, [.command]), ("⌥Return", returnKey, [.option]), ("⌘Tab", tab, [.command, .shift])] {
            try check(Press.interpret(keyCode: key, modifiers: modifiers) == .take(KeyShortcut(keyCode: key, modifiers: modifiers)), "\(name) is taken")
        }
        let copy = GlobalShortcutController.everydayRefusal(KeyShortcut(keyCode: letterA, modifiers: [.command]))
        try check(copy.contains("Add Control or Option") && GlobalShortcutController.everydayRefusal(KeyShortcut(keyCode: letterA, modifiers: [.option])).contains("special character"),
                  "the row says why in words, got \(copy)")
        try check(Press.interpret(keyCode: escape, modifiers: []) == .cancel && Press.interpret(keyCode: escape, modifiers: [.command]) == .cancel, "Escape cancels")
        try check(Press.interpret(keyCode: delete, modifiers: []) == .clear, "Delete clears")
        // Keypad keys are named, never an invisible control character or a top-row look-alike.
        let keypadEnter: UInt16 = 76, keypadOne: UInt16 = 83, help: UInt16 = 114
        try check(KeyShortcut(keyCode: keypadEnter, modifiers: controlOption).display == "⌃⌥⌤", "keypad Enter shows ⌤")
        try check(KeyShortcut(keyCode: keypadOne, modifiers: controlOption).display == "⌃⌥Keypad 1", "keypad 1 is told from 1")
        try check(KeyShortcut(keyCode: help, modifiers: controlOption).spoken == "Control Option Help", "Help is spoken by name")
        for code in UInt16(0)...UInt16(127) {
            let name = KeyShortcut.keyName(code)
            try check(!name.unicodeScalars.contains { $0.properties.generalCategory == .control }, "key \(code) shows no control character")
        }
        try check(Press.interpret(keyCode: delete, modifiers: [.command]) == .take(KeyShortcut(keyCode: delete, modifiers: [.command])),
                  "Delete with Command is a combination, not a clear")
    }

    private static func theStoreKeepsAShortcutAndResetClearsIt() throws {
        let (settings, cleanup) = suite()
        defer { cleanup() }
        try check(settings.globalShortcut == nil, "None by default (GN3)")
        let shortcut = KeyShortcut(keyCode: space, modifiers: controlOption)
        settings.globalShortcut = shortcut
        try check(settings.globalShortcut == shortcut, "a shortcut is kept")
        settings.reset()
        try check(settings.globalShortcut == nil && settings.scanSchedule == .off, "Reset returns the shortcut to None (SW4)")
        let name = "tinysift-shortcut-garbage-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(["keyCode": 0, "modifiers": 0], forKey: AppSettings.Key.globalShortcut)
        try check(AppSettings(defaults: defaults).globalShortcut == nil, "a stored key with no Command, Control or Option reads as None")
        defaults.set("x", forKey: AppSettings.Key.globalShortcut)
        try check(AppSettings(defaults: defaults).globalShortcut == nil, "a value of the wrong type reads as None")
    }

    /// Recording takes the next combination, registers it, stores it, and pressing it from anywhere toggles the popover.
    private static func recordingRegistersAndPressToggles() async throws {
        let (settings, cleanup) = suite()
        defer { cleanup() }
        let (controller, registrar) = make(settings)
        var toggles = 0
        controller.onPress = { toggles += 1 }
        controller.beginRecording()
        try check(controller.isRecording && registrar.registered == nil, "recording starts")
        try check(controller.handle(keyCode: letterA, modifiers: []) && controller.isRecording, "a bare key is swallowed and recording goes on")
        try check(controller.handle(keyCode: letterA, modifiers: [.command]) && controller.isRecording && controller.message?.contains("Add Control or Option") == true,
                  "an everyday combination is swallowed, said in words, and recording goes on")
        try check(controller.handle(keyCode: space, modifiers: controlOption) && !controller.isRecording, "a combination ends recording")
        let shortcut = KeyShortcut(keyCode: space, modifiers: controlOption)
        try check(settings.globalShortcut == shortcut && registrar.registered == shortcut, "it is stored and registered with the system")
        try check(shortcut.display == "⌃⌥Space" && shortcut.spoken == "Control Option Space", "the row's value reads \(shortcut.display), \(shortcut.spoken)")
        registrar.press()
        registrar.press()
        try check(toggles == 2, "each press reaches the popover's toggle (the toggle itself shows, then hides)")
        try check(!controller.handle(keyCode: letterA, modifiers: [.command]), "a key press outside recording is not taken")
    }

    private static func aRefusedCombinationIsNotSavedAndTheOldOneKeepsWorking() async throws {
        let (settings, cleanup) = suite()
        defer { cleanup() }
        let old = KeyShortcut(keyCode: space, modifiers: controlOption)
        let taken = KeyShortcut(keyCode: letterA, modifiers: [.command, .control])
        settings.globalShortcut = old
        let (controller, registrar) = make(settings)
        registrar.refused = [taken]
        try check(registrar.registered == old, "the stored shortcut is registered at start")
        controller.beginRecording()
        try check(registrar.registered == nil, "while recording the old shortcut is off, so pressing it records it")
        controller.handle(keyCode: letterA, modifiers: [.command, .control])
        try check(settings.globalShortcut == old, "a refused combination is not saved")
        try check(registrar.registered == old, "the earlier shortcut works again")
        try check(controller.message?.contains("⌘A") == true && controller.message?.contains("does not accept") == true,
                  "the row says so in words, got \(String(describing: controller.message))")
        try check(!controller.isRecording, "recording is over")
        controller.beginRecording()
        try check(controller.message == nil, "a new recording clears the words")
        controller.cancelRecording()
        // No earlier shortcut: a refusal leaves None.
        let (emptySettings, cleanupEmpty) = suite()
        defer { cleanupEmpty() }
        let (second, secondRegistrar) = make(emptySettings)
        secondRegistrar.refused = [taken]
        second.beginRecording()
        second.handle(keyCode: letterA, modifiers: [.command, .control])
        try check(emptySettings.globalShortcut == nil && secondRegistrar.registered == nil && second.message != nil, "with none before, a refusal leaves none and says why")
    }

    private static func escapeKeepsAndDeleteClears() async throws {
        let (settings, cleanup) = suite()
        defer { cleanup() }
        let old = KeyShortcut(keyCode: space, modifiers: controlOption)
        settings.globalShortcut = old
        let (controller, registrar) = make(settings)
        controller.beginRecording()
        controller.handle(keyCode: escape, modifiers: [])
        try check(!controller.isRecording && settings.globalShortcut == old && registrar.registered == old, "Escape leaves it unchanged and registered")
        controller.beginRecording()
        controller.handle(keyCode: delete, modifiers: [])
        try check(!controller.isRecording && settings.globalShortcut == nil && registrar.registered == nil, "Delete clears it, in the store and with the system")
    }

    /// UR-G1: `clear()` (the row's clear button) leaves no shortcut in the store or with the system, ends a recording, and takes a stored
    /// shortcut macOS refuses off the page with its sentence.
    private static func clearButtonRemovesItAndEndsARecording() throws {
        let (settings, cleanup) = suite()
        defer { cleanup() }
        let stored = KeyShortcut(keyCode: space, modifiers: controlOption)
        settings.globalShortcut = stored
        let (controller, registrar) = make(settings)
        controller.clear()
        try check(settings.globalShortcut == nil && registrar.registered == nil && !controller.isRecording, "clear removes it from the store and the system")
        controller.clear()
        try check(settings.globalShortcut == nil && !controller.isRecording, "clearing with none set changes nothing")
        controller.beginRecording()
        controller.clear()
        try check(!controller.isRecording && settings.globalShortcut == nil, "clear ends a recording")
        // A stored combination macOS now refuses stays stored with its sentence; clearing takes both away.
        let (second, secondCleanup) = suite()
        defer { secondCleanup() }
        let refused = KeyShortcut(keyCode: letterA, modifiers: [.command])
        second.globalShortcut = refused
        let strict = FakeHotKeyRegistrar()
        strict.refused = [refused]
        let refusing = GlobalShortcutController(settings: second, registrar: strict)
        refusing.start()
        try check(refusing.message != nil, "a stored shortcut macOS refuses is said in words")
        refusing.clear()
        try check(second.globalShortcut == nil && refusing.message == nil, "clear takes the refused shortcut and its sentence away")
    }

    /// The registration follows the store, so Reset (which clears the store) unregisters.
    private static func theStoredShortcutIsRegisteredAtStartAndResetTakesItBack() async throws {
        let (settings, cleanup) = suite()
        defer { cleanup() }
        let stored = KeyShortcut(keyCode: space, modifiers: [.command, .option])
        settings.globalShortcut = stored
        let (controller, registrar) = make(settings)
        try check(registrar.registered == stored, "a stored shortcut is registered when the app starts")
        settings.reset()
        for _ in 0..<5 { await Task.yield() }
        try check(registrar.registered == nil && controller.message == nil, "Reset unregisters it")
    }
}
