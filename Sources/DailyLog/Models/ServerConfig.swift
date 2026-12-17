import Foundation

enum EnvironmentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard = "Standard"
    case experiment = "Experiment"

    var id: String { rawValue }
}

enum AuthMode: Codable, Hashable, Sendable {
    case bearer
    case apiKey(header: String, prefix: String)
    case cookie(name: String, sendOrigin: Bool)
    case none

    var displayName: String {
        switch self {
        case .bearer:
            return "Bearer token"
        case .apiKey(let header, let prefix):
            let field = header.trimmingCharacters(in: .whitespacesAndNewlines)
            let headerName = field.isEmpty ? "X-API-Key" : field
            let trimmedPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedPrefix.isEmpty ? "API key (\(headerName))" : "API key (\(headerName): \(trimmedPrefix))"
        case .cookie(let name, _):
            let cookieName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return cookieName.isEmpty ? "Session cookie" : "Cookie (\(cookieName))"
        case .none:
            return "No authentication"
        }
    }

    var requiresCredential: Bool {
        switch self {
        case .none:
            return false
        case .bearer, .apiKey, .cookie:
            return true
        }
    }

    var credentialPlaceholder: String {
        switch self {
        case .bearer:
            return "Paste token or Bearer <token>"
        case .apiKey(let header, _):
            let field = header.trimmingCharacters(in: .whitespacesAndNewlines)
            return field.isEmpty ? "Paste API key" : "Paste \(field) value"
        case .cookie(let name, _):
            let cookieName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return cookieName.isEmpty ? "Paste cookie value" : "Paste \(cookieName)=… or cookie value"
        case .none:
            return "Not required"
        }
    }

    func extractCredential(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch self {
        case .cookie(let name, _):
            let cookieName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cookieName.isEmpty, let range = trimmed.range(of: "\(cookieName)=") else {
                return trimmed
            }
            let remainder = trimmed[range.upperBound...]
            return remainder.prefix { $0 != ";" }.trimmingCharacters(in: .whitespacesAndNewlines)
        case .bearer:
            var value = trimmed
            let headerPrefix = "authorization:"
            if value.lowercased().hasPrefix(headerPrefix) {
                value = String(value.dropFirst(headerPrefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let prefix = "bearer "
            if value.lowercased().hasPrefix(prefix) {
                value = String(value.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return value
        case .apiKey, .none:
            return trimmed
        }
    }
}

struct CustomHeader: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var value: String
    var enabled = true
}

struct ServerProfile: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var baseURL: String
    var apiPrefix: String = "/api"
    var webURL: String? = nil
    var authMode: AuthMode = .bearer
    var customHeaders: [CustomHeader] = []
    var environmentKind: EnvironmentKind = .standard
    var destinationKind: DestinationKind = .standardAPI
    var webhook = WebhookConfig()
    var localFile = LocalFileConfig()
    var statusMapping = StatusMapping.identity
    var customFields: [CustomFieldDef] = []

    var normalizedBaseURL: String {
        var value = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        return value
    }

    var normalizedAPIPrefix: String {
        var value = apiPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        guard !value.isEmpty else { return "" }
        if !value.hasPrefix("/") { value = "/" + value }
        return value
    }

    var resolvedWebURL: URL? {
        guard let raw = webURL?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    var isValidURL: Bool {
        Self.isHTTPURL(normalizedBaseURL)
    }

    /// True when the destination has what it needs to send and receive tasks (credentials aside).
    var isConfigured: Bool {
        switch destinationKind {
        case .standardAPI:
            return isValidURL
        case .webhook:
            return Self.isHTTPURL(webhook.url.trimmingCharacters(in: .whitespacesAndNewlines))
        case .localFile:
            return !localFile.folderPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    static func isHTTPURL(_ value: String) -> Bool {
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }
}

extension ServerProfile {
    private enum CodingKeys: String, CodingKey {
        case id, name, baseURL, apiPrefix, webURL, authMode, customHeaders, environmentKind
        case destinationKind, webhook, localFile, statusMapping, customFields
    }

    /// Tolerant decoding so profiles saved before pluggable destinations still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            name: try c.decode(String.self, forKey: .name),
            baseURL: try c.decodeIfPresent(String.self, forKey: .baseURL) ?? "",
            apiPrefix: try c.decodeIfPresent(String.self, forKey: .apiPrefix) ?? "/api",
            webURL: try c.decodeIfPresent(String.self, forKey: .webURL),
            authMode: try c.decodeIfPresent(AuthMode.self, forKey: .authMode) ?? .bearer,
            customHeaders: try c.decodeIfPresent([CustomHeader].self, forKey: .customHeaders) ?? [],
            environmentKind: try c.decodeIfPresent(EnvironmentKind.self, forKey: .environmentKind) ?? .standard,
            destinationKind: try c.decodeIfPresent(DestinationKind.self, forKey: .destinationKind) ?? .standardAPI,
            webhook: try c.decodeIfPresent(WebhookConfig.self, forKey: .webhook) ?? WebhookConfig(),
            localFile: try c.decodeIfPresent(LocalFileConfig.self, forKey: .localFile) ?? LocalFileConfig(),
            statusMapping: try c.decodeIfPresent(StatusMapping.self, forKey: .statusMapping) ?? .identity,
            customFields: try c.decodeIfPresent([CustomFieldDef].self, forKey: .customFields) ?? []
        )
    }
}

enum ServerConfigDefaults {
    static func defaultProfile(in bundle: Bundle = .main) -> ServerProfile? {
        guard let info = bundle.infoDictionary else { return nil }
        let baseURL = nonEmpty(info["DailyLogDefaultBaseURL"] as? String)
        guard let baseURL else { return nil }

        let profile = ServerProfile(
            name: "Default",
            baseURL: baseURL,
            apiPrefix: nonEmpty(info["DailyLogDefaultAPIPrefix"] as? String) ?? "/api",
            webURL: nonEmpty(info["DailyLogDefaultWebURL"] as? String),
            authMode: authMode(from: info),
            customHeaders: [],
            environmentKind: .standard
        )
        return profile.isValidURL ? profile : nil
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private static func authMode(from info: [String: Any]) -> AuthMode {
        let raw = (nonEmpty(info["DailyLogDefaultAuthMode"] as? String) ?? "bearer").lowercased()
        let normalized = raw
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")

        switch normalized {
        case "none", "noauth", "anonymous":
            return .none
        case "cookie", "sessioncookie":
            let name = nonEmpty(info["DailyLogDefaultCookieName"] as? String) ?? "session"
            return .cookie(name: name, sendOrigin: true)
        case "apikey", "key", "header":
            let header = nonEmpty(info["DailyLogDefaultAuthHeader"] as? String) ?? "X-API-Key"
            let prefix = (info["DailyLogDefaultAuthPrefix"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .apiKey(header: header, prefix: prefix)
        default:
            return .bearer
        }
    }
}
