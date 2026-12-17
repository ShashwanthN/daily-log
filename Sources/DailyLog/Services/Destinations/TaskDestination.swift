import Foundation

struct DestinationCapabilities: OptionSet, Sendable {
    let rawValue: Int
    /// Existing tasks for a day can be listed (also powers digest deduplication and the reminder).
    static let listTasks = DestinationCapabilities(rawValue: 1 << 0)
    static let editTasks = DestinationCapabilities(rawValue: 1 << 1)
    static let deleteTasks = DestinationCapabilities(rawValue: 1 << 2)
    static let listProjects = DestinationCapabilities(rawValue: 1 << 3)
    static let createProjects = DestinationCapabilities(rawValue: 1 << 4)
    static let pinProjects = DestinationCapabilities(rawValue: 1 << 5)
    /// The destination can say who is signed in.
    static let identity = DestinationCapabilities(rawValue: 1 << 6)

    static let full: DestinationCapabilities = [.listTasks, .editTasks, .deleteTasks, .listProjects, .createProjects, .pinProjects, .identity]
}

struct ConnectionInfo: Sendable {
    var user: User?
    /// One-line, human-readable result, for example "Connected as Sam" or "Folder is writable".
    var summary: String
}

enum DestinationError: LocalizedError {
    case unsupported(String)
    case invalidConfiguration(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let message), .invalidConfiguration(let message), .io(let message):
            return message
        }
    }
}

/// Everything Daily Log needs from a place tasks are stored.
///
/// Statuses crossing this boundary are always canonical (`TaskStatus.rawValue`); each destination applies the
/// profile's `StatusMapping` on the way out and in. Unsupported operations must throw `DestinationError.unsupported`
/// and their capability flag must be absent so the UI hides the control.
protocol TaskDestination: Sendable {
    var capabilities: DestinationCapabilities { get }

    /// Cheap, side-effect-free check used by "Test Connection". Must never create tasks.
    func verify() async throws -> ConnectionInfo
    /// Explicit user-triggered test that may deliver a clearly marked sample. Default: unsupported.
    func sendTestPayload() async throws -> String

    func identify() async throws -> User?
    func projects() async throws -> [Project]
    func createProject(name: String) async throws
    func setPinned(projectID: String, pinned: Bool) async throws
    func tasks(date: String) async throws -> [LogTask]
    func createTask(_ task: NewTask) async throws -> LogTask
    /// Keys: `status`, `end_time`, `task`. Values are canonical.
    func updateTask(id: String, fields: [String: String]) async throws
    func deleteTask(id: String) async throws
}

extension TaskDestination {
    func sendTestPayload() async throws -> String {
        throw DestinationError.unsupported("This destination has no test payload.")
    }
    func identify() async throws -> User? { nil }
}

enum DestinationFactory {
    static func make(profile: ServerProfile, credential: String) -> any TaskDestination {
        switch profile.destinationKind {
        case .standardAPI:
            return StandardAPIDestination(client: APIClient(profile: profile, credential: credential), mapping: profile.statusMapping)
        case .webhook:
            return WebhookDestination(profile: profile, credential: credential)
        case .localFile:
            return LocalFileDestination(profile: profile)
        }
    }

    /// Capabilities for a profile without constructing a destination (safe to read from SwiftUI bodies).
    static func capabilities(for profile: ServerProfile) -> DestinationCapabilities {
        switch profile.destinationKind {
        case .standardAPI:
            return StandardAPIDestination.capabilities
        case .webhook:
            return WebhookDestination.capabilities(for: profile.webhook)
        case .localFile:
            return LocalFileDestination.capabilities
        }
    }
}

/// The original Daily Log REST API, with status labels mapped through the profile.
struct StandardAPIDestination: TaskDestination {
    let client: APIClient
    let mapping: StatusMapping

    static let capabilities: DestinationCapabilities = .full

    var capabilities: DestinationCapabilities { Self.capabilities }

    func verify() async throws -> ConnectionInfo {
        let user = try await client.me()
        let name = [user.name, user.email].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? user.id
        return ConnectionInfo(user: user, summary: "Connected as \(name)")
    }

    func identify() async throws -> User? { try await client.me() }
    func projects() async throws -> [Project] { try await client.projects() }
    func createProject(name: String) async throws { try await client.createProject(name: name) }
    func setPinned(projectID: String, pinned: Bool) async throws { try await client.setPinned(projectID: projectID, pinned: pinned) }

    func tasks(date: String) async throws -> [LogTask] {
        try await client.tasks(date: date).map(inbound)
    }

    func createTask(_ task: NewTask) async throws -> LogTask {
        var outgoing = task
        outgoing.status = mapping.remoteLabel(for: TaskStatus(raw: task.status))
        return inbound(try await client.createTask(outgoing))
    }

    func updateTask(id: String, fields: [String: String]) async throws {
        var outgoing = fields
        if let status = fields["status"] {
            outgoing["status"] = mapping.remoteLabel(for: TaskStatus(raw: status))
        }
        try await client.updateTask(id: id, fields: outgoing)
    }

    func deleteTask(id: String) async throws { try await client.deleteTask(id: id) }

    private func inbound(_ task: LogTask) -> LogTask {
        var copy = task
        copy.status = mapping.canonicalRaw(forRemote: task.status)
        return copy
    }
}
