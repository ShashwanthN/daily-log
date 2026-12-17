import Foundation

enum APIError: LocalizedError {
    case invalidConfiguration
    case noSession
    case unauthorized
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "Server URL is invalid. Check your server settings."
        case .noSession:
            return "No credential is configured. Sign in from Settings."
        case .unauthorized:
            return "Session expired. Update your credential in Settings."
        case .server(let code, let message):
            return message.isEmpty ? "Error \(code)" : message
        }
    }
}

/// Client for a configurable Daily Log server.
struct APIClient: Sendable {
    let profile: ServerProfile
    let credential: String

    private struct Ignored: Decodable {}
    private struct UserBox: Decodable { var user: User }
    struct UserResponse: Decodable {
        let user: User

        init(from decoder: Decoder) throws {
            if let boxed = try? UserBox(from: decoder) {
                user = boxed.user
            } else {
                user = try User(from: decoder)
            }
        }
    }
    private struct ProjectsBox: Decodable { var projects: [Project] }
    private struct TasksBox: Decodable { var tasks: [LogTask] }
    private struct TaskBox: Decodable { var task: LogTask }
    private struct ErrorBox: Decodable { var error: String? }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()

    // MARK: Endpoints

    static func identityEndpointOrder(for authMode: AuthMode) -> [String] {
        switch authMode {
        case .cookie:
            return ["/auth-me", "/whoami"]
        case .bearer, .apiKey, .none:
            return ["/whoami", "/auth-me"]
        }
    }

    static func shouldFallbackIdentityEndpoint(after error: APIError) -> Bool {
        switch error {
        case .unauthorized:
            return true
        case .server(let code, _):
            return code == 404 || code == 405
        case .invalidConfiguration, .noSession:
            return false
        }
    }

    func me() async throws -> User {
        let paths = Self.identityEndpointOrder(for: profile.authMode)
        var lastError: Error = APIError.unauthorized
        for (index, path) in paths.enumerated() {
            do {
                return try await send("GET", path, as: UserResponse.self).user
            } catch let error as APIError {
                lastError = error
                let hasNext = index + 1 < paths.count
                guard hasNext && Self.shouldFallbackIdentityEndpoint(after: error) else {
                    throw error
                }
            }
        }
        throw lastError
    }

    func projects() async throws -> [Project] {
        try await send("GET", "/projects", as: ProjectsBox.self).projects
    }

    func createProject(name: String) async throws {
        _ = try await send("POST", "/projects", body: ["name": name], as: Ignored.self)
    }

    func setPinned(projectID: String, pinned: Bool) async throws {
        struct Body: Encodable { var projectId: String; var pinned: Bool }
        _ = try await send("PATCH", "/projects", body: Body(projectId: projectID, pinned: pinned), as: Ignored.self)
    }

    func tasks(date: String) async throws -> [LogTask] {
        try await send("GET", "/tasks?date=\(date.urlQuery)", as: TasksBox.self).tasks
    }

    func createTask(_ task: NewTask) async throws -> LogTask {
        try await send("POST", "/tasks", body: task, as: TaskBox.self).task
    }

    func updateTask(id: String, fields: [String: String]) async throws {
        var body = fields
        body["id"] = id
        _ = try await send("PATCH", "/tasks", body: body, as: Ignored.self)
    }

    func deleteTask(id: String) async throws {
        _ = try await send("DELETE", "/tasks?id=\(id.urlQuery)", as: Ignored.self)
    }

    // MARK: Transport

    func makeRequest(_ method: String, _ path: String, body: (any Encodable)? = nil) throws -> URLRequest {
        let target = profile.normalizedBaseURL + profile.normalizedAPIPrefix + path
        guard let url = URL(string: target),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            throw APIError.invalidConfiguration
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        try Self.applyAuth(to: &request, profile: profile, credential: credential)
        if let body { request.httpBody = try Self.encoder.encode(body) }
        return request
    }

    /// Applies the profile's authentication mode and enabled custom headers to an existing request.
    static func applyAuth(to request: inout URLRequest, profile: ServerProfile, credential: String) throws {
        let authMode = profile.authMode
        let trimmedCredential = credential.trimmingCharacters(in: .whitespacesAndNewlines)
        if authMode.requiresCredential && trimmedCredential.isEmpty {
            throw APIError.noSession
        }

        switch authMode {
        case .bearer:
            request.setValue("Bearer \(trimmedCredential)", forHTTPHeaderField: "Authorization")
        case .apiKey(let header, let prefix):
            let field = header.trimmingCharacters(in: .whitespacesAndNewlines)
            let headerName = field.isEmpty ? "X-API-Key" : field
            let trimmedPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = trimmedPrefix.isEmpty ? trimmedCredential : "\(trimmedPrefix) \(trimmedCredential)"
            request.setValue(value, forHTTPHeaderField: headerName)
        case .cookie(let name, let sendOrigin):
            let cookieName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedName = cookieName.isEmpty ? "session" : cookieName
            request.setValue("\(resolvedName)=\(trimmedCredential)", forHTTPHeaderField: "Cookie")
            if sendOrigin, let url = request.url,
               let scheme = url.scheme?.lowercased(), let host = url.host {
                let port = url.port.map { ":\($0)" } ?? ""
                request.setValue("\(scheme)://\(host)\(port)", forHTTPHeaderField: "Origin")
            }
        case .none:
            break
        }

        for header in profile.customHeaders where header.enabled {
            let name = header.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            request.setValue(header.value, forHTTPHeaderField: name)
        }
    }

    /// Maps a non-2xx status to `APIError`; returns nil for 2xx.
    static func httpError(statusCode: Int, data: Data) -> APIError? {
        if statusCode == 401 { return APIError.unauthorized }
        guard (200..<300).contains(statusCode) else {
            let message = (try? Self.decoder.decode(ErrorBox.self, from: data))?.error ?? ""
            return APIError.server(statusCode, message)
        }
        return nil
    }

    func decodeResponse<T: Decodable>(_ data: Data, statusCode: Int, as: T.Type) throws -> T {
        if let error = Self.httpError(statusCode: statusCode, data: data) { throw error }
        if T.self == Ignored.self { return Ignored() as! T }
        return try Self.decoder.decode(T.self, from: data)
    }

    private func send<T: Decodable>(_ method: String, _ path: String, body: (any Encodable)? = nil, as: T.Type) async throws -> T {
        let request = try makeRequest(method, path, body: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return try decodeResponse(data, statusCode: status, as: T.self)
    }
}

private extension String {
    var urlQuery: String { addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(["&", "=", "+"])) ?? self }
}
