import Foundation

/// Sends each task to a user-configured HTTP endpoint using a body template, keeps a local
/// ledger of what was sent, and optionally reads existing tasks back from a read endpoint.
struct WebhookDestination: TaskDestination {
    let profile: ServerProfile
    let credential: String
    private let session: URLSession
    private let ledger: LocalLedger

    init(profile: ServerProfile, credential: String) {
        self.init(profile: profile, credential: credential, session: WebhookSession.shared, ledgerDirectory: nil)
    }

    /// Internal seam for tests: inject a stubbed `URLSession` and a temporary ledger directory.
    init(profile: ServerProfile, credential: String, session: URLSession, ledgerDirectory: URL? = nil) {
        self.profile = profile
        self.credential = credential
        self.session = session
        self.ledger = LocalLedger.shared(profileID: profile.id, directory: ledgerDirectory)
    }

    static func capabilities(for webhook: WebhookConfig) -> DestinationCapabilities {
        // A read endpoint adds remote listing but doesn't grant editing or deletion; write-only
        // webhooks still list tasks from the local ledger.
        [.listTasks, .listProjects, .createProjects, .pinProjects]
    }

    var capabilities: DestinationCapabilities { Self.capabilities(for: profile.webhook) }

    // MARK: Verify / test

    func verify() async throws -> ConnectionInfo {
        let webhook = profile.webhook
        let knownKeys = profile.customFields.map(\.normalizedKey)
        let today = DayFormat.api.string(from: Date())
        let sampleValues = TemplateRenderer.sampleValues(knownFieldKeys: knownKeys, date: today)

        var problems = sendValidationProblems(knownKeys: knownKeys, sampleValues: sampleValues)

        let read = webhook.read
        if let read {
            problems.append(contentsOf: urlProblems(
                rawURL: read.url,
                label: "Read URL",
                knownKeys: knownKeys,
                sampleValues: sampleValues
            ))
            if let methodProblem = Self.methodProblem(read.method, label: "Read") {
                problems.append(methodProblem)
            }
        }

        guard problems.isEmpty else {
            throw DestinationError.invalidConfiguration(problems.joined(separator: " "))
        }

        if read != nil {
            let tasks = try await tasks(date: today)
            let noun = tasks.count == 1 ? "task" : "tasks"
            return ConnectionInfo(user: nil, summary: "Webhook is configured; read endpoint returned \(tasks.count) \(noun) for today.")
        }
        return ConnectionInfo(user: nil, summary: "Webhook is configured (write-only).")
    }

    func sendTestPayload() async throws -> String {
        let today = DayFormat.api.string(from: Date())
        let task = NewTask(
            projectId: "",
            date: today,
            task: "Daily Log test — safe to ignore",
            reference: "",
            comments: "",
            status: TaskStatus.notStarted.rawValue,
            startTime: "",
            endTime: "",
            extras: [:],
            projectName: "Daily Log"
        )
        let (status, data) = try await send(task: task)
        let snippet = Self.snippet(from: data)
        return snippet.isEmpty ? "HTTP \(status)" : "HTTP \(status): \(snippet)"
    }

    func identify() async throws -> User? { nil }

    // MARK: Projects

    func projects() async throws -> [Project] {
        try await seedConfiguredProjects()
        return await ledger.projects()
    }

    private func seedConfiguredProjects() async throws {
        for name in profile.webhook.projectNames {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            _ = try await ledger.addProject(name: trimmed)
        }
    }

