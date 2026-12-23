import Foundation
import SessionHistoryCore

/// A search hides rows but doesn't change what "the whole project" means.
struct SessionGroup: Identifiable {
    let project: SessionProject
    var id: String { project.id }
    var sessions: [SessionSummary] = []
    var visible: [SessionSummary] = []

    /// Sessions arrive most recent first. Preserve that order both within each
    /// group and between projects, using the project's most recent activity.
    static func groups(in sessions: [SessionSummary], query: String, showArchived: Bool) -> [Self] {
        var groups: [Self] = []
        var indices: [SessionProject.ID: Int] = [:]
        for session in sessions {
            let project = session.project
            let index = indices[project.id] ?? groups.count
            if index == groups.count {
                indices[project.id] = index
                groups.append(Self(project: project))
            }
            groups[index].sessions.append(session)
            guard showArchived || !session.isArchived else { continue }
            if query.isEmpty || project.name.localizedCaseInsensitiveContains(query)
                || session.title.localizedCaseInsensitiveContains(query)
                || (session.workspace ?? "").localizedCaseInsensitiveContains(query) {
                groups[index].visible.append(session)
            }
        }
        return groups.filter { !$0.visible.isEmpty }
    }
}

enum CheckState {
    case off, mixed, on

    init(_ sessions: [SessionSummary], checked: Set<SessionSummary.ID>) {
        guard !sessions.isEmpty, !checked.isEmpty else { self = .off; return }
        let count = sessions.count { checked.contains($0.id) }
        self = count == 0 ? .off : (count == sessions.count ? .on : .mixed)
    }
}
