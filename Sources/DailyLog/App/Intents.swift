import AppIntents

// Spotlight / Shortcuts actions.

struct ProjectEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Project"
    static let defaultQuery = ProjectQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProjectQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [ProjectEntity] {
        try await all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [ProjectEntity] {
        try await all()
    }

    @MainActor
    private func all() async throws -> [ProjectEntity] {
        let store = AppStore.shared
        if store.projects.isEmpty { await store.refresh() }
        return store.projects.map { ProjectEntity(id: $0.id, name: $0.name) }
    }
}

enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case session(requiresCredential: Bool), noProject, failed(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .session(let requiresCredential):
            if requiresCredential { return "Daily Log is not signed in" }
            return "Daily Log isn't set up"
        case .noProject:
            return "Choose a project"
        case .failed(let message):
            return "\(message)"
        }
    }
}

struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Task"
    static let description = IntentDescription("Adds a task to today's log.")
    static let openAppWhenRun = false

    @Parameter(title: "Task")
    var text: String

    @Parameter(title: "Project")
    var project: ProjectEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to \(\.$project)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppStore.shared
        if store.projects.isEmpty { await store.refresh() }
        let sessionFailure = IntentFailure.session(requiresCredential: store.requiresCredential)
        guard !store.needsSession else { throw sessionFailure }
        let target = try await resolveProject(in: store)
        guard await store.addTask(text, projectID: target.id, on: .now) else {
            throw store.needsSession ? sessionFailure : IntentFailure.failed(store.errorMessage ?? "Couldn't add task")
        }
        return .result(dialog: "Added to \(target.name)")
    }

    @MainActor
    private func resolveProject(in store: AppStore) async throws -> Project {
        if let project, let match = store.projects.first(where: { $0.id == project.id }) {
            return match
        }
        if let last = store.lastProject {
            return last
        }
        if store.canCreateProjects {
            if let general = await store.createProject("General") {
                return general
            }
            if store.needsSession {
                throw IntentFailure.session(requiresCredential: store.requiresCredential)
            }
            throw IntentFailure.failed(store.errorMessage ?? "Couldn't create project")
        }
        throw IntentFailure.noProject
    }
}

struct DailyLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: [
                "Add task in \(.applicationName)",
                "Log task in \(.applicationName)",
                "Add \(\.$project) task in \(.applicationName)",
            ],
            shortTitle: "Add Task",
            systemImageName: "plus.circle"
        )
    }
}
