import Foundation
import Testing
@testable import DailyLog

@Suite("LocalFileDestination")
struct LocalFileDestinationTests {
    private let day = "2026-12-17"

    // MARK: Helpers

    private func temporaryRoot() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("daily-log-local-file-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeProfile(
        folder: URL,
        format: LocalFileFormat = .markdown,
        template: String = "{{date}}",
        groupByProject: Bool = true,
        mapping: StatusMapping = .identity,
        fields: [CustomFieldDef] = []
    ) -> ServerProfile {
        var profile = ServerProfile(name: "Local", baseURL: "")
        profile.destinationKind = .localFile
        profile.localFile = LocalFileConfig(
            folderPath: folder.path,
            format: format,
            fileNameTemplate: template,
            groupByProject: groupByProject
        )
        profile.statusMapping = mapping
        profile.customFields = fields
        return profile
    }

    private func makeTask(
        id: String = UUID().uuidString,
        projectId: String = "p1",
        projectName: String? = "Alpha",
        date: String? = nil,
        task: String = "Do thing",
        status: String = TaskStatus.notStarted.rawValue,
        startTime: String? = nil,
        endTime: String? = nil,
        extras: [String: String]? = nil
    ) -> LogTask {
        LogTask(
            id: id,
            projectId: projectId,
            projectName: projectName,
            date: date ?? day,
            task: task,
            reference: nil,
            comments: nil,
            status: status,
            startTime: startTime,
            endTime: endTime,
            extras: extras
        )
    }

    private func config(format: LocalFileFormat = .markdown, groupByProject: Bool = true) -> LocalFileConfig {
        LocalFileConfig(folderPath: "/tmp/local-files", format: format, fileNameTemplate: "{{date}}", groupByProject: groupByProject)
    }

    // MARK: Markdown rendering

    @Test("markdown renders frontmatter, grouping, status mapping, times, custom fields and newline neutralisation")
    func markdownRendering() {
        let fields = [
            CustomFieldDef(key: "category", label: "Category"),
            CustomFieldDef(key: "tags", label: "Tags"),
        ]
        let mapping = StatusMapping(labels: [
            TaskStatus.inProgress.rawValue: "Doing",
            TaskStatus.completed.rawValue: "Done",
        ])
        let tasks = [
            makeTask(
                id: "1",
                projectId: "a",
                projectName: "Alpha",
                task: "First\nline two",
                status: TaskStatus.completed.rawValue,
                startTime: "09:00",
                endTime: "10:30",
                extras: ["category": "dev", "tags": "#swift, mac"]
            ),
            makeTask(
                id: "2",
                projectId: "b",
                projectName: "Beta",
                task: "Second",
                status: TaskStatus.inProgress.rawValue,
                extras: ["tags": "ops"]
            ),
            makeTask(id: "3", projectId: "a", projectName: "Alpha", task: "Third"),
        ]

        let output = LocalFileRenderer.markdown(
            date: day,
            tasks: tasks,
            config: config(groupByProject: true),
            mapping: mapping,
            fields: fields
        )

        let expected = """
        ---
        daily-log: true
        date: 2026-12-17
        tasks: 3
        ---

        ## Alpha
        - [x] First line two — _Done_ (09:00–10:30) · category: dev · tags: #swift, mac
        - [ ] Third — _Not Started_

        ## Beta
        - [ ] Second — _Doing_ · tags: ops

        """
        #expect(output == expected)

        let flat = LocalFileRenderer.markdown(
            date: day,
            tasks: tasks,
            config: config(groupByProject: false),
            mapping: mapping,
            fields: fields
        )
        let expectedFlat = """
        ---
        daily-log: true
        date: 2026-12-17
        tasks: 3
        ---

        - [x] First line two — _Done_ (09:00–10:30) · category: dev · tags: #swift, mac
        - [ ] Second — _Doing_ · tags: ops
        - [ ] Third — _Not Started_

        """
        #expect(flat == expectedFlat)
    }

    @Test("markdown uses No Project for tasks without a project and neutralises CRLF")
    func markdownUnassignedAndNewlines() {
        let tasks = [
            makeTask(id: "1", projectId: "", projectName: nil, task: "A\r\nB\rC"),
        ]
        let output = LocalFileRenderer.markdown(
            date: day,
            tasks: tasks,
            config: config(groupByProject: true),
            mapping: .identity,
            fields: []
        )
        #expect(output.contains("## No Project\n- [ ] A B C — _Not Started_"))
    }

    // MARK: JSONL rendering

