import AppKit
import TinyEngine

/// macOS supplies presentation metadata; Rust remains the only resource sampler.
@MainActor final class AppCatalog {
    private var names: [String: String] = [:]

    func descriptors(for processes: [FfiProcessInfo]) -> [ProcessIdentity: AppDescriptor] {
        let byPID = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var resolved: [ProcessIdentity: AppDescriptor] = [:]
        var bundlePaths: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier > 0, let process = byPID[UInt32(app.processIdentifier)],
                  Self.matches(process, launchDate: app.launchDate),
                  let url = app.bundleURL, let path = AppGroups.bundlePath(for: url.path),
                  let descriptor = Self.descriptor(bundleURL: url, localizedName: app.localizedName, knownName: names[path]) else { continue }
            let isOuterBundle = url.standardizedFileURL.path == path
            let name = descriptor.name
            if isOuterBundle {
                names[path] = name
            }
            resolved[process.identity] = AppDescriptor(bundlePath: path, name: name)
        }
        for process in processes {
            guard let exe = process.executablePath else { continue }
            let path: String
            if let cached = bundlePaths[exe] {
                path = cached
            } else if let computed = AppGroups.bundlePath(for: exe) {
                bundlePaths[exe] = computed
                path = computed
            } else {
                continue
            }
            let name = names[path] ?? AppGroups.displayName(bundlePath: path)
            resolved[process.identity] = AppDescriptor(bundlePath: path, name: name)
        }
        return resolved
    }

    static func descriptor(bundleURL: URL, localizedName: String?, knownName: String?) -> AppDescriptor? {
        guard bundleURL.isFileURL, let path = AppGroups.bundlePath(for: bundleURL.path) else { return nil }
        let name = (bundleURL.standardizedFileURL.path == path ? localizedName : knownName) ?? AppGroups.displayName(bundlePath: path)
        return AppDescriptor(bundlePath: path, name: name)
    }

    static func matches(_ process: FfiProcessInfo, launchDate: Date?) -> Bool {
        guard process.startTime > 0, let launchDate else { return false }
        // Rust start times are whole seconds, and macOS records launchDate a few milliseconds
        // before the kernel start time, so it may fall in the previous second.
        return launchDate.timeIntervalSince1970 >= Double(process.startTime) - 1
            && launchDate.timeIntervalSince1970 < Double(process.startTime) + 1
    }

    func pruneNames(for groups: [AppGroup]) {
        let paths = Set(groups.compactMap(\.bundlePath))
        names = names.filter { paths.contains($0.key) }
    }
}
