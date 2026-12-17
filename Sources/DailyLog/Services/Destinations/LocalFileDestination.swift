import Foundation

/// Zero-server destination: keeps tasks/projects in a per-profile `LocalLedger` and mirrors each day
/// into one Markdown or JSONL file.
struct LocalFileDestination: TaskDestination {
    let profile: ServerProfile
    private let ledger: LocalLedger

    init(profile: ServerProfile) {
        self.init(profile: profile, ledgerDirectory: nil)
    }

    init(profile: ServerProfile, ledgerDirectory: URL?) {
        self.profile = profile
        self.ledger = LocalLedger.shared(profileID: profile.id, directory: ledgerDirectory)
    }

    static let capabilities: DestinationCapabilities = [
        .listTasks, .editTasks, .deleteTasks, .listProjects, .createProjects, .pinProjects,
    ]

    var capabilities: DestinationCapabilities { Self.capabilities }

    func verify() async throws -> ConnectionInfo {
        let folder = try Self.folderURL(config: profile.localFile)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw DestinationError.io("Couldn't create folder \(folder.path): \(error.localizedDescription)")
        }
        let probe = folder.appendingPathComponent(".daily-log-write-test-\(UUID().uuidString).tmp")
        do {
            try Data("ok".utf8).write(to: probe)
            try fm.removeItem(at: probe)
        } catch {
            try? fm.removeItem(at: probe)
            throw DestinationError.io("Folder isn't writable: \(folder.path) — \(error.localizedDescription)")
        }
        return ConnectionInfo(user: nil, summary: "Writing to \(folder.path)")
    }

    func projects() async throws -> [Project] {
        await ledger.projects()
    }

    func createProject(name: String) async throws {
        try await ledger.addProject(name: name)
    }

    func setPinned(projectID: String, pinned: Bool) async throws {
        try await ledger.setPinned(projectID: projectID, pinned: pinned)
    }

    func tasks(date: String) async throws -> [LogTask] {
        await ledger.tasks(date: date)
    }

    func createTask(_ task: NewTask) async throws -> LogTask {
        let url = try LocalFileRenderer.fileURL(config: profile.localFile, date: task.date)
        try ensureModifiable(url)
        let created = try await ledger.add(task)
        do {
            try await writeDay(task.date)
        } catch {
            do {
                _ = try await ledger.remove(id: created.id)
            } catch let rollbackError {
                throw Self.rollbackFailure(original: error, rollback: rollbackError)
            }
            throw error
        }
        return created
    }

    func updateTask(id: String, fields: [String: String]) async throws {
        guard let change = try await ledger.update(id: id, fields: fields) else {
            throw DestinationError.io("Task not found: \(id)")
        }
        do {
            try await writeDay(change.task.date)
        } catch {
            do {
                try await ledger.restore(change.previous)
            } catch let rollbackError {
                throw Self.rollbackFailure(original: error, rollback: rollbackError)
            }
            throw error
        }
    }

    func deleteTask(id: String) async throws {
        guard let removal = try await ledger.remove(id: id) else {
            throw DestinationError.io("Task not found: \(id)")
        }
        do {
            try await writeDay(removal.task.date)
        } catch {
            do {
                try await ledger.restore(removal.task, at: removal.index)
            } catch let rollbackError {
                throw Self.rollbackFailure(original: error, rollback: rollbackError)
            }
            throw error
        }
    }

    /// Wraps a write failure whose ledger rollback also failed so the divergence is never silent.
    static func rollbackFailure(original: Error, rollback: Error) -> DestinationError {
        .io("\(original.localizedDescription) Local history may be out of sync: \(rollback.localizedDescription)")
    }

    // MARK: File output

    private func writeDay(_ date: String) async throws {
        let dayTasks = await ledger.tasks(date: date)
        let config = profile.localFile
        let url = try LocalFileRenderer.fileURL(config: config, date: date)
        try ensureModifiable(url)

        let fm = FileManager.default
        guard !dayTasks.isEmpty else {
            if fm.fileExists(atPath: url.path) {
                do {
                    try fm.removeItem(at: url)
                } catch {
                    throw DestinationError.io("Couldn't remove \(url.path): \(error.localizedDescription)")
                }
            }
            return
        }

        let content: String
        switch config.format {
        case .markdown:
            content = LocalFileRenderer.markdown(
                date: date,
                tasks: dayTasks,
                config: config,
                mapping: profile.statusMapping,
                fields: profile.customFields
            )
        case .jsonl:
            content = LocalFileRenderer.jsonl(
                tasks: dayTasks,
                config: config,
                mapping: profile.statusMapping,
                fields: profile.customFields
            )
        }

        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url, options: .atomic)
        } catch {
            throw DestinationError.io("Couldn't write \(url.path): \(error.localizedDescription)")
        }
    }

    /// Refuses to overwrite or delete an existing file that Daily Log didn't write.
    private func ensureModifiable(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw DestinationError.io("Couldn't read \(url.path): \(error.localizedDescription)")
        }
        guard LocalFileOwnership.isOwned(data: data, format: profile.localFile.format) else {
            throw DestinationError.io("Refusing to modify \(url.path): the existing file was not created by Daily Log.")
        }
    }

    // MARK: Paths

    static func folderURL(config: LocalFileConfig) throws -> URL {
        let raw = config.folderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            throw DestinationError.invalidConfiguration("Set a folder path for local files.")
        }
        let expanded = (raw as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, isDirectory: true)
    }
}

/// Pure renderers and path helpers for the local file destination.
enum LocalFileRenderer {
    // MARK: Paths