    @Test("jsonl emits one stable-ordered object per line with mapped status, custom fields and valid escaping")
    func jsonlRendering() {
        let fields = [
            CustomFieldDef(key: "category", label: "Category"),
            CustomFieldDef(key: "tags", label: "Tags"),
        ]
        let mapping = StatusMapping(labels: [
            TaskStatus.completed.rawValue: "Done",
        ])
        let tasks = [
            makeTask(
                id: "1",
                projectId: "a",
                projectName: "Alpha",
                task: "First\nline \"two\" — café 🚀",
                status: TaskStatus.completed.rawValue,
                startTime: "09:00",
                endTime: "10:30",
                extras: ["category": "dev", "tags": "#swift, mac"]
            ),
            makeTask(
                id: "2",
                projectId: "b",
                projectName: "Beta",
                task: "Second",
                status: TaskStatus.inProgress.rawValue,
                extras: ["tags": "ops"]
            ),
        ]

        let output = LocalFileRenderer.jsonl(tasks: tasks, config: config(format: .jsonl), mapping: mapping, fields: fields)
        #expect(output.hasSuffix("\n"))
        let lines = output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(lines.count == 3)
        #expect(lines.last == "")

        let expectedFirst = ##"{"daily_log":true,"id":"1","project":"Alpha","project_id":"a","date":"2026-12-17","task":"First\nline \"two\" — café 🚀","status":"Done","start_time":"09:00","end_time":"10:30","category":"dev","tags":"#swift, mac"}"##
        #expect(lines[0] == expectedFirst)
        #expect(lines[0].hasPrefix("{\"daily_log\":true,"))

        let expectedSecond = ##"{"daily_log":true,"id":"2","project":"Beta","project_id":"b","date":"2026-12-17","task":"Second","status":"In Progress","start_time":"","end_time":"","category":"","tags":"ops"}"##
        #expect(lines[1] == expectedSecond)

        for line in lines where !line.isEmpty {
            let data = try? line.data(using: .utf8)
            let object = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            #expect(object != nil)
            #expect(object?["daily_log"] as? Bool == true)
            #expect(object?["id"] != nil)
            #expect(object?["task"] != nil)
        }
    }

    @Test("JSONL ownership requires daily_log true plus id and task on the first line")
    func jsonlOwnershipRequiresMarker() {
        func owned(_ line: String) -> Bool {
            LocalFileOwnership.isOwned(data: Data((line + "\n").utf8), format: .jsonl)
        }
        #expect(owned("{\"daily_log\":true,\"id\":\"1\",\"task\":\"x\"}"))
        #expect(!owned("{\"id\":\"1\",\"task\":\"x\"}"))
        #expect(!owned("{\"daily_log\":false,\"id\":\"1\",\"task\":\"x\"}"))
        #expect(!owned("{\"daily_log\":true,\"task\":\"x\"}"))
        #expect(!owned("{\"daily_log\":true,\"id\":\"1\"}"))
    }

    // MARK: Path handling

    @Test("file names are sanitized so templates can never escape the folder")
    func sanitizedFileNames() throws {
        let folder = URL(fileURLWithPath: "/tmp/daily-log-safe-folder", isDirectory: true)
        let escaped = LocalFileConfig(
            folderPath: folder.path,
            format: .markdown,
            fileNameTemplate: "../../escape/{{date}}/../other",
            groupByProject: true
        )
        let url = try LocalFileRenderer.fileURL(config: escaped, date: day)
        #expect(url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path)
        #expect(!url.path.contains(".."))
        #expect(url.lastPathComponent == "escape2026-12-17other.md")

        #expect(LocalFileRenderer.sanitizedFileName(template: "{{date}}", date: day) == day)
        #expect(LocalFileRenderer.sanitizedFileName(template: "notes/{{date}}", date: day) == "notes\(day)")
        #expect(LocalFileRenderer.sanitizedFileName(template: "..", date: day) == day)
        #expect(LocalFileRenderer.sanitizedFileName(template: "a\\b", date: day) == "ab")
    }

    @Test("destination writes escaped templates inside the configured folder")
    func destinationEscapedTemplateWritesInsideFolder() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("out", isDirectory: true)
        let profile = makeProfile(folder: folder, template: "../../{{date}}")
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        _ = try await destination.createTask(
            NewTask(projectId: "", date: day, task: "Inside", status: TaskStatus.notStarted.rawValue, projectName: "Alpha")
        )

