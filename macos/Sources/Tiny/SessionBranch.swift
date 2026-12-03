import Foundation

/// The branch or worktree name of a session's directory, read from the repository's files and never by running `git`
/// (DA7, PO3). `nil` when the folder is in no repository, the files cannot be read, or
/// `HEAD` is detached outside a linked worktree: unknown is shown as unknown.
enum SessionBranch {
    /// Folders above the session's own that are searched for `.git`, as `git` itself would: an agent started in a package of a
    /// monorepo has no `.git` of its own.
    static let maximumParents = 8
    /// `HEAD` and the `gitdir` pointer are one short line; anything past this is not one.
    private static let fileLimit = 4_096
    private static let branchPrefix = "ref: refs/heads/"
    private static let pointerPrefix = "gitdir:"

    static func name(inDirectory path: String) -> String? {
        var folder = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        for _ in 0...maximumParents {
            let git = folder.appendingPathComponent(".git")
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: git.path, isDirectory: &isFolder) {
                return isFolder.boolValue ? branch(head: git.appendingPathComponent("HEAD")) : worktree(pointer: git)
            }
            let parent = folder.deletingLastPathComponent()
            if parent.path == folder.path { return nil }
            folder = parent
        }
        return nil
    }

    /// A linked worktree's `.git` is a file, `gitdir: <main>/.git/worktrees/<name>`, whose folder holds this worktree's own `HEAD`.
    /// A detached worktree is known by its folder's name.
    private static func worktree(pointer file: URL) -> String? {
        guard let line = firstLine(of: file), line.hasPrefix(pointerPrefix) else { return nil }
        let target = line.dropFirst(pointerPrefix.count).trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return nil }
        let folder = URL(fileURLWithPath: target, relativeTo: file.deletingLastPathComponent()).standardizedFileURL
        // A pointer to a folder that is gone (a pruned worktree) has no HEAD: unknown, not a name taken from the path.
        guard let head = firstLine(of: folder.appendingPathComponent("HEAD")) else { return nil }
        return branch(in: head) ?? (folder.lastPathComponent.isEmpty ? nil : folder.lastPathComponent)
    }

    private static func branch(head file: URL) -> String? { firstLine(of: file).flatMap(branch(in:)) }

    private static func branch(in head: String) -> String? {
        guard head.hasPrefix(branchPrefix) else { return nil }
        let name = String(head.dropFirst(branchPrefix.count))
        return name.isEmpty ? nil : name
    }

    private static func firstLine(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: fileLimit) else { return nil }
        return String(data: data, encoding: .utf8)?.split(whereSeparator: \.isNewline).first.map(String.init)
    }
}

extension AgentSession {
    /// The branch or worktree its folder is on, read when asked: two small files, not part of a sample.
    var branch: String? { directory.flatMap { SessionBranch.name(inDirectory: $0) } }
}
