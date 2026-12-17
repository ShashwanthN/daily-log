import Foundation

/// Per-profile local record of tasks and projects, for destinations that cannot be queried back
/// (write-only webhooks, local files). It powers the day list, dedupe, completion toggles and project menus.
actor LocalLedger {
    private struct Store: Codable {
        var tasks: [LogTask] = []
        var projects: [Project] = []
    }

    private final class Registry: @unchecked Sendable {
        struct Key: Hashable {
            let profileID: UUID
            let directoryPath: String
        }

        private let lock = NSLock()
        private var ledgers: [Key: LocalLedger] = [:]

        func ledger(for key: Key, make: () -> LocalLedger) -> LocalLedger {
            lock.lock()
            defer { lock.unlock() }
            if let existing = ledgers[key] { return existing }
            let created = make()
            ledgers[key] = created
            return created
        }

        func evict(profileID: UUID, directoryPath: String) {
            lock.lock()
            defer { lock.unlock() }
            ledgers.removeValue(forKey: Key(profileID: profileID, directoryPath: directoryPath))
        }
    }

    private static let registry = Registry()

    private let fileURL: URL
    private var store: Store
    private var corruptBackupFailed = false

    /// - Parameter directory: Defaults to `Application Support/<bundle id>/ledger`. Tests pass a temp directory.
    init(profileID: UUID, directory: URL? = nil) {
        let base = Self.resolvedDirectory(directory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let url = base.appendingPathComponent("\(profileID.uuidString).json")
        fileURL = url
        guard FileManager.default.fileExists(atPath: url.path) else {
            store = Store()
            return
        }
        do {
            let data = try Data(contentsOf: url)
            store = try JSONDecoder().decode(Store.self, from: data)
        } catch {
            store = Store()
            if Self.quarantineCorruptFile(at: url) == nil {
                corruptBackupFailed = true
            }
        }
    }

    /// One shared instance per (profile, directory) so all operations for a profile are serialized
    /// and concurrent saves can't overwrite each other with stale snapshots.
    static func shared(profileID: UUID, directory: URL? = nil) -> LocalLedger {
        let base = resolvedDirectory(directory)
        let key = Registry.Key(profileID: profileID, directoryPath: base.path)
        return registry.ledger(for: key) {
            LocalLedger(profileID: profileID, directory: base)
        }
    }

    private static func resolvedDirectory(_ directory: URL?) -> URL {
        (directory ?? defaultDirectory).standardizedFileURL
    }

    static var defaultDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "app.dailylog.mac", isDirectory: true)
            .appendingPathComponent("ledger", isDirectory: true)
    }

    /// Removes the ledger file and evicts the shared instance so later operations start empty.
    static func deleteLedger(profileID: UUID, directory: URL? = nil) {
        let base = resolvedDirectory(directory)
        registry.evict(profileID: profileID, directoryPath: base.path)
        try? FileManager.default.removeItem(at: base.appendingPathComponent("\(profileID.uuidString).json"))
    }

    /// Moves an undecodable ledger file aside so the next save never overwrites it. Returns the backup URL.
    static func quarantineCorruptFile(at url: URL, now: Date = Date()) -> URL? {
        let fm = FileManager.default
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now)
        let folder = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        var backup = folder.appendingPathComponent("\(base).corrupt-\(stamp).json")
        var suffix = 1
        while fm.fileExists(atPath: backup.path) {
            suffix += 1
            backup = folder.appendingPathComponent("\(base).corrupt-\(stamp)-\(suffix).json")
        }
        do {
            try fm.moveItem(at: url, to: backup)
            return backup
        } catch {
            return nil
        }
    }

    // MARK: Tasks

    func tasks(date: String) -> [LogTask] {
        store.tasks.filter { $0.date == date }
    }

    /// Builds the in-memory task record without saving it (also used for the delivered-but-not-recorded fallback).
    nonisolated static func makeTask(_ task: NewTask, projects: [Project]) -> LogTask {
        let project = projects.first { $0.id == task.projectId }
        return LogTask(
            id: UUID().uuidString,
            projectId: task.projectId,
            projectName: project?.name ?? (task.projectName.isEmpty ? nil : task.projectName),
            date: task.date,
            task: task.task,
            reference: task.reference.isEmpty ? nil : task.reference,
            comments: task.comments.isEmpty ? nil : task.comments,
            status: task.status,
            startTime: task.startTime.isEmpty ? nil : task.startTime,
            endTime: task.endTime.isEmpty ? nil : task.endTime,
            extras: task.extras.isEmpty ? nil : task.extras
        )
    }

    @discardableResult
    func add(_ task: NewTask) throws -> LogTask {
        try mutate { state in
            let created = Self.makeTask(task, projects: state.projects)
            state.tasks.append(created)
            return created
        }
    }

    /// Applies `status`, `end_time` and `task` fields. Returns the updated task and the prior snapshot
    /// (for rollback if the caller's file write fails), or nil if unknown.
    @discardableResult
    func update(id: String, fields: [String: String]) throws -> (task: LogTask, previous: LogTask)? {
        guard let index = store.tasks.firstIndex(where: { $0.id == id }) else { return nil }
        let previous = store.tasks[index]
        let updated = try mutate { state -> LogTask in
            if let status = fields["status"] { state.tasks[index].status = status }
            if let end = fields["end_time"] { state.tasks[index].endTime = end.isEmpty ? nil : end }
            if let text = fields["task"] { state.tasks[index].task = text }
            return state.tasks[index]
        }
        return (updated, previous)
    }

    /// Returns the removed task and its former index, or nil if unknown.
    @discardableResult
    func remove(id: String) throws -> (task: LogTask, index: Int)? {
        guard let index = store.tasks.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = try mutate { state -> LogTask in
            state.tasks.remove(at: index)
        }
        return (removed, index)
    }

    /// Restores a snapshot captured before an update or delete. Reinserts at `index` when the task was removed.
    func restore(_ task: LogTask, at index: Int? = nil) throws {
        try mutate { state in
            if let existing = state.tasks.firstIndex(where: { $0.id == task.id }) {
                state.tasks[existing] = task
            } else if let index, index >= 0, index <= state.tasks.count {
                state.tasks.insert(task, at: index)
            } else {
                state.tasks.append(task)
            }
        }
    }

    // MARK: Projects

    func projects() -> [Project] {
        store.projects
    }

    /// Adds a project unless one with the same name (case-insensitive) exists, and returns it.
    @discardableResult
    func addProject(name: String) throws -> Project {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = store.projects.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let project = Project(id: UUID().uuidString, name: trimmed, pinned: FlexBool(false))
        let previous = store
        store.projects.append(project)
        do {
            try save()
            return project
        } catch {
            store = previous
            throw error
        }
    }

    func setPinned(projectID: String, pinned: Bool) throws {
        guard let index = store.projects.firstIndex(where: { $0.id == projectID }) else { return }
        try mutate { state in
            state.projects[index].pinned = FlexBool(pinned)
        }
    }

    // MARK: Persistence

    /// Applies a change to the in-memory store and saves, reverting the store if the save fails.
    private func mutate<T>(_ change: (inout Store) throws -> T) throws -> T {
        let previous = store
        do {
            let result = try change(&store)
            try save()
            return result
        } catch {
            store = previous
            throw error
        }
    }

    private func save() throws {
        if corruptBackupFailed {
            throw DestinationError.io("Couldn't back up a corrupt local history file; refusing to overwrite it.")
        }
        do {
            let data = try JSONEncoder().encode(store)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw DestinationError.io("Couldn't save local history: \(error.localizedDescription)")
        }
    }
}
