import Foundation

/// Codex has used both app-server project IDs and desktop-local assignments. A
/// thread can be moved without changing its cwd, including into or out of a project.
struct CodexProjects {
    private var byID: [String: SessionProject] = [:]
    private var byRoot: [String: SessionProject] = [:]
    private var byThread: [String: SessionProject] = [:]

    init(state: SQLiteDatabase, root: URL) throws {
        let projects = try state.columnNames(of: "projects")
        if projects.isSuperset(of: ["id", "name"]) {
            let roots = try state.columnNames(of: "project_roots")
            let sql = roots.isSuperset(of: ["project_id", "path"])
                ? """
                  SELECT p.id, p.name, r.path FROM projects p
                  LEFT JOIN project_roots r ON r.project_id = p.id
                  ORDER BY p.id, \(roots.contains("position") ? "r.position" : "r.path")
                  """
                : "SELECT id, name, NULL FROM projects"
            try state.query(sql) { row in
                guard let id = row.string(0), let name = row.string(1), !name.isEmpty else { return }
                let path = row.string(2)
                let project = byID[id] ?? SessionProject(source: .codex, key: "id:\(id)", name: name, path: path)
                byID[id] = project
                if let path, !path.isEmpty { byRoot[path] = project }
            }
        }

        // Only these three settings describe local project membership. The desktop
        // store is optional (e.g. CLI-only installs and older versions).
        let url = root.appendingPathComponent(".codex-global-state.sqlite")
        guard FileManager.default.fileExists(atPath: url.path),
              let desktop = try? DatabaseSnapshot(of: url).open(),
              let settings = try? Self.projectSettings(in: desktop) else { return }
        var local: [String: SessionProject] = [:]
        for (id, record) in settings.projects {
            // The two stores can use different IDs for the same root.
            let existing = record.rootPaths.compactMap { byRoot[$0] }.first
            let project = existing ?? SessionProject(source: .codex, key: "local:\(id)",
                                                      name: record.name, path: record.rootPaths.first)
            local[id] = project
            for path in record.rootPaths where byRoot[path] == nil { byRoot[path] = project }
        }
        for (thread, assignment) in settings.assignments {
            byThread[thread] = local[assignment.projectId] ?? byID[assignment.projectId]
        }
        for thread in settings.projectless { byThread[thread] = .headless(.codex) }
    }

    func project(thread: String, id: String?, workspace: String?) -> SessionProject? {
        if let id, let project = byID[id] { return project }
        if let project = byThread[thread] { return project }
        guard var path = workspace else { return nil }
        // Prefer the most specific root, comparing whole path components.
        while !path.isEmpty && path != "/" {
            if let project = byRoot[path] { return project }
            path = (path as NSString).deletingLastPathComponent
        }
        return nil
    }

    private struct Settings {
        struct Project: Decodable { let name: String; let rootPaths: [String] }
        struct Assignment: Decodable { let projectId: String }
        var projects: [String: Project] = [:]
        var assignments: [String: Assignment] = [:]
        var projectless: [String] = []
    }

    private static func projectSettings(in db: SQLiteDatabase) throws -> Settings {
        var settings = Settings()
        let decoder = JSONDecoder()
        try db.query("""
            SELECT key, value FROM settings WHERE scope = 'global'
            AND key IN ('local-projects', 'thread-project-assignments', 'projectless-thread-ids')
            """) { row in
            guard let data = row.data(1) else { return }
            switch row.string(0) {
            case "local-projects":
                settings.projects = (try? decoder.decode([String: Settings.Project].self, from: data)) ?? [:]
            case "thread-project-assignments":
                settings.assignments = (try? decoder.decode([String: Settings.Assignment].self, from: data)) ?? [:]
            case "projectless-thread-ids":
                settings.projectless = (try? decoder.decode([String].self, from: data)) ?? []
            default: break
            }
        }
        return settings
    }
}
