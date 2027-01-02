import Foundation
import TinyEngine

/// Which open ports other machines can reach, the page a port serves and the project its server runs in, in the Ports popover (spec
/// 2026-12-13-widget-board, D374). Off for release until the maintainer says so; the Develop menu turns it off and on.
enum PortReachSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.portReach) }
}

/// What the Ports popover needs beyond the list itself. Nothing here asks a port anything: reach is read from the address the socket is
/// bound to, and a project from the path its process runs in, whose folder is never opened.
struct PortReach: Equatable {
    /// Working directories by PID, read with the list. A missing one is unreadable.
    var folders: [UInt32: String] = [:]
    var home = NSHomeDirectory()

    /// The project's folder a process runs in; nil where that folder says nothing about a project.
    func project(of row: PortRow) -> String? {
        guard row.process != nil, let path = folders[row.pid], Self.holdsProjects(path, home: home) else { return nil }
        return path
    }

    /// `~/Dev/landing` for a folder in the home.
    func short(_ path: String) -> String { path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }

    /// Inside the home or on another disk, and not where apps and services keep their own data (`~/Library`, `~/.postgres`). An agent's
    /// worktrees are projects wherever they are (`~/.codex/worktrees/1f2e/landing`).
    static func holdsProjects(_ path: String, home: String) -> Bool {
        let parts = (path as NSString).pathComponents, base = (home as NSString).pathComponents
        if parts.count > base.count, Array(parts.prefix(base.count)) == base {
            let below = parts.dropFirst(base.count)
            guard let first = below.first, first != "Library" else { return false }
            return !first.hasPrefix(".") || below.dropLast().contains("worktrees")
        }
        return parts.count > 3 && parts[1] == "Volumes"
    }

    /// Bound to more than this Mac's own loopback, so another machine can knock. A firewall may still turn it away.
    static func isOpen(_ row: PortRow) -> Bool { !row.addresses.allSatisfy(isLoopback) }

    /// As `lsof` writes it: `127.0.0.1`, `[::1]`, `[fe80::1%lo0]`; `*` is every address.
    static func isLoopback(_ address: String) -> Bool {
        let bare = Self.bare(address).lowercased()
        let mapped = bare.hasPrefix("::ffff:") ? String(bare.dropFirst(7)) : bare
        return bare == "::1" || bare == "localhost" || bare.hasSuffix("%lo0") || (mapped.hasPrefix("127.") && !mapped.contains(":"))
    }

    /// The process is the app's own program or a helper inside its bundle, not a server someone started in its terminal.
    static func isOwn(_ process: FfiProcessInfo, of bundlePath: String) -> Bool { process.executablePath?.hasPrefix(bundlePath + "/") ?? false }

    /// The port's page; nil where what answers is not one: a database, macOS's own services, an owner TinySift may not act on. `rows` is
    /// the whole list: two servers may hold one port on different addresses, and `localhost` could then reach either.
    static func page(_ row: PortRow, in rows: [PortRow]) -> URL? {
        guard row.blockedReason == nil, let process = row.process, !notPages.contains(row.port), !servers.contains(process.name),
              !["/System/", "/usr/libexec/", "/usr/sbin/"].contains(where: { process.executablePath?.hasPrefix($0) ?? false }) else { return nil }
        let local = answersLocalhost(row)
        // Workers of one server share its name and address, so they open the same page. The address alone does not say so: `lsof` writes
        // `*` for every IPv4 address and for every IPv6 one.
        if local, rows.contains(where: { $0.port == row.port && $0.pid != row.pid && answersLocalhost($0)
                && ($0.ownerName != row.ownerName || Set($0.addresses) != Set(row.addresses)) }) {
            guard row.addresses.allSatisfy(isLoopback), let own = row.addresses.first else { return nil }
            return URL(string: "http://\(own):\(row.port)")
        }
        // One bound to a single address answers there only. A link-local one names its interface, which a URL cannot.
        guard let host = local ? "localhost" : row.addresses.first(where: { !$0.contains("%") }) else { return nil }
        return URL(string: "http://\(host):\(row.port)")
    }

    private static func answersLocalhost(_ row: PortRow) -> Bool {
        row.addresses.contains { ["*", "::", "0.0.0.0", "127.0.0.1", "::1", "localhost"].contains(bare($0)) }
    }

    private static func bare(_ address: String) -> String { address.trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }

    /// SSH, MySQL, PostgreSQL, VNC, Redis, memcached, MongoDB: also when Docker holds them, under its own name.
    private static let notPages: Set<UInt16> = [22, 3306, 5432, 5900, 6379, 11_211, 27_017]
    private static let servers: Set<String> = ["postgres", "mysqld", "mariadbd", "redis-server", "valkey-server", "memcached", "mongod", "sshd"]
}
