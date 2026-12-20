import Foundation
import TinyEngine

/// The Docker page's rows, ticks and totals from one scan (spec tiny-cli 2026-12-04-docker-page). Pure, so the checks can test it.
/// Core enforces the same locks; here they decide what can be ticked.
enum DockerModel {
    /// The board's tile title when Docker cannot be read.
    static func title(_ scan: FfiDockerScan) -> String {
        switch scan {
        case .ready: ""
        case .notInstalled: "Docker isn’t on this Mac"
        case .notRunning(let runtime, _): "\(runtimeName(runtime)) isn’t running"
        case .remote(let host): "Docker points at \(host), not this Mac"
        case .error: "Docker could not be read"
        }
    }

    enum Kind: Int, CaseIterable, Equatable {
        case images, containers, volumes, cache

        var title: String {
            switch self {
            case .images: "Images"
            case .containers: "Containers"
            case .volumes: "Volumes"
            case .cache: "Build cache"
            }
        }

        var symbol: String {
            switch self {
            case .images: "square.stack.3d.up"
            case .containers: "shippingbox"
            case .volumes: "cylinder.split.1x2"
            case .cache: "hammer"
            }
        }

        /// What removing one of this kind means (DK5).
        var comesBack: String {
            switch self {
            case .images: "Comes back: yes, on the next pull or build"
            case .containers: "Comes back: no. Changes made inside it are lost"
            case .volumes: "Comes back: no. It holds data"
            case .cache: "Comes back: yes, on the next build"
            }
        }
    }

    /// Why a row cannot be ticked.
    enum Lock: Equatable {
        case running(String)
        /// A stopped container uses it; ticking that container opens it.
        case needs(String)
        /// Nothing here to take: no untagged image, shared layers, this week's cache.
        case stays
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let kind: Kind
        let name: String
        /// A tag, a project: drawn quieter after the name.
        var detail = ""
        let status: String
        let bytes: UInt64
        /// What a tick takes; empty for a row that only informs.
        var objects: [FfiDockerObject] = []
        var lock: Lock?
        /// A container or an image in use shows a live dot.
        var live = false
        /// False for a volume whose size the engine did not report.
        var sized = true
    }

    static let untaggedID = "untagged"

