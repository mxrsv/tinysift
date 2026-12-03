import Foundation

/// Adds a Clean run's freed bytes to the total cleaned with TinySift, shown on tinysift.app (owner, 2026-11-18). It sends
/// `{"bytes": n}` and nothing else: no Mac ID, path, item or app name. Only a release build reports, while
/// `AppSettings.addsToCleanedTotal` is on; source, development, snapshot and smoke builds never contact the site.
/// The figure is what the app itself calls cleaned (FG2): bytes deleted for good as core measured them. A run whose figure is
/// only an upper bound, and what moved to the Trash, are left out, so the total never counts more than was freed.
/// Fire and forget: a failure is logged and never retried, and nothing about it reaches the person.
struct CleanStatsReporter {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static let endpoint = URL(string: "https://tinysift.app/api/clean-stats")!
    /// The release bundle's identifier (`build-native-app.sh --distribution`); every other build has another one.
    static let releaseBundleID = "com.mxrsv.tinysift"
    static let requestTimeout: TimeInterval = 10
    /// The site caps reports at this ceiling, so a larger run sends this much:
    /// the total may count less than was freed, never more.
    static let maxReportBytes: UInt64 = 200_000_000_000
    /// Replaces URLSession's default, which names the build, CFNetwork and Darwin: the privacy page promises no version.
    static let userAgent = "TinySift"

    /// Nil in every build but a release one.
    let endpoint: URL?
    let isOn: @MainActor () -> Bool
    let send: Send

    init(bundleID: String? = Bundle.main.bundleIdentifier, isOn: @escaping @MainActor () -> Bool,
         send: @escaping Send = { try await URLSession.shared.data(for: $0) }) {
        endpoint = bundleID == Self.releaseBundleID ? Self.endpoint : nil
        self.isOn = isOn
        self.send = send
    }

    /// The request for one run, or nil when there is nothing to send: no endpoint, the switch off, nothing freed, or a figure
    /// that is only an upper bound.
    @MainActor func request(freedBytes: UInt64, isUpperBound: Bool) -> URLRequest? {
        guard let endpoint, isOn(), freedBytes > 0, !isUpperBound,
              let body = try? JSONEncoder().encode(["bytes": min(freedBytes, Self.maxReportBytes)]) else { return nil }
        var request = URLRequest(url: endpoint, timeoutInterval: Self.requestTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = body
        return request
    }

    /// Sends the run's figure in the background and returns the task, for checks to await.
    @MainActor @discardableResult
    func report(freedBytes: UInt64, isUpperBound: Bool) -> Task<Void, Never>? {
        guard let request = request(freedBytes: freedBytes, isUpperBound: isUpperBound) else { return nil }
        let send = send
        return Task.detached {
            do {
                let (_, response) = try await send(request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status != 204 { NSLog("TinySift: cleaned total not updated (status \(status)).") }
            } catch {
                NSLog("TinySift: cleaned total unavailable (\(error.localizedDescription)).")
            }
        }
    }
}
