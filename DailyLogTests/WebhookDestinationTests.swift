import Foundation
import Testing
@testable import DailyLog

private final class StubURLProtocol: URLProtocol {
    struct Stub {
        var status: Int = 200
        var headers: [String: String] = [:]
        var body: Data = Data()
    }

    struct Recorded {
        let request: URLRequest
        let body: Data?
    }

    private static let lock = NSLock()
    private static var handler: ((URLRequest) -> Stub)?
    private static var recorded: [Recorded] = []

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        handler = nil
        recorded = []
    }

    static func setHandler(_ newHandler: @escaping (URLRequest) -> Stub) {
        lock.lock()
        defer { lock.unlock() }
        handler = newHandler
    }

    static var requests: [Recorded] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private static func readBody(from stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 {
                data.append(buffer, count: count)
            } else {
                break
            }
        }
        return data
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = self.request
        let body = request.httpBody ?? Self.readBody(from: request.httpBodyStream)

        Self.lock.lock()
        Self.recorded.append(Recorded(request: request, body: body))
        let currentHandler = Self.handler
        Self.lock.unlock()

        let stub = currentHandler?(request) ?? Stub()
        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: stub.status,
                httpVersion: "HTTP/1.1",
                headerFields: stub.headers
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !stub.body.isEmpty {
            client?.urlProtocol(self, didLoad: stub.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Webhook destination", .serialized)
struct WebhookDestinationTests {
    // MARK: Helpers

    private func tempDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WebhookDestinationTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func makeWebhook(
        url: String = "https://hooks.example.com/log",
        method: String = "POST",
        contentType: String = "application/json",
        bodyTemplate: String = WebhookConfig.defaultBodyTemplate,
        projectNames: [String] = [],
        read: WebhookReadConfig? = nil
    ) -> WebhookConfig {
        var webhook = WebhookConfig()
        webhook.url = url
        webhook.method = method
        webhook.contentType = contentType
        webhook.bodyTemplate = bodyTemplate
        webhook.projectNames = projectNames
        webhook.read = read
        return webhook
    }

    private func makeProfile(
        webhook: WebhookConfig,
        authMode: AuthMode = .none,
        customHeaders: [CustomHeader] = [],
        statusMapping: StatusMapping = .identity,
        customFields: [CustomFieldDef] = []
    ) -> ServerProfile {
        var profile = ServerProfile(
            name: "Webhook Test",
            baseURL: "https://unused.example",
            authMode: authMode,
            customHeaders: customHeaders
        )
        profile.destinationKind = .webhook
        profile.webhook = webhook
        profile.statusMapping = statusMapping
        profile.customFields = customFields
        return profile
    }

    private func makeTask(
        projectId: String = "",
        projectName: String = "",
        date: String = "2026-12-17",
        task: String = "Write the report",
        reference: String = "",
        comments: String = "",
        status: String = TaskStatus.notStarted.rawValue,
        startTime: String = "",
        endTime: String = "",
        extras: [String: String] = [:]
    ) -> NewTask {
        NewTask(
            projectId: projectId,
            date: date,
            task: task,
            reference: reference,
            comments: comments,
            status: status,
            startTime: startTime,
            endTime: endTime,
            extras: extras,
            projectName: projectName
        )
    }

    // MARK: Create task

    @Test("createTask renders URL and body, applies auth, and writes to the ledger after 2xx")
    func createTaskRendersAndSends() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in
            StubURLProtocol.Stub(status: 201, headers: ["Content-Type": "application/json"], body: Data(#"{"ok":true}"#.utf8))
        }
        let directory = tempDirectory()
        let template = """
        {
          "task": {{task}},
          "project": {{project}},
          "project_id": {{project_id}},
          "status": {{status}},
          "date": {{date}},
          "start_time": {{start_time}},
          "end_time": {{end_time}},
          "reference": {{reference}},
          "comments": {{comments}},
          "category": {{category}}
        }
        """
        let profile = makeProfile(
            webhook: makeWebhook(url: "https://hooks.example.com/log/{{date}}", bodyTemplate: template),
            authMode: .bearer,
            statusMapping: StatusMapping(labels: ["In Progress": "doing"]),
            customFields: [
                CustomFieldDef(key: "category", label: "Category", options: ["work", "home"], defaultValue: "work")
            ]
        )
        let destination = WebhookDestination(
            profile: profile,
            credential: " tok_123 ",
            session: makeSession(),
            ledgerDirectory: directory
        )
        let task = makeTask(
            projectId: "p1",
            projectName: "Alpha",
            date: "2026-12-17",
            task: "Ship \"it\"\nnow",
            reference: "REF-1",
            comments: "a note",
            status: TaskStatus.inProgress.rawValue,
            startTime: "09:00",
            endTime: "10:00",
            extras: ["category": "home"]
        )

        let created = try await destination.createTask(task)

        let recorded = try #require(StubURLProtocol.requests.first)
        #expect(recorded.request.url?.absoluteString == "https://hooks.example.com/log/2026-12-17")
        #expect(recorded.request.httpMethod == "POST")
        #expect(recorded.request.value(forHTTPHeaderField: "Authorization") == "Bearer tok_123")
        #expect(recorded.request.value(forHTTPHeaderField: "Content-Type") == "application/json")

        let bodyData = try #require(recorded.body)
        let object = try JSONSerialization.jsonObject(with: bodyData)
        let json = try #require(object as? [String: Any])
        #expect(json["task"] as? String == "Ship \"it\"\nnow")
        #expect(json["project"] as? String == "Alpha")
        #expect(json["project_id"] as? String == "p1")
        #expect(json["status"] as? String == "doing")
        #expect(json["date"] as? String == "2026-12-17")
        #expect(json["start_time"] as? String == "09:00")
        #expect(json["end_time"] as? String == "10:00")
        #expect(json["reference"] as? String == "REF-1")
        #expect(json["comments"] as? String == "a note")
        #expect(json["category"] as? String == "home")

        let ledger = LocalLedger(profileID: profile.id, directory: directory)
        let saved = await ledger.tasks(date: "2026-12-17")
        #expect(saved.count == 1)
        #expect(saved.first?.id == created.id)
        #expect(saved.first?.task == "Ship \"it\"\nnow")
        #expect(saved.first?.projectName == "Alpha")
    }

    @Test("createTask applies headers for each AuthMode and custom headers")
    func createTaskAuthModes() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200) }
        let session = makeSession()
        let simpleTemplate = "{\"task\": {{task}}}"
        let task = makeTask()

        let apiKeyProfile = makeProfile(
            webhook: makeWebhook(bodyTemplate: simpleTemplate),
            authMode: .apiKey(header: "X-API-Key", prefix: "Token")
        )
        _ = try await WebhookDestination(
            profile: apiKeyProfile,
            credential: " key-abc ",
            session: session,
            ledgerDirectory: tempDirectory()
        ).createTask(task)

        let cookieProfile = makeProfile(
            webhook: makeWebhook(bodyTemplate: simpleTemplate),
            authMode: .cookie(name: "app_session", sendOrigin: true)
        )
        _ = try await WebhookDestination(
            profile: cookieProfile,
            credential: "sess-123",
            session: session,
            ledgerDirectory: tempDirectory()
        ).createTask(task)

        let noneProfile = makeProfile(
            webhook: makeWebhook(bodyTemplate: simpleTemplate),
            authMode: .none,
            customHeaders: [
                CustomHeader(id: UUID(), name: "X-Trace", value: "abc", enabled: true),
                CustomHeader(id: UUID(), name: "X-Off", value: "no", enabled: false),
            ]
        )
        _ = try await WebhookDestination(
            profile: noneProfile,
            credential: "",
            session: session,
            ledgerDirectory: tempDirectory()
        ).createTask(task)

        let requests = StubURLProtocol.requests
        #expect(requests.count == 3)

        let apiKeyRequest = requests[0].request
        #expect(apiKeyRequest.value(forHTTPHeaderField: "X-API-Key") == "Token key-abc")
        #expect(apiKeyRequest.value(forHTTPHeaderField: "Authorization") == nil)

        let cookieRequest = requests[1].request
        #expect(cookieRequest.value(forHTTPHeaderField: "Cookie") == "app_session=sess-123")
        #expect(cookieRequest.value(forHTTPHeaderField: "Origin") == "https://hooks.example.com")

        let noneRequest = requests[2].request
        #expect(noneRequest.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(noneRequest.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(noneRequest.value(forHTTPHeaderField: "X-Trace") == "abc")
        #expect(noneRequest.value(forHTTPHeaderField: "X-Off") == nil)
    }

    @Test("createTask percent-encodes form-urlencoded bodies")
    func createTaskFormBody() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200) }
        let profile = makeProfile(
            webhook: makeWebhook(
                contentType: "application/x-www-form-urlencoded",
                bodyTemplate: "task={{task}}&project={{project}}"
            )
        )
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )
        _ = try await destination.createTask(makeTask(projectName: "Alpha", task: "a b&c=d"))

        let recorded = try #require(StubURLProtocol.requests.first)
        #expect(recorded.request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        let body = String(decoding: try #require(recorded.body), as: UTF8.self)
        #expect(body == "task=a%20b%26c%3Dd&project=Alpha")
    }

    @Test("createTask maps 401 to unauthorized and does not write to the ledger")
    func createTaskUnauthorized() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 401, body: Data(#"{"error":"nope"}"#.utf8)) }
        let directory = tempDirectory()
        let profile = makeProfile(webhook: makeWebhook())
        let destination = WebhookDestination(
            profile: profile,
            credential: "bad",
            session: makeSession(),
            ledgerDirectory: directory
        )

        do {
            _ = try await destination.createTask(makeTask())
            Issue.record("Expected APIError.unauthorized")
        } catch APIError.unauthorized {
            // Expected.
        } catch {
            Issue.record("Expected APIError.unauthorized, got \(error)")
        }

        let ledger = LocalLedger(profileID: profile.id, directory: directory)
        let saved = await ledger.tasks(date: "2026-12-17")
        #expect(saved.isEmpty)
    }

    @Test("createTask maps 500 to server error and does not write to the ledger")
    func createTaskServerError() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 500, body: Data(#"{"error":"boom"}"#.utf8)) }
        let directory = tempDirectory()
        let profile = makeProfile(webhook: makeWebhook())
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: directory
        )

        do {
            _ = try await destination.createTask(makeTask())
            Issue.record("Expected APIError.server(500, boom)")
        } catch APIError.server(let code, let message) {
            #expect(code == 500)
            #expect(message == "boom")
        } catch {
            Issue.record("Expected APIError.server, got \(error)")
        }

        let ledger = LocalLedger(profileID: profile.id, directory: directory)
        let saved = await ledger.tasks(date: "2026-12-17")
        #expect(saved.isEmpty)
    }

    @Test("send keeps an explicit None choice without re-applying custom-field defaults")
    func sendDoesNotReapplyCustomFieldDefaults() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200) }
        let template = """
        {
          "task": {{task}},
          "category": {{category}}
        }
        """
        let profile = makeProfile(
            webhook: makeWebhook(bodyTemplate: template),
            customFields: [
                CustomFieldDef(key: "category", label: "Category", options: ["work", "home"], defaultValue: "work")
            ]
        )
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )

        _ = try await destination.createTask(makeTask(extras: ["category": ""]))
        _ = try await destination.createTask(makeTask(extras: [:]))

        let requests = StubURLProtocol.requests
        #expect(requests.count == 2)
        for recorded in requests {
            let object = try JSONSerialization.jsonObject(with: try #require(recorded.body)) as? [String: Any]
            #expect(object?["category"] as? String == "")
        }
    }

    @Test("send validates template, URL and method before making a request")
    func validationBeforeSend() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200) }

        func expectInvalid(_ profile: ServerProfile, ledgerDirectory: URL) async {
            let destination = WebhookDestination(
                profile: profile,
                credential: "",
                session: makeSession(),
                ledgerDirectory: ledgerDirectory
            )
            do {
                _ = try await destination.createTask(makeTask())
                Issue.record("Expected DestinationError.invalidConfiguration from createTask")
            } catch DestinationError.invalidConfiguration {
                // Expected.
            } catch {
                Issue.record("Expected DestinationError.invalidConfiguration, got \(error)")
            }
            do {
                _ = try await destination.sendTestPayload()
                Issue.record("Expected DestinationError.invalidConfiguration from sendTestPayload")
            } catch DestinationError.invalidConfiguration {
                // Expected.
            } catch {
                Issue.record("Expected DestinationError.invalidConfiguration, got \(error)")
            }
        }

        await expectInvalid(
            makeProfile(webhook: makeWebhook(bodyTemplate: "{\"task\": \"{{task}}\"}")),
            ledgerDirectory: tempDirectory()
        )
        await expectInvalid(
            makeProfile(webhook: makeWebhook(bodyTemplate: "{\"task\": {{mystery}}}")),
            ledgerDirectory: tempDirectory()
        )
        await expectInvalid(
            makeProfile(webhook: makeWebhook(method: "TELEPORT")),
            ledgerDirectory: tempDirectory()
        )
        await expectInvalid(
            makeProfile(webhook: makeWebhook(url: "ftp://hooks.example.com/log")),
            ledgerDirectory: tempDirectory()
        )

        #expect(StubURLProtocol.requests.isEmpty)
    }

    @Test("createTask returns the delivered task with a warning when local history can't be saved")
    func deliveredButNotRecorded() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 201, body: Data(#"{"ok":true}"#.utf8)) }
        let root = tempDirectory()
        let blocker = root.appendingPathComponent("ledger-is-a-file")
        try Data("x".utf8).write(to: blocker)
        let profile = makeProfile(webhook: makeWebhook())
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: blocker
        )

        let created = try await destination.createTask(
            makeTask(projectName: "Alpha", task: "Delivered once")
        )
        #expect(created.task == "Delivered once")
        #expect(created.projectName == "Alpha")
        #expect(!created.id.isEmpty)
        let warning = try #require(created.deliveryWarning)
        #expect(warning.contains("local history"))
        #expect(StubURLProtocol.requests.count == 1)
    }

    @Test("concurrent createTask calls share one ledger and lose no tasks")
    func concurrentCreateTasks() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200) }
        let directory = tempDirectory()
        let profile = makeProfile(webhook: makeWebhook())
        let destinations = (0..<8).map { _ in
            WebhookDestination(
                profile: profile,
                credential: "",
                session: makeSession(),
                ledgerDirectory: directory
            )
        }

        let newTasks = (0..<8).map { makeTask(task: "Concurrent \($0)") }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, destination) in destinations.enumerated() {
                let newTask = newTasks[index]
                group.addTask {
                    _ = try await destination.createTask(newTask)
                }
            }
            try await group.waitForAll()
        }

        let ledger = LocalLedger(profileID: profile.id, directory: directory)
        let saved = await ledger.tasks(date: "2026-12-17")
        #expect(saved.count == 8)
        #expect(Set(saved.map(\.task)) == Set((0..<8).map { "Concurrent \($0)" }))
    }

    // MARK: Projects

    @Test("projects merges configured names with ledger projects and keeps stable IDs")
    func projectsMerge() async throws {
        let profile = makeProfile(webhook: makeWebhook(projectNames: ["Alpha", "Beta"]))
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )

        let first = try await destination.projects()
        #expect(first.map(\.name) == ["Alpha", "Beta"])
        let again = try await destination.projects()
        #expect(again.map(\.id) == first.map(\.id))

        try await destination.createProject(name: "alpha")
        try await destination.createProject(name: "Gamma")
        let merged = try await destination.projects()
        #expect(merged.map(\.name) == ["Alpha", "Beta", "Gamma"])

        let alpha = try #require(merged.first { $0.name == "Alpha" })
        try await destination.setPinned(projectID: alpha.id, pinned: true)
        let pinned = try await destination.projects()
        #expect(pinned.first { $0.id == alpha.id }?.isPinned == true)
    }

    // MARK: Tasks read

    @Test("tasks without a read config returns ledger tasks for that date")
    func tasksWithoutRead() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200) }
        let profile = makeProfile(webhook: makeWebhook())
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )

        let created = try await destination.createTask(makeTask(date: "2026-12-17", task: "One"))
        _ = try await destination.createTask(makeTask(date: "2026-12-18", task: "Two"))

        let tasks = try await destination.tasks(date: "2026-12-17")
        #expect(tasks.map(\.id) == [created.id])
        #expect(StubURLProtocol.requests.count == 2)
    }

    @Test("tasks with read maps nested items, status mapping, and project names")
    func tasksWithReadMaps() async throws {
        StubURLProtocol.reset()
        let payload = """
        {
          "data": {
            "tasks": [
              { "id": "r1", "title": "Server task", "status": "doing", "project": "Alpha" },
              { "id": 2, "title": "Second task", "status": "custom-label", "project": { "name": "Beta" } },
              { "title": "No id" }
            ]
          }
        }
        """
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200, body: Data(payload.utf8)) }

        let read = WebhookReadConfig(
            url: "https://read.example.com/tasks?date={{date}}",
            method: "GET",
            itemsPath: "data.tasks",
            idKey: "id",
            titleKey: "title",
            statusKey: "status",
            projectKey: "project"
        )
        let profile = makeProfile(
            webhook: makeWebhook(projectNames: ["Alpha", "Beta"], read: read),
            authMode: .bearer,
            statusMapping: StatusMapping(labels: ["In Progress": "doing"])
        )
        let destination = WebhookDestination(
            profile: profile,
            credential: "tok",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )
        _ = try await destination.projects()

        let tasks = try await destination.tasks(date: "2026-12-17")

        let recorded = try #require(StubURLProtocol.requests.first)
        #expect(recorded.request.url?.absoluteString == "https://read.example.com/tasks?date=2026-12-17")
        #expect(recorded.request.httpMethod == "GET")
        #expect(recorded.request.value(forHTTPHeaderField: "Authorization") == "Bearer tok")

        #expect(tasks.count == 2)
        #expect(tasks[0].id == "r1")
        #expect(tasks[0].task == "Server task")
        #expect(tasks[0].status == TaskStatus.inProgress.rawValue)
        #expect(tasks[0].projectName == "Alpha")
        #expect(!tasks[0].projectId.isEmpty)
        #expect(tasks[0].date == "2026-12-17")

        #expect(tasks[1].id == "2")
        #expect(tasks[1].task == "Second task")
        #expect(tasks[1].status == "custom-label")
        #expect(tasks[1].projectName == "Beta")
        #expect(!tasks[1].projectId.isEmpty)
    }

    @Test("tasks with read seeds configured and discovered project names so project IDs are never empty")
    func tasksWithReadSeedsProjects() async throws {
        StubURLProtocol.reset()
        let payload = """
        {
          "data": {
            "tasks": [
              { "id": "r1", "title": "Configured", "status": "In Progress", "project": "Alpha" },
              { "id": "r2", "title": "Discovered", "status": "In Progress", "project": "Gamma" }
            ]
          }
        }
        """
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200, body: Data(payload.utf8)) }
        let read = WebhookReadConfig(
            url: "https://read.example.com/tasks?date={{date}}",
            method: "GET",
            itemsPath: "data.tasks"
        )
        let profile = makeProfile(webhook: makeWebhook(projectNames: ["Alpha"], read: read))
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )

        // Deliberately do not call projects() first: tasks(date:) must seed names itself.
        let tasks = try await destination.tasks(date: "2026-12-17")
        #expect(tasks.count == 2)
        #expect(!tasks[0].projectId.isEmpty)
        #expect(!tasks[1].projectId.isEmpty)

        let projects = try await destination.projects()
        #expect(projects.map(\.name).sorted() == ["Alpha", "Gamma"])
        #expect(tasks[0].projectId == projects.first { $0.name == "Alpha" }?.id)
        #expect(tasks[1].projectId == projects.first { $0.name == "Gamma" }?.id)
    }

    @Test("concurrent projects() and tasks(date:) resolve the same seeded project ID")
    func tasksAndProjectsConcurrentSeed() async throws {
        StubURLProtocol.reset()
        let payload = """
        {"data":{"tasks":[{"id":"r1","title":"Server task","status":"In Progress","project":"Alpha"}]}}
        """
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200, body: Data(payload.utf8)) }
        let read = WebhookReadConfig(
            url: "https://read.example.com/tasks?date={{date}}",
            method: "GET",
            itemsPath: "data.tasks"
        )
        let directory = tempDirectory()
        let profile = makeProfile(webhook: makeWebhook(projectNames: ["Alpha"], read: read))
        let projectsDestination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: directory
        )
        let tasksDestination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: directory
        )

        async let projects = projectsDestination.projects()
        async let tasks = tasksDestination.tasks(date: "2026-12-17")
        let resolvedProjects = try await projects
        let resolvedTasks = try await tasks

        let alpha = try #require(resolvedProjects.first { $0.name == "Alpha" })
        #expect(resolvedTasks.count == 1)
        #expect(resolvedTasks.first?.projectId == alpha.id)
    }

    @Test("tasks with read surfaces HTTP, JSON and path errors without crashing")
    func tasksWithReadErrors() async throws {
        StubURLProtocol.reset()
        let read = WebhookReadConfig(url: "https://read.example.com/tasks", method: "GET", itemsPath: "data.tasks")
        let profile = makeProfile(webhook: makeWebhook(read: read))
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )

        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 401) }
        do {
            _ = try await destination.tasks(date: "2026-12-17")
            Issue.record("Expected APIError.unauthorized")
        } catch APIError.unauthorized {
            // Expected.
        } catch {
            Issue.record("Expected APIError.unauthorized, got \(error)")
        }

        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200, body: Data("not json".utf8)) }
        do {
            _ = try await destination.tasks(date: "2026-12-17")
            Issue.record("Expected DestinationError.io")
        } catch DestinationError.io {
            // Expected.
        } catch {
            Issue.record("Expected DestinationError.io, got \(error)")
        }

        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200, body: Data(#"{"other":[]}"#.utf8)) }
        do {
            _ = try await destination.tasks(date: "2026-12-17")
            Issue.record("Expected DestinationError.io")
        } catch DestinationError.io {
            // Expected.
        } catch {
            Issue.record("Expected DestinationError.io, got \(error)")
        }
    }

    // MARK: Verify / test payload

    @Test("verify validates a write-only configuration without sending requests")
    func verifyWriteOnly() async throws {
        StubURLProtocol.reset()
        let profile = makeProfile(
            webhook: makeWebhook(url: "https://hooks.example.com/log/{{date}}"),
            authMode: .none
        )
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )

        let info = try await destination.verify()
        #expect(info.user == nil)
        #expect(!info.summary.isEmpty)
        #expect(StubURLProtocol.requests.isEmpty)
    }

    @Test("verify rejects invalid URLs, methods, templates and unknown tokens")
    func verifyRejectsInvalidConfiguration() async throws {
        func expectInvalid(_ destination: WebhookDestination) async {
            do {
                _ = try await destination.verify()
                Issue.record("Expected DestinationError.invalidConfiguration")
            } catch DestinationError.invalidConfiguration {
                // Expected.
            } catch {
                Issue.record("Expected DestinationError.invalidConfiguration, got \(error)")
            }
        }

        let badURL = WebhookDestination(
            profile: makeProfile(webhook: makeWebhook(url: "ftp://hooks.example.com/log")),
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )
        await expectInvalid(badURL)

        let badMethod = WebhookDestination(
            profile: makeProfile(webhook: makeWebhook(method: "TELEPORT")),
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )
        await expectInvalid(badMethod)

        let unknownToken = WebhookDestination(
            profile: makeProfile(webhook: makeWebhook(bodyTemplate: "{\"task\": {{mystery}}}")),
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )
        await expectInvalid(unknownToken)

        let quotedToken = WebhookDestination(
            profile: makeProfile(webhook: makeWebhook(bodyTemplate: "{\"task\": \"{{task}}\"}")),
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )
        await expectInvalid(quotedToken)

        let missingCredential = WebhookDestination(
            profile: makeProfile(webhook: makeWebhook(), authMode: .bearer),
            credential: "   ",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )
        await expectInvalid(missingCredential)
    }

    @Test("verify with read performs a read request for today")
    func verifyWithRead() async throws {
        StubURLProtocol.reset()
        let today = DayFormat.api.string(from: Date())
        StubURLProtocol.setHandler { _ in StubURLProtocol.Stub(status: 200, body: Data("[]".utf8)) }
        let read = WebhookReadConfig(url: "https://read.example.com/tasks?date={{date}}", method: "GET", itemsPath: "")
        let profile = makeProfile(webhook: makeWebhook(read: read))
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )

        let info = try await destination.verify()
        #expect(info.user == nil)
        #expect(info.summary.contains("0"))

        let recorded = try #require(StubURLProtocol.requests.first)
        #expect(recorded.request.url?.absoluteString == "https://read.example.com/tasks?date=\(today)")
        #expect(recorded.request.httpMethod == "GET")
    }

    @Test("sendTestPayload sends a marked sample and does not write to the ledger")
    func sendTestPayload() async throws {
        StubURLProtocol.reset()
        let longBody = String(repeating: "A", count: 500)
        StubURLProtocol.setHandler { _ in
            StubURLProtocol.Stub(status: 200, headers: ["Content-Type": "text/plain"], body: Data(longBody.utf8))
        }
        let directory = tempDirectory()
        let profile = makeProfile(webhook: makeWebhook(), authMode: .bearer)
        let destination = WebhookDestination(
            profile: profile,
            credential: "tok",
            session: makeSession(),
            ledgerDirectory: directory
        )

        let result = try await destination.sendTestPayload()
        #expect(result.hasPrefix("HTTP 200"))
        let snippet = result.replacingOccurrences(of: "HTTP 200: ", with: "")
        #expect(snippet.count <= 200)

        let recorded = try #require(StubURLProtocol.requests.first)
        let bodyData = try #require(recorded.body)
        let object = try JSONSerialization.jsonObject(with: bodyData)
        let json = try #require(object as? [String: Any])
        #expect(json["task"] as? String == "Daily Log test — safe to ignore")
        #expect(json["project"] as? String == "Daily Log")
        #expect(json["date"] as? String == DayFormat.api.string(from: Date()))

        let ledger = LocalLedger(profileID: profile.id, directory: directory)
        let saved = await ledger.tasks(date: DayFormat.api.string(from: Date()))
        #expect(saved.isEmpty)
    }

    // MARK: Capabilities / security

    @Test("capabilities exclude edit, delete and identity; update and delete are unsupported")
    func capabilitiesAndUnsupported() async throws {
        let profile = makeProfile(webhook: makeWebhook())
        let destination = WebhookDestination(
            profile: profile,
            credential: "",
            session: makeSession(),
            ledgerDirectory: tempDirectory()
        )

        #expect(destination.capabilities.contains(.listTasks))
        #expect(destination.capabilities.contains(.listProjects))
        #expect(destination.capabilities.contains(.createProjects))
        #expect(destination.capabilities.contains(.pinProjects))
        #expect(!destination.capabilities.contains(.editTasks))
        #expect(!destination.capabilities.contains(.deleteTasks))
        #expect(!destination.capabilities.contains(.identity))

        let user = try await destination.identify()
        #expect(user == nil)

        do {
            try await destination.updateTask(id: "x", fields: ["task": "New"])
            Issue.record("Expected DestinationError.unsupported")
        } catch DestinationError.unsupported {
            // Expected.
        } catch {
            Issue.record("Expected DestinationError.unsupported, got \(error)")
        }

        do {
            try await destination.deleteTask(id: "x")
            Issue.record("Expected DestinationError.unsupported")
        } catch DestinationError.unsupported {
            // Expected.
        } catch {
            Issue.record("Expected DestinationError.unsupported, got \(error)")
        }
    }

    @Test("cross-origin redirect detection refuses other hosts, ports and schemes")
    func redirectOriginCheck() throws {
        let base = try #require(URL(string: "https://hooks.example.com/log"))
        #expect(WebhookDestination.isSameOrigin(base, try #require(URL(string: "https://hooks.example.com/other"))))
        #expect(WebhookDestination.isSameOrigin(base, try #require(URL(string: "https://hooks.example.com:443/log"))))
        #expect(!WebhookDestination.isSameOrigin(base, try #require(URL(string: "https://evil.example.com/log"))))
        #expect(!WebhookDestination.isSameOrigin(base, try #require(URL(string: "https://hooks.example.com:8443/log"))))
        #expect(!WebhookDestination.isSameOrigin(base, try #require(URL(string: "http://hooks.example.com/log"))))
    }
}