    /// The rows of a scan under `ticks`: a lock depends on which containers are ticked.
    static func rows(_ report: FfiDockerReport, ticks: Set<String>) -> [Row] {
        let containers = Dictionary(uniqueKeysWithValues: report.containers.map { ($0.id, $0) })
        func lock(users: [String]) -> Lock? {
            let used = users.compactMap { containers[$0] }
            if let running = used.first(where: { !$0.stopped }) { return .running(running.name) }
            if let waiting = used.first(where: { !ticks.contains("c:" + $0.id) }) { return .needs(waiting.name) }
            return nil
        }
        func status(users: [String], unused: String) -> (String, Bool) {
            let used = users.compactMap { containers[$0] }
            if let running = used.first(where: { !$0.stopped }) { return ("In use by \(running.name)", true) }
            if let stopped = used.first { return ("Used by stopped \(stopped.name)", false) }
            return (unused, false)
        }

        let leftover = report.images.filter { $0.tags.isEmpty && $0.repository == nil && $0.containers.isEmpty }
        let untagged = Row(id: untaggedID, kind: .images, name: "Untagged images", detail: "· \(leftover.count)",
                           status: leftover.isEmpty ? "None listed by Docker" : "Unused · left by earlier builds",
                           bytes: leftover.reduce(0) { $0 + $1.uniqueBytes },
                           objects: leftover.map { .image(id: $0.id) }, lock: leftover.isEmpty ? .stays : nil)
        var images = report.images.filter { image in !leftover.contains { $0.id == image.id } }.map { image -> Row in
            let (words, live) = status(users: image.containers, unused: "Unused · created \(image.created)")
            let (name, tag) = split(image.tags.first, repository: image.repository, id: image.id)
            let more = image.tags.count > 1 ? " +\(image.tags.count - 1)" : ""
            return Row(id: "i:" + image.id, kind: .images, name: name, detail: tag + more, status: words, bytes: image.uniqueBytes,
                       objects: [.image(id: image.id)], lock: lock(users: image.containers), live: live)
        }.sorted(by: largestFirst)
        images.append(untagged)
        let shared = report.imagesBytes.saturatingSubtract(report.images.reduce(0) { $0 + $1.uniqueBytes })
        if shared > 0 {
            images.append(Row(id: "shared", kind: .images, name: "Shared layers", status: "Freed when its last image goes",
                              bytes: shared, lock: .stays))
        }

        let boxes = report.containers.map { container in
            Row(id: "c:" + container.id, kind: .containers, name: container.name,
                detail: [container.project, container.image].compactMap { $0 }.joined(separator: " · "),
                status: container.stopped ? container.status : "Running", bytes: container.bytes,
                objects: [.container(id: container.id)], lock: container.stopped ? nil : .running(container.name),
                live: !container.stopped)
        }.sorted(by: largestFirst)

        let volumes = report.volumes.map { volume -> Row in
            let (words, live) = status(users: volume.containers, unused: "No container uses it")
            return Row(id: "v:" + volume.name, kind: .volumes, name: volume.anonymous ? "Unnamed volume" : volume.name,
                       detail: volume.anonymous ? String(volume.name.prefix(8)) : "", status: words, bytes: volume.bytes ?? 0,
                       objects: [.volume(name: volume.name)], lock: lock(users: volume.containers), live: live, sized: volume.bytes != nil)
        }.sorted(by: largestFirst)

        var cache: [Row] = []
        if report.cache.staleRecords > 0 {
            cache.append(Row(id: "cache", kind: .cache, name: "Unused for 7+ days", detail: "· \(report.cache.staleRecords)",
                             status: "No build used it this week", bytes: report.cache.staleBytes, objects: [.buildCache]))
        }
        if report.cache.recentRecords > 0 {
            cache.append(Row(id: "recent", kind: .cache, name: "Used in the last 7 days", detail: "· \(report.cache.recentRecords)",
                             status: "Used this week, so it stays", bytes: report.cache.recentBytes, lock: .stays))
        }
        return images + boxes + volumes + cache
    }

    private static func largestFirst(_ a: Row, _ b: Row) -> Bool { a.bytes != b.bytes ? a.bytes > b.bytes : a.name < b.name }

    /// `repo:tag` as a name and a muted `:tag`; a registry port is not a tag.
    private static func split(_ tag: String?, repository: String?, id: String) -> (String, String) {
        guard let tag else { return (repository ?? String(id.dropFirst("sha256:".count).prefix(12)), "") }
        guard let colon = tag.lastIndex(of: ":"), !tag[colon...].contains("/") else { return (tag, "") }
        return (String(tag[..<colon]), String(tag[colon...]))
    }

    /// DK7: untagged images and the old build cache start ticked; nothing else, volumes least of all.
    static func startingTicks(_ report: FfiDockerReport) -> Set<String> {
        Set(rows(report, ticks: []).filter { ($0.id == untaggedID || $0.id == "cache") && $0.lock == nil }.map(\.id))
    }

    /// `ticks` without the rows a lock now forbids: unticking a container takes its image's tick with it.
    static func settled(_ ticks: Set<String>, in report: FfiDockerReport) -> Set<String> {
        let open = rows(report, ticks: ticks).filter { $0.lock == nil }.map(\.id)
        let kept = ticks.intersection(open)
        return kept == ticks ? kept : settled(kept, in: report)
    }

    static func picked(_ rows: [Row], ticks: Set<String>) -> [Row] { rows.filter { ticks.contains($0.id) && $0.lock == nil } }

