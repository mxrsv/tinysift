/// The quit a browser's sheet offers while the browser runs.
enum LookQuitLine {
    struct Quit {
        /// Why the browser cannot be quit from here now; nil when it can.
        var reason: String?
        /// This browser's own quit is asked or waits for it to exit.
        var quitting = false
        let action: () -> Void
    }
}
