import Foundation

/// Replaces one Electron app with the version its own source offers (D355): downloads the zip that source names, holds it to the hash given
/// there, unpacks it on the app's volume, and moves the old bundle out and the new one in once the new one is the same app from the same
/// developer. Until then nothing of the app is touched; the old bundle goes with the folder it was moved into. An open app is refused
/// before the download and again before the moves.
struct ElectronAppUpdate: Sendable {
    /// The outside world; checks answer with files of their own.
    struct Services: Sendable {
        var isOpen: @MainActor @Sendable (_ path: String) -> Bool
        var facts: @Sendable (_ path: String, _ name: String) -> AppBundleFacts?
        /// A new, empty folder on the app's own volume.
        var folder: @Sendable (_ app: URL) throws -> URL
        /// Bytes free on the volume a folder is on; 0 or nil when macOS does not say, as on some external disks.
        var space: @Sendable (_ folder: URL) -> Int64?
        var download: @Sendable (_ from: URL, _ to: URL) async throws -> Void
        var sha512: @Sendable (_ file: URL) throws -> Data
        var unpack: @Sendable (_ zip: URL, _ into: URL) async throws -> Void
        /// Whether the installed app's signature says who made it, so a new version can be held to that. Asked before the download.
        var isSigned: @Sendable (_ installed: URL) -> Bool
        /// Why the new bundle may not take the installed one's place: another developer, refused by macOS, not for this Mac.
        var refusal: @Sendable (_ new: URL, _ installed: URL) async -> String?
        var move: @Sendable (_ from: URL, _ to: URL) throws -> Void = ElectronAppUpdate.rename
        /// Opens Finder on a bundle the person has to move back.
        var show: @MainActor @Sendable (_ bundle: URL) -> Void
        /// macOS is told of the new bundle and has a moment to list an app opened just now.
        var settle: @Sendable (_ app: URL) async -> Void
    }

    /// Refused by the server: the file is gone, as when a newer release took its place.
    struct Gone: Error {}

    /// The zip, the app unpacked from it and room to work, against the zip alone.
    static let room: Int64 = 5

    let release: AppRelease
    let services: Services
    let onStage: @MainActor @Sendable (CaskStage) -> Void

    func run() async -> AppReplaceOutcome {
        guard let download = release.download else { return .failed(AppReleasesCopy.anotherVersion) }
        guard await !services.isOpen(release.path) else { return .open }
        guard isUnchanged else { return .failed(AppReleasesCopy.changed) }
        let app = URL(fileURLWithPath: release.path), folder: URL
        guard services.isSigned(app) else { return .failed(AppReleasesCopy.unsigned) }
        do { folder = try services.folder(app) } catch { return .failed(error.localizedDescription) }
        let (outcome, keeps) = await replace(app, with: download, in: folder)
        // Made by this update: the download, and the old bundle once it was moved out.
        if !keeps { try? FileManager.default.removeItem(at: folder) }
        return outcome
    }

    /// The bundle the person agreed to replace, still replaceable without a password and no link.
    private var isUnchanged: Bool {
        guard let now = services.facts(release.path, release.name) else { return false }
        return release.isInstalledOver(now) && now.replaceable
    }

    /// `keeps`: the folder holds a bundle still needed. The app was opened as it was replaced and may still read its old one, which macOS
    /// clears later; or the old one could not be put back.
    private func replace(_ app: URL, with download: ElectronDownload, in folder: URL) async -> (AppReplaceOutcome, keeps: Bool) {
        if let size = download.size, let space = services.space(folder), space > 0, size > space / Self.room { return (.failed(AppReleasesCopy.noRoom), false) }
        let zip = folder.appendingPathComponent("update.zip"), unpacked = folder.appendingPathComponent("unpacked", isDirectory: true)
        do {
            await onStage(.downloading)
            try await services.download(download.url, zip)
            try Task.checkCancellation()
            await onStage(.installing)
            guard try services.sha512(zip) == download.sha512 else { return (.failed(AppReleasesCopy.notTheFile), false) }
            try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: false)
            guard (try? await services.unpack(zip, unpacked)) != nil else { return (Task.isCancelled ? .stopped : .failed(AppReleasesCopy.notUnpacked), false) }
        } catch is Gone {
            return (.failed(AppReleasesCopy.anotherVersion), false)
        } catch {
            return (Task.isCancelled ? .stopped : .failed(error.localizedDescription), false)
        }
        guard let new = Self.app(in: unpacked), isNewVersion(at: new, of: app) else { return (.failed(AppReleasesCopy.notTheApp), false) }
        if let refusal = await services.refusal(new, app) { return (.failed(refusal), false) }
        if Task.isCancelled { return (.stopped, false) }
        guard await !services.isOpen(release.path) else { return (.open, false) }
        guard isUnchanged else { return (.failed(AppReleasesCopy.changed), false) }
        // Two moves, as Sparkle does for another developer's app: macOS can take one atomic swap for a change to the new app and refuse it.
        let old = folder.appendingPathComponent("old", isDirectory: true).appendingPathComponent(app.lastPathComponent, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: false)
            try services.move(app, old)
        } catch { return (.failed(problem(error)), false) }
        do { try services.move(new, app) } catch {
            do { try services.move(old, app) } catch {
                await services.show(old)
                return (.failed(AppReleasesCopy.leftIn(old.path)), true)
            }
            return (.failed(problem(error)), false)
        }
        await services.settle(app)
        return (.replaced, await services.isOpen(release.path))
    }

    private func problem(_ error: any Error) -> String {
        let code = (error as? POSIXError)?.code
        return code == .EPERM || code == .EACCES ? AppReleasesCopy.notAllowed(release.name) : error.localizedDescription
    }

    /// Never copies, and never over a bundle that is there.
    @Sendable static func rename(_ from: URL, _ to: URL) throws {
        guard Foundation.rename(from.path, to.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// The same app by its identifier, in the version the review showed.
    private func isNewVersion(at new: URL, of app: URL) -> Bool {
        guard let facts = services.facts(new.path, release.name), let installed = services.facts(app.path, release.name) else { return false }
        return facts.identifier == installed.identifier && SemanticVersion(facts.version)?.text == release.to
    }

    /// The one app at the top of the zip: a folder, not a link to one.
    static func app(in folder: URL) -> URL? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let apps = names.filter { $0.lowercased().hasSuffix(".app") }.map { folder.appendingPathComponent($0, isDirectory: true) }
        guard apps.count == 1, let app = apps.first,
              (try? FileManager.default.attributesOfItem(atPath: app.path))?[.type] as? FileAttributeType == .typeDirectory else { return nil }
        return app
    }
}
