import Foundation

/// Task-row affordances derived from the active destination's capabilities.
struct TaskActionAvailability: Equatable, Sendable {
    let capabilities: DestinationCapabilities

    init(capabilities: DestinationCapabilities) {
        self.capabilities = capabilities
    }

    var canToggle: Bool { capabilities.contains(.editTasks) }
    var canRename: Bool { capabilities.contains(.editTasks) }
    var canDelete: Bool { capabilities.contains(.deleteTasks) }
    var canPin: Bool { capabilities.contains(.pinProjects) }
    var canCreateProject: Bool { capabilities.contains(.createProjects) }
    var canEdit: Bool { canToggle || canRename }
    var hasTaskActions: Bool { canEdit || canDelete }
}

/// Whether reviewed drafts can be sent to the active destination.
struct DraftSendGate: Equatable, Sendable {
    let includedCount: Int
    let missingProjectCount: Int
    let newProjectCount: Int
    let canCreateProjects: Bool

    init(drafts: [Draft], canCreateProjects: Bool) {
        let included = drafts.filter(\.include)
        includedCount = included.count
        missingProjectCount = included.filter { $0.projectID == nil && $0.newProjectName == nil }.count
        newProjectCount = included.filter { $0.projectID == nil && $0.newProjectName != nil }.count
        self.canCreateProjects = canCreateProjects
    }

    var needsNewProjectBlock: Bool { newProjectCount > 0 && !canCreateProjects }
    var hasBlockingIssue: Bool { missingProjectCount > 0 || needsNewProjectBlock }
    var canSend: Bool { includedCount > 0 && !hasBlockingIssue }

    var newProjectBlockMessage: String? {
        guard needsNewProjectBlock else { return nil }
        if newProjectCount == 1 {
            return "1 selected task needs a new project, but this destination can't create projects. Pick an existing project."
        }
        return "\(newProjectCount) selected tasks need new projects, but this destination can't create projects. Pick existing projects."
    }
}

/// Footer identity text. Destinations without `.identity` never show user details; they show the profile name.
enum IdentityLabel {
    static func title(user: User?, profileName: String?, capabilities: DestinationCapabilities) -> String {
        if capabilities.contains(.identity), let user {
            let name = user.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !name.isEmpty { return name }
            let email = user.email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !email.isEmpty { return email }
        }
        let profile = profileName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !profile.isEmpty { return profile }
        return "Not connected"
    }
}