    func createProject(name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DestinationError.invalidConfiguration("Project name can't be empty.")
        }
        _ = try await ledger.addProject(name: trimmed)
    }

    func setPinned(projectID: String, pinned: Bool) async throws {
        try await ledger.setPinned(projectID: projectID, pinned: pinned)
    }

    // MARK: Tasks

    func tasks(date: String) async throws -> [LogTask] {
        guard let read = profile.webhook.read else {
            return await ledger.tasks(date: date)
        }

        let method = try Self.resolvedMethod(read.method, label: "Read")
        let knownKeys = profile.customFields.map(\.normalizedKey)
        let renderedURL = TemplateRenderer.renderURL(
            read.url.trimmingCharacters(in: .whitespacesAndNewlines),
            values: baseValues(date: date, knownKeys: knownKeys)
        )
        guard ServerProfile.isHTTPURL(renderedURL), let url = URL(string: renderedURL) else {
            throw DestinationError.invalidConfiguration("Read URL must be a valid http or https URL.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        try APIClient.applyAuth(to: &request, profile: profile, credential: credential)

        let (_, data) = try await perform(request)
        let items = try Self.readItems(from: data, itemsPath: read.itemsPath)

        // Seed configured project names and every project name discovered in the response before
        // resolving IDs, so listed tasks always get a stable, non-empty projectId.
        try await seedConfiguredProjects()
        for case let item as [String: Any] in items {
            if let name = Self.projectName(from: Self.value(at: read.projectKey, in: item)) {
                _ = try await ledger.addProject(name: name)
            }
        }
        let ledgerProjects = await ledger.projects()

        var result: [LogTask] = []
        for case let item as [String: Any] in items {
            guard let id = Self.stringValue(Self.value(at: read.idKey, in: item)) else { continue }
            let title = Self.stringValue(Self.value(at: read.titleKey, in: item)) ?? ""
            let rawStatus = Self.stringValue(Self.value(at: read.statusKey, in: item)) ?? ""
            let status = rawStatus.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? TaskStatus.notStarted.rawValue
                : profile.statusMapping.canonicalRaw(forRemote: rawStatus)

            let projectName = Self.projectName(from: Self.value(at: read.projectKey, in: item))
            let projectId = projectName.flatMap { name in
                ledgerProjects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.id
            } ?? ""

            result.append(LogTask(
                id: id,
                projectId: projectId,
                projectName: projectName,
                date: date,
                task: title,
                reference: nil,
                comments: nil,
                status: status,
                startTime: nil,
                endTime: nil,
                extras: nil
            ))
        }
        return result
    }

    func createTask(_ task: NewTask) async throws -> LogTask {
        _ = try await send(task: task)
        do {
            return try await ledger.add(task)
        } catch {
            // Delivery succeeded, so never fail the send or invite a duplicate retry.
            let projects = await ledger.projects()
            var delivered = LocalLedger.makeTask(task, projects: projects)
            delivered.deliveryWarning = "Sent to the webhook, but couldn't save to local history: \(error.localizedDescription)"
            return delivered
        }
    }

    func updateTask(id: String, fields: [String: String]) async throws {
        throw DestinationError.unsupported("This webhook destination can't edit tasks.")
    }

    func deleteTask(id: String) async throws {
        throw DestinationError.unsupported("This webhook destination can't delete tasks.")
    }

    // MARK: Sending

    private func send(task: NewTask) async throws -> (Int, Data) {
        let problems = sendValidationProblems()
        if let first = problems.first {
            throw DestinationError.invalidConfiguration(first)
        }
        let webhook = profile.webhook
        let method = try Self.resolvedMethod(webhook.method, label: "Webhook")
        let ledgerProjects = await ledger.projects()
        let values = values(for: task, ledgerProjects: ledgerProjects)

        let renderedURL = TemplateRenderer.renderURL(
            webhook.url.trimmingCharacters(in: .whitespacesAndNewlines),
            values: values
        )
        guard ServerProfile.isHTTPURL(renderedURL), let url = URL(string: renderedURL) else {
            throw DestinationError.invalidConfiguration("Webhook URL must be a valid http or https URL.")
        }

        let body = TemplateRenderer.render(
            template: webhook.bodyTemplate,
            contentType: webhook.contentType,
            values: values
        )

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        let contentType = webhook.contentType.trimmingCharacters(in: .whitespacesAndNewlines)
        if !contentType.isEmpty {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if method != "GET" && method != "HEAD" && !body.isEmpty {
            request.httpBody = Data(body.utf8)
        }
        try APIClient.applyAuth(to: &request, profile: profile, credential: credential)
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> (Int, Data) {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if let error = APIClient.httpError(statusCode: status, data: data) {
            throw error
        }
        return (status, data)
    }

    private func values(for task: NewTask, ledgerProjects: [Project]) -> [String: String] {
        let explicitName = task.projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        let projectName: String = {
            if !explicitName.isEmpty { return explicitName }
            return ledgerProjects.first { $0.id == task.projectId }?.name ?? ""
        }()

        var values: [String: String] = [
            "task": task.task,
            "project": projectName,
            "project_id": task.projectId,
            "status": profile.statusMapping.remoteLabel(for: TaskStatus(raw: task.status)),
            "date": task.date,
            "start_time": task.startTime,
            "end_time": task.endTime,
            "reference": task.reference,
            "comments": task.comments,
        ]
        for field in profile.customFields {
            let key = field.normalizedKey
            guard !key.isEmpty else { continue }
            // Defaults are applied at extraction/quick-add; an explicit "None" in review stays empty.
            values[key] = field.normalized(task.extras[key], fallbackToDefault: false) ?? ""
        }
        return values
    }

    private func sendValidationProblems() -> [String] {
        let knownKeys = profile.customFields.map(\.normalizedKey)
        let today = DayFormat.api.string(from: Date())
        let sampleValues = TemplateRenderer.sampleValues(knownFieldKeys: knownKeys, date: today)
        return sendValidationProblems(knownKeys: knownKeys, sampleValues: sampleValues)
    }

    private func sendValidationProblems(knownKeys: [String], sampleValues: [String: String]) -> [String] {
        let webhook = profile.webhook
        var problems: [String] = []

        if profile.authMode.requiresCredential && credential.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append("No credential is configured for this authentication mode.")
        }

        problems.append(contentsOf: urlProblems(
            rawURL: webhook.url,
            label: "Webhook URL",
            knownKeys: knownKeys,
            sampleValues: sampleValues
        ))

        if let methodProblem = Self.methodProblem(webhook.method, label: "Webhook") {
            problems.append(methodProblem)
        }

        problems.append(contentsOf: TemplateRenderer.validate(
            template: webhook.bodyTemplate,
            contentType: webhook.contentType,
            knownFieldKeys: knownKeys
        ))

        return problems
    }

    private func baseValues(date: String, knownKeys: [String]) -> [String: String] {
        var values = Dictionary(uniqueKeysWithValues: TemplateRenderer.builtInTokens.map { ($0, "") })
        values["date"] = date
        for key in knownKeys where !key.isEmpty {
            values[key] = ""
        }
        return values
    }

    // MARK: Validation helpers

    private static let allowedMethods: Set<String> = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]

    private static func methodProblem(_ raw: String, label: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let method = trimmed.uppercased()
        if method.isEmpty { return "\(label) method is required." }
        if !allowedMethods.contains(method) {
            return "\(label) method \"\(trimmed)\" isn't supported."
        }
        return nil
    }

    private static func resolvedMethod(_ raw: String, label: String) throws -> String {
        if let problem = methodProblem(raw, label: label) {
            throw DestinationError.invalidConfiguration(problem)
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private func urlProblems(
        rawURL: String,
        label: String,
        knownKeys: [String],
        sampleValues: [String: String]
    ) -> [String] {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ["\(label) is required."] }
        var problems: [String] = []
        let unknown = TemplateRenderer.unknownTokens(in: trimmed, knownKeys: knownKeys)
        if !unknown.isEmpty {
            let list = unknown.map { "{{\($0)}}" }.joined(separator: ", ")
            problems.append("Unknown token(s) \(list) in \(label).")
        }
        let rendered = TemplateRenderer.renderURL(trimmed, values: sampleValues)
        if !ServerProfile.isHTTPURL(rendered) {
            problems.append("\(label) must be a valid http or https URL.")
        }
        return problems
    }

    // MARK: Response parsing

    private static func readItems(from data: Data, itemsPath: String) throws -> [Any] {
        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw DestinationError.io("Read endpoint did not return valid JSON.")
        }

        var current: Any = json
        let parts = itemsPath.split(separator: ".", omittingEmptySubsequences: true).map(String.init)
        for part in parts {
            guard let dictionary = current as? [String: Any], let next = dictionary[part] else {
                throw DestinationError.io("Read response didn't contain \"\(itemsPath)\".")
            }
            current = next
        }
        guard let items = current as? [Any] else {
            let location = itemsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "root" : "\"\(itemsPath)\""
            throw DestinationError.io("Read response at \(location) wasn't a list.")
        }
        return items
    }

    private static func value(at keyPath: String, in dictionary: [String: Any]) -> Any? {
        let trimmed = keyPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let direct = dictionary[trimmed] { return direct }
        let parts = trimmed.split(separator: ".").map(String.init)
        guard parts.count > 1 else { return nil }
        var current: Any = dictionary
        for part in parts {
            guard let dict = current as? [String: Any], let next = dict[part] else { return nil }
            current = next
        }
        return current
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    private static func projectName(from value: Any?) -> String? {
        if let string = value as? String {
            return stringValue(string)
        }
        if let dictionary = value as? [String: Any] {
            return stringValue(dictionary["name"])
        }
        return nil
    }

    private static func snippet(from data: Data, limit: Int = 200) -> String {
        let raw = String(decoding: data, as: UTF8.self)
        let collapsed = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard collapsed.count > limit else { return collapsed }
        return String(collapsed.prefix(limit))
    }

    // MARK: Redirect safety

    /// True when both URLs share scheme, host and effective port.
    static func isSameOrigin(_ a: URL, _ b: URL) -> Bool {
        guard let aScheme = a.scheme?.lowercased(), let bScheme = b.scheme?.lowercased(),
              let aHost = a.host?.lowercased(), let bHost = b.host?.lowercased() else {
            return false
        }
        return aScheme == bScheme && aHost == bHost && effectivePort(a) == effectivePort(b)
    }

    private static func effectivePort(_ url: URL) -> Int? {
        if let port = url.port { return port }
        switch url.scheme?.lowercased() {
        case "http": return 80
        case "https": return 443
        default: return nil
        }
    }
}

/// Refuses cross-origin redirects so Authorization, Cookie and custom auth headers are never
/// forwarded to another host. Same-origin redirects (for example a path slash) are followed.
private final class WebhookRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let original = task.originalRequest?.url ?? task.currentRequest?.url,
              let target = request.url,
              let scheme = target.scheme?.lowercased(), scheme == "http" || scheme == "https",
              WebhookDestination.isSameOrigin(original, target) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

enum WebhookSession {
    static let shared: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration, delegate: WebhookRedirectDelegate(), delegateQueue: nil)
    }()
}
