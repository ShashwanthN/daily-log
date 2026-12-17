import Foundation

/// One proposed work-log entry awaiting review before it is sent to the API.
struct Draft: Identifiable, Hashable {
    let id = UUID()
    var task: String
    var projectID: String?
    var newProjectName: String?
    var status: TaskStatus
    var include = true
    /// Values for the active profile's custom fields, keyed by `CustomFieldDef.normalizedKey`.
    var extras: [String: String] = [:]
}

/// Compact description of an existing Daily Log project, injected into digest prompts.
struct ProjectContext: Hashable {
    var project: Project
    var todayStatusSummary: String
    var recentTasks: [String]

    var promptLine: String {
        var parts = ["- \(project.name)"]
        if !todayStatusSummary.isEmpty {
            parts.append("today: \(todayStatusSummary)")
        }
        if !recentTasks.isEmpty {
            parts.append("recent tasks: \(recentTasks.prefix(3).joined(separator: "; "))")
        }
        return parts.joined(separator: " | ")
    }

    static func build(projects: [Project], todayTasks: [LogTask], recentTasks: [LogTask]) -> [ProjectContext] {
        projects.map { project in
            let todayForProject = todayTasks.filter { $0.projectId == project.id }
            let statusCounts = Dictionary(grouping: todayForProject, by: { TaskStatus(raw: $0.status) })
            let statusSummary = TaskStatus.allCases.compactMap { s -> String? in
                guard let count = statusCounts[s]?.count, count > 0 else { return nil }
                return "\(count) \(s.rawValue)"
            }.joined(separator: ", ")

            var seen = Set<String>()
            var snippets: [String] = []
            for t in (todayForProject + recentTasks.filter { $0.projectId == project.id }) {
                let title = t.task.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = title.lowercased()
                guard !title.isEmpty, seen.insert(key).inserted else { continue }
                snippets.append("[\(t.status)] \(String(title.prefix(65)))")
                if snippets.count >= 4 { break }
            }

            return ProjectContext(
                project: project,
                todayStatusSummary: statusSummary.isEmpty ? "none yet" : statusSummary,
                recentTasks: snippets
            )
        }
    }
}