    /// A row whose every object is gone leaves the list, and only then counts as removed so far.
    static func isGone(_ row: Row, removed: Set<FfiDockerObject>) -> Bool {
        !row.objects.isEmpty && row.objects.allSatisfy(removed.contains)
    }

    /// The number in a kind's header: what the engine lists, less what this run removed.
    static func count(_ kind: Kind, in report: FfiDockerReport, removed: Set<FfiDockerObject>) -> Int {
        let objects: [FfiDockerObject] = switch kind {
        case .images: report.images.map { .image(id: $0.id) }
        case .containers: report.containers.map { .container(id: $0.id) }
        case .volumes: report.volumes.map { .volume(name: $0.name) }
        case .cache: []
        }
        return objects.filter { !removed.contains($0) }.count
    }

    static func bytes(_ rows: [Row]) -> UInt64 { rows.reduce(0) { $0 + $1.bytes } }

    static func total(_ report: FfiDockerReport) -> UInt64 {
        report.imagesBytes + report.containersBytes + report.volumesBytes + report.buildCacheBytes
    }

    /// A prune's figure is a ceiling; a volume with no size makes the sum a floor.
    static func mark(_ picked: [Row]) -> CleanSizeMark {
        CleanSizeMark(unreadable: picked.contains { !$0.sized }, upperBound: picked.contains { $0.kind == .cache })
    }

    /// The line under a row's name: its turn in a run, else why it waits, else what the engine says of it.
    static func words(_ row: Row, mark: DockerState.Mark?) -> String {
        switch mark {
        case .waiting: return "Waiting"
        case .removing: return "Removing…"
        case .removed: return "Removed"
        case .kept(let reason): return "Not removed: \(reason)"
        case nil:
            if case .needs(let name) = row.lock { return "Select \(name) first" }
            return row.status
        }
    }

    static func size(_ row: Row) -> String { row.sized ? CleanFigure.sizeText(row.bytes) : "size unknown" }

    /// Nothing at all to list: bytes alone would hide an empty volume.
    static func isEmpty(_ report: FfiDockerReport) -> Bool {
        report.images.isEmpty && report.containers.isEmpty && report.volumes.isEmpty
            && report.cache.staleRecords + report.cache.recentRecords == 0
    }

    /// The confirmation: volumes first, each by name and size, then the other kinds by count (DK4).
    static func confirmation(_ picked: [Row]) -> ConfirmationCopy {
        let count = picked.reduce(0) { $0 + $1.objects.count }
        var lines = ["This can’t be undone. Docker has no Trash."]
        for volume in picked where volume.kind == .volumes {
            let name = volume.detail.isEmpty ? volume.name : "\(volume.name) \(volume.detail)"
            lines.append("Volume \(name), \(size(volume))")
        }
        for (kind, one, many) in [(Kind.containers, "container", "containers"), (.images, "image", "images")] {
            let n = picked.filter { $0.kind == kind }.reduce(0) { $0 + $1.objects.count }
            if n > 0 { lines.append("\(n) \(n == 1 ? one : many)") }
        }
        if picked.contains(where: { $0.kind == .cache }) { lines.append("Build cache unused for 7 days or more") }
        return ConfirmationCopy(title: "Remove \(count) item\(count == 1 ? "" : "s") from Docker?", message: lines.joined(separator: "\n"),
                                confirmLabel: "Remove \(mark(picked).write(CleanFigure.sizeText(bytes(picked))))", isDestructive: true)
    }

    static func runtimeName(_ runtime: FfiDockerRuntime) -> String {
        switch runtime {
        case .dockerDesktop: "Docker Desktop"
        case .orbStack: "OrbStack"
        case .colima: "Colima"
        case .rancherDesktop: "Rancher Desktop"
        case .other: "Docker"
        }
    }
}

extension UInt64 {
    fileprivate func saturatingSubtract(_ other: UInt64) -> UInt64 { self > other ? self - other : 0 }
}
