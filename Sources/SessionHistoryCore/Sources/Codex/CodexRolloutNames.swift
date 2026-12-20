import Foundation

/// Which stored histories belong to a Codex thread.
///
/// When the user goes back to an earlier message, Codex starts a new history ("rollout") for the
/// same thread. `thread_items.thread_id` holds the id of that rollout, not of the thread, and
/// `threads.rollout_path` points to the newest one. The older ones are only recognisable by
/// their file names:
///   rollout-<time>-<thread id>.jsonl                  the first history
///   rollout-<time>-<thread id>_<rollout id>.jsonl     a later one
/// Only these names are used; the files themselves are never opened.
struct CodexRolloutNames: Sendable {
    /// Thread id → rollout ids, oldest first, ending with the one in use. Only threads that
    /// have more than their first rollout are listed.
    private let chains: [String: [String]]

    /// - Parameter currentPaths: thread id → `threads.rollout_path`.
    init(root: URL, currentPaths: [String: String]) {
        var current: [String: String] = [:]
        for (thread, path) in currentPaths {
            guard let ids = Self.parse((path as NSString).lastPathComponent), ids.rollout != thread else { continue }
            current[thread] = ids.rollout
        }
        guard !current.isEmpty else {
            chains = [:]
            return
        }

        var found: [String: Set<String>] = [:]
        for folder in ["sessions", "archived_sessions"] {
            let url = root.appendingPathComponent(folder, isDirectory: true)
            guard let names = FileManager.default.enumerator(atPath: url.path) else { continue }
            for case let name as String in names {
                guard let ids = Self.parse((name as NSString).lastPathComponent), current[ids.thread] != nil else { continue }
                found[ids.thread, default: []].insert(ids.rollout)
            }
        }
        chains = Dictionary(uniqueKeysWithValues: current.map { thread, newest in
            // Rollout ids are UUIDv7, so their text order is their creation order.
            let between = (found[thread] ?? []).filter { $0 != thread && $0 < newest }.sorted()
            return (thread, [thread] + between + [newest])
        })
    }

    func rollouts(of thread: String) -> [String] {
        chains[thread] ?? [thread]
    }

    /// Thread and rollout id of a rollout file name; nil for other files.
    static func parse(_ fileName: String) -> (thread: String, rollout: String)? {
        guard fileName.hasPrefix("rollout-") else { return nil }
        var name = Substring(fileName)
        for suffix in [".zst", ".jsonl"] where name.hasSuffix(suffix) { name = name.dropLast(suffix.count) }
        let rollout = String(name.suffix(36))
        guard UUID(uuidString: rollout) != nil else { return nil }
        let rest = name.dropLast(36)
        guard rest.last == "_" else { return (rollout, rollout) }
        let thread = String(rest.dropLast().suffix(36))
        return UUID(uuidString: thread) == nil ? nil : (thread, rollout)
    }
}