        let expected = folder.appendingPathComponent("\(day).md")
        #expect(FileManager.default.fileExists(atPath: expected.path))
        let siblings = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        #expect(siblings == ["ledger", "out"])
    }

    // MARK: Destination round trip

    @Test("capabilities advertise editing and projects but not identity")
    func capabilities() {
        let profile = makeProfile(folder: URL(fileURLWithPath: "/tmp/local"))
        let destination = LocalFileDestination(profile: profile)
        #expect(destination.capabilities.contains(.listTasks))
        #expect(destination.capabilities.contains(.editTasks))
        #expect(destination.capabilities.contains(.deleteTasks))
        #expect(destination.capabilities.contains(.listProjects))
        #expect(destination.capabilities.contains(.createProjects))
        #expect(destination.capabilities.contains(.pinProjects))
        #expect(!destination.capabilities.contains(.identity))
    }

    @Test("create, update and delete round-trip through markdown files and the ledger")
    func markdownRoundTrip() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("nested/output", isDirectory: true)
        let profile = makeProfile(folder: folder)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        try await destination.createProject(name: "Alpha")
        try await destination.createProject(name: "alpha")
        let projects = try await destination.projects()
        #expect(projects.count == 1)
        #expect(projects.first?.name == "Alpha")
        let projectID = try #require(projects.first?.id)

        try await destination.setPinned(projectID: projectID, pinned: true)
        let pinned = try await destination.projects()
        #expect(pinned.first?.isPinned == true)

        let created = try await destination.createTask(
            NewTask(
                projectId: projectID,
                date: day,
                task: "Write report",
                status: TaskStatus.inProgress.rawValue,
                startTime: "09:00"
            )
        )
        let url = folder.appendingPathComponent("\(day).md")
        #expect(FileManager.default.fileExists(atPath: url.path))
        let first = try String(contentsOf: url, encoding: .utf8)
        #expect(first.contains("---\ndaily-log: true\ndate: \(day)\ntasks: 1\n---"))
        #expect(first.contains("## Alpha\n- [ ] Write report — _In Progress_ (09:00–)"))

        let listed = try await destination.tasks(date: day)
        #expect(listed.map(\.id) == [created.id])
        #expect(listed.first?.status == TaskStatus.inProgress.rawValue)

        try await destination.updateTask(id: created.id, fields: [
            "status": TaskStatus.completed.rawValue,
            "task": "Write final report",
            "end_time": "17:00",
        ])
        let second = try String(contentsOf: url, encoding: .utf8)
        #expect(second.contains("- [x] Write final report — _Completed_ (09:00–17:00)"))
        let updated = try await destination.tasks(date: day)
        #expect(updated.first?.status == TaskStatus.completed.rawValue)
        #expect(updated.first?.task == "Write final report")

        // A second task keeps the file alive when the first is deleted.
        let other = try await destination.createTask(
            NewTask(projectId: projectID, date: day, task: "Second task", status: TaskStatus.notStarted.rawValue)
        )
        try await destination.deleteTask(id: created.id)
        let third = try String(contentsOf: url, encoding: .utf8)
        #expect(third.contains("tasks: 1"))
        #expect(third.contains("- [ ] Second task — _Not Started_"))
        #expect(!third.contains("Write final report"))

        try await destination.deleteTask(id: other.id)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let remaining = try await destination.tasks(date: day)
        #expect(remaining.isEmpty)
    }

    @Test("jsonl round-trip writes mapped labels and removes the file when the day is emptied")
    func jsonlRoundTrip() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("out", isDirectory: true)
        let mapping = StatusMapping(labels: [TaskStatus.blocked.rawValue: "Waiting"])
        let fields = [CustomFieldDef(key: "category", label: "Category", options: ["dev", "ops"], defaultValue: "dev")]
        let profile = makeProfile(folder: folder, format: .jsonl, groupByProject: false, mapping: mapping, fields: fields)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        let created = try await destination.createTask(
            NewTask(
                projectId: "p1",
                date: day,
                task: "Blocked task",
                status: TaskStatus.blocked.rawValue,
                extras: ["category": "ops"],
                projectName: "Alpha"
            )
        )
        let url = folder.appendingPathComponent("\(day).jsonl")
        let content = try String(contentsOf: url, encoding: .utf8)
        let lines = content.split(separator: "\n").map(String.init)
        #expect(lines.count == 1)
        let data = Data(lines[0].utf8)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["id"] as? String == created.id)
        #expect(object["status"] as? String == "Waiting")
        #expect(object["category"] as? String == "ops")
        #expect(object["project"] as? String == "Alpha")

        try await destination.updateTask(id: created.id, fields: ["status": TaskStatus.completed.rawValue])
        let updatedContent = try String(contentsOf: url, encoding: .utf8)
        #expect(updatedContent.contains("\"status\":\"Completed\""))

        try await destination.deleteTask(id: created.id)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: Ownership

    @Test("refuses to overwrite a foreign markdown file")
    func refusesForeignMarkdown() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let foreign = folder.appendingPathComponent("\(day).md")
        try "# My notes\n\n- [ ] Not Daily Log\n".write(to: foreign, atomically: true, encoding: .utf8)

        let profile = makeProfile(folder: folder)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        do {
            _ = try await destination.createTask(
                NewTask(projectId: "p1", date: day, task: "Mine", status: TaskStatus.notStarted.rawValue, projectName: "Alpha")
            )
            Issue.record("Expected refusing to overwrite foreign markdown file")
        } catch let error as DestinationError {
            #expect(error.localizedDescription.contains("Refusing"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(try String(contentsOf: foreign, encoding: .utf8) == "# My notes\n\n- [ ] Not Daily Log\n")
        let listed = try await destination.tasks(date: day)
        #expect(listed.isEmpty)
    }

    @Test("refuses to overwrite a foreign jsonl file")
    func refusesForeignJSONL() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let foreign = folder.appendingPathComponent("\(day).jsonl")
        let original = "{\"title\":\"Not daily log\"}\n"
        try original.write(to: foreign, atomically: true, encoding: .utf8)

        let profile = makeProfile(folder: folder, format: .jsonl)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        do {
            _ = try await destination.createTask(
                NewTask(projectId: "p1", date: day, task: "Mine", status: TaskStatus.notStarted.rawValue, projectName: "Alpha")
            )
            Issue.record("Expected refusing to overwrite foreign jsonl file")
        } catch let error as DestinationError {
            #expect(error.localizedDescription.contains("Refusing"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(try String(contentsOf: foreign, encoding: .utf8) == original)
    }

    @Test("a jsonl file with id and task but no daily_log marker is treated as foreign")
    func foreignJSONLWithoutMarker() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let foreign = folder.appendingPathComponent("\(day).jsonl")
        let original = "{\"id\":\"1\",\"task\":\"Not daily log\"}\n"
        try original.write(to: foreign, atomically: true, encoding: .utf8)

        let profile = makeProfile(folder: folder, format: .jsonl)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        await #expect(throws: DestinationError.self) {
            _ = try await destination.createTask(
                NewTask(projectId: "p1", date: day, task: "Mine", status: TaskStatus.notStarted.rawValue, projectName: "Alpha")
            )
        }
        #expect(try String(contentsOf: foreign, encoding: .utf8) == original)
    }

    @Test("a markdown file with frontmatter but no daily-log marker is treated as foreign")
    func foreignFrontmatterWithoutMarker() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let foreign = folder.appendingPathComponent("\(day).md")
        let original = "---\ntitle: Journal\n---\n\nSome text\n"
        try original.write(to: foreign, atomically: true, encoding: .utf8)

        let profile = makeProfile(folder: folder)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )
        await #expect(throws: DestinationError.self) {
            _ = try await destination.createTask(
                NewTask(projectId: "p1", date: day, task: "Mine", status: TaskStatus.notStarted.rawValue, projectName: "Alpha")
            )
        }
        #expect(try String(contentsOf: foreign, encoding: .utf8) == original)
    }

    // MARK: Rollback on failed writes

    @Test("createTask rolls back the ledger entry when the day file can't be written")
    func createRollsBackOnWriteFailure() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let blocker = root.appendingPathComponent("not-a-folder")
        try Data("x".utf8).write(to: blocker)
        let profile = makeProfile(folder: blocker)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        await #expect(throws: DestinationError.self) {
            _ = try await destination.createTask(
                NewTask(projectId: "p1", date: day, task: "Never written", status: TaskStatus.notStarted.rawValue, projectName: "Alpha")
            )
        }
        let listed = try await destination.tasks(date: day)
        #expect(listed.isEmpty)
    }

    @Test("updateTask restores the ledger snapshot when the day file write fails")
    func updateRollsBackOnWriteFailure() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("out", isDirectory: true)
        let profile = makeProfile(folder: folder)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )
        let created = try await destination.createTask(
            NewTask(projectId: "p1", date: day, task: "Original", status: TaskStatus.notStarted.rawValue, projectName: "Alpha")
        )
        let url = folder.appendingPathComponent("\(day).md")
        let foreign = "# Foreign notes\n"
        try foreign.write(to: url, atomically: true, encoding: .utf8)

        await #expect(throws: DestinationError.self) {
            try await destination.updateTask(id: created.id, fields: [
                "task": "Changed",
                "status": TaskStatus.completed.rawValue,
                "end_time": "12:00",
            ])
        }
        let listed = try await destination.tasks(date: day)
        #expect(listed.count == 1)
        #expect(listed.first?.task == "Original")
        #expect(listed.first?.status == TaskStatus.notStarted.rawValue)
        #expect(listed.first?.endTime == nil)
        #expect(try String(contentsOf: url, encoding: .utf8) == foreign)
    }

    @Test("deleteTask restores the removed record and its order when the day file write fails")
    func deleteRollsBackOnWriteFailure() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("out", isDirectory: true)
        let profile = makeProfile(folder: folder)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )
        let first = try await destination.createTask(
            NewTask(projectId: "p1", date: day, task: "First", status: TaskStatus.notStarted.rawValue, projectName: "Alpha")
        )
        let second = try await destination.createTask(
            NewTask(projectId: "p1", date: day, task: "Second", status: TaskStatus.notStarted.rawValue, projectName: "Alpha")
        )
        let url = folder.appendingPathComponent("\(day).md")
        let foreign = "# Foreign notes\n"
        try foreign.write(to: url, atomically: true, encoding: .utf8)

        await #expect(throws: DestinationError.self) {
            try await destination.deleteTask(id: first.id)
        }
        let listed = try await destination.tasks(date: day)
        #expect(listed.map(\.id) == [first.id, second.id])
        #expect(listed.map(\.task) == ["First", "Second"])
        #expect(try String(contentsOf: url, encoding: .utf8) == foreign)
    }

    @Test("a failed rollback surfaces an io error that says local history may be out of sync")
    func rollbackFailureMentionsOutOfSync() {
        let error = LocalFileDestination.rollbackFailure(
            original: DestinationError.io("Couldn't write day file"),
            rollback: DestinationError.io("Couldn't save local history")
        )
        guard case DestinationError.io(let message) = error else {
            Issue.record("Expected io error, got \(error)")
            return
        }
        #expect(message.contains("Couldn't write day file"))
        #expect(message.contains("Local history may be out of sync"))
        #expect(message.contains("Couldn't save local history"))
    }

    // MARK: Verify

    @Test("verify creates a missing folder, proves it writable and reports the path")
    func verifyWritable() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("new/nested/out", isDirectory: true)
        let profile = makeProfile(folder: folder)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        let info = try await destination.verify()
        #expect(info.user == nil)
        #expect(info.summary == "Writing to \(folder.path)")
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(leftovers.isEmpty)
    }

    @Test("verify rejects an empty folder path with invalidConfiguration")
    func verifyEmptyFolder() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        var profile = makeProfile(folder: root)
        profile.localFile.folderPath = "   "
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        do {
            _ = try await destination.verify()
            Issue.record("Expected invalidConfiguration")
        } catch let error as DestinationError {
            guard case .invalidConfiguration = error else {
                Issue.record("Expected invalidConfiguration, got \(error)")
                return
            }
            #expect(!error.localizedDescription.isEmpty)
        }
    }

    @Test("verify fails with io when the configured folder is a file")
    func verifyFolderIsFile() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let blocker = root.appendingPathComponent("not-a-folder")
        try Data("x".utf8).write(to: blocker)
        let profile = makeProfile(folder: blocker)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        do {
            _ = try await destination.verify()
            Issue.record("Expected io error")
        } catch let error as DestinationError {
            guard case .io = error else {
                Issue.record("Expected io error, got \(error)")
                return
            }
            #expect(!error.localizedDescription.isEmpty)
        }
    }

    @Test("verify fails with io when the folder is read-only")
    func verifyReadOnlyFolder() async throws {
        let root = temporaryRoot()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent("readonly").path)
            try? FileManager.default.removeItem(at: root)
        }
        let folder = root.appendingPathComponent("readonly", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        let profile = makeProfile(folder: folder)
        let destination = LocalFileDestination(
            profile: profile,
            ledgerDirectory: root.appendingPathComponent("ledger", isDirectory: true)
        )

        do {
            _ = try await destination.verify()
            Issue.record("Expected io error for read-only folder")
        } catch let error as DestinationError {
            guard case .io = error else {
                Issue.record("Expected io error, got \(error)")
                return
            }
            #expect(!error.localizedDescription.isEmpty)
        }
    }
}