    /// Resolves `<folder>/<sanitized template>.<md|jsonl>` and guarantees the result stays inside the folder.
    static func fileURL(config: LocalFileConfig, date: String) throws -> URL {
        let folder = try LocalFileDestination.folderURL(config: config)
        let base = sanitizedFileName(template: config.fileNameTemplate, date: date)
        let fileName = "\(base).\(config.format.fileExtension)"
        let url = folder.appendingPathComponent(fileName).standardizedFileURL
        let folderPath = folder.standardizedFileURL.path
        let prefix = folderPath.hasSuffix("/") ? folderPath : folderPath + "/"
        guard url.path.hasPrefix(prefix), url.path.count > prefix.count else {
            throw DestinationError.io("Refusing to write outside the configured folder: \(fileName)")
        }
        return url
    }

    /// Expands `{{date}}`, strips path separators and `..`, and collapses whitespace/newlines.
    static func sanitizedFileName(template: String, date: String) -> String {
        var name = template.replacingOccurrences(of: "{{date}}", with: date)
        for forbidden in ["/", "\\"] {
            name = name.replacingOccurrences(of: forbidden, with: "")
        }
        while name.contains("..") {
            name = name.replacingOccurrences(of: "..", with: "")
        }
        name = name
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return name.isEmpty ? date : name
    }

    // MARK: Markdown

    static func markdown(
        date: String,
        tasks: [LogTask],
        config: LocalFileConfig,
        mapping: StatusMapping,
        fields: [CustomFieldDef]
    ) -> String {
        var lines: [String] = [
            "---",
            "daily-log: true",
            "date: \(singleLine(date))",
            "tasks: \(tasks.count)",
            "---",
        ]

        if config.groupByProject {
            for group in grouped(tasks) {
                lines.append("")
                lines.append("## \(singleLine(group.name))")
                for task in group.tasks {
                    lines.append(markdownLine(task, mapping: mapping, fields: fields))
                }
            }
        } else if !tasks.isEmpty {
            lines.append("")
            for task in tasks {
                lines.append(markdownLine(task, mapping: mapping, fields: fields))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func markdownLine(_ task: LogTask, mapping: StatusMapping, fields: [CustomFieldDef]) -> String {
        let isDone = task.status == TaskStatus.completed.rawValue
        let box = isDone ? "[x]" : "[ ]"
        var line = "- \(box) \(singleLine(task.task))"

        let status = TaskStatus(raw: task.status)
        line += " — _\(singleLine(mapping.remoteLabel(for: status)))_"

        let start = task.startTime?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let end = task.endTime?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !start.isEmpty || !end.isEmpty {
            line += " (\(singleLine(start))–\(singleLine(end)))"
        }

        if let extras = task.extras {
            for field in fields {
                let key = field.normalizedKey
                let value = extras[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !value.isEmpty else { continue }
                line += " · \(key): \(singleLine(value))"
            }
        }
        return line
    }

    private static func grouped(_ tasks: [LogTask]) -> [(name: String, tasks: [LogTask])] {
        var order: [String] = []
        var buckets: [String: [LogTask]] = [:]
        for task in tasks {
            let trimmed = task.projectName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = trimmed.isEmpty ? "No Project" : trimmed
            if buckets[name] == nil {
                order.append(name)
                buckets[name] = []
            }
            buckets[name]?.append(task)
        }
        return order.map { (name: $0, tasks: buckets[$0] ?? []) }
    }

    private static func singleLine(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }

    // MARK: JSONL

    static func jsonl(
        tasks: [LogTask],
        config: LocalFileConfig,
        mapping: StatusMapping,
        fields: [CustomFieldDef]
    ) -> String {
        guard !tasks.isEmpty else { return "" }
        var lines: [String] = []
        for task in tasks {
            var pairs: [(String, String)] = [
                ("id", task.id),
                ("project", task.projectName ?? ""),
                ("project_id", task.projectId),
                ("date", task.date),
                ("task", task.task),
                ("status", mapping.remoteLabel(for: TaskStatus(raw: task.status))),
                ("start_time", task.startTime ?? ""),
                ("end_time", task.endTime ?? ""),
            ]
            for field in fields {
                let key = field.normalizedKey
                guard !key.isEmpty else { continue }
                pairs.append((key, task.extras?[key] ?? ""))
            }
            let body = pairs.map { jsonQuoted($0.0) + ":" + jsonQuoted($0.1) }
            lines.append("{\"daily_log\":true," + body.joined(separator: ",") + "}")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func jsonQuoted(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: [.withoutEscapingSlashes]),
              let wrapped = String(data: data, encoding: .utf8), wrapped.hasPrefix("["), wrapped.hasSuffix("]") else {
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\t", with: "\\t")
            return "\"\(escaped)\""
        }
        return String(wrapped.dropFirst().dropLast())
    }
}

/// Recognises files previously written by Daily Log so existing user files are never clobbered.
enum LocalFileOwnership {
    static func isOwned(data: Data, format: LocalFileFormat) -> Bool {
        guard let text = String(data: data, encoding: .utf8) else { return false }
        switch format {
        case .markdown:
            return isDailyLogMarkdown(text)
        case .jsonl:
            return isDailyLogJSONL(text)
        }
    }

    private static func isDailyLogMarkdown(_ text: String) -> Bool {
        let lines = text
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard lines.first == "---" else { return false }
        guard let close = lines.indices.dropFirst().first(where: { lines[$0] == "---" }) else { return false }
        for line in lines[1..<close] {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
            if key == "daily-log" && value == "true" { return true }
        }
        return false
    }

    private static func isDailyLogJSONL(_ text: String) -> Bool {
        let firstLine = text.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let trimmed = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return (object["daily_log"] as? Bool) == true && object["id"] != nil && object["task"] != nil
    }
}
