import Foundation

/// Where reviewed tasks are delivered.
enum DestinationKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case standardAPI
    case webhook
    case localFile

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standardAPI: "Daily Log API"
        case .webhook: "Custom webhook"
        case .localFile: "Local files"
        }
    }

    var summary: String {
        switch self {
        case .standardAPI: "A server that implements the Daily Log REST API (full read, edit and delete)."
        case .webhook: "POST each task to any HTTP endpoint using a JSON template you define."
        case .localFile: "Write one Markdown or JSONL file per day. No server needed."
        }
    }
}

/// Maps Daily Log's five canonical statuses to the labels a destination uses.
struct StatusMapping: Codable, Hashable, Sendable {
    /// Keyed by `TaskStatus.rawValue`. Missing or blank entries mean "use the canonical label".
    var labels: [String: String] = [:]

    static let identity = StatusMapping()

    var isIdentity: Bool { labels.values.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }

    func remoteLabel(for status: TaskStatus) -> String {
        let value = labels[status.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? status.rawValue : value
    }

    /// Canonical raw value for a destination label; unknown labels pass through unchanged.
    func canonicalRaw(forRemote label: String) -> String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        for status in TaskStatus.allCases where remoteLabel(for: status).caseInsensitiveCompare(trimmed) == .orderedSame {
            return status.rawValue
        }
        return label
    }
}

/// A small flat field the user wants captured on every task (for example "tags" or "category").
struct CustomFieldDef: Codable, Identifiable, Hashable, Sendable {
    static let maxCount = 3

    var id = UUID()
    /// Token and JSON key, for example `category`. Lowercase letters, digits and underscores.
    var key: String
    var label: String
    /// Empty means free text. Otherwise the value must be one of these.
    var options: [String] = []
    var defaultValue: String = ""

    var normalizedKey: String {
        key.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "_" }
    }
}

struct WebhookReadConfig: Codable, Hashable, Sendable {
    /// Full URL; supports `{{date}}`.
    var url: String = ""
    var method: String = "GET"
    /// Dot path to the array of items, for example `data.tasks`. Empty means the response root.
    var itemsPath: String = ""
    var idKey: String = "id"
    var titleKey: String = "title"
    var statusKey: String = "status"
    var projectKey: String = "project"
}

struct WebhookConfig: Codable, Hashable, Sendable {
    static let defaultBodyTemplate = """
    {
      "task": {{task}},
      "project": {{project}},
      "status": {{status}},
      "date": {{date}},
      "start_time": {{start_time}},
      "end_time": {{end_time}}
    }
    """

    /// Full URL that receives each new task; supports `{{date}}`.
    var url: String = ""
    var method: String = "POST"
    var contentType: String = "application/json"
    /// Tokens: `{{task}} {{project}} {{project_id}} {{status}} {{date}} {{start_time}} {{end_time}} {{reference}} {{comments}}`
    /// and `{{field_key}}` for each custom field. In JSON templates a token expands to a JSON-escaped, quoted string.
    var bodyTemplate: String = WebhookConfig.defaultBodyTemplate
    /// Project names offered in the review UI (a webhook has no project list of its own).
    var projectNames: [String] = []
    /// Optional read path so existing tasks show up and can be deduplicated. Nil = write-only.
    var read: WebhookReadConfig? = nil
}

enum LocalFileFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case markdown
    case jsonl

    var id: String { rawValue }
    var displayName: String { self == .markdown ? "Markdown (.md)" : "JSON Lines (.jsonl)" }
    var fileExtension: String { self == .markdown ? "md" : "jsonl" }
}

struct LocalFileConfig: Codable, Hashable, Sendable {
    /// Absolute folder path. Created on first write.
    var folderPath: String = ""
    var format: LocalFileFormat = .markdown
    /// File name without extension; `{{date}}` expands to `yyyy-MM-dd`.
    var fileNameTemplate: String = "{{date}}"
    /// Group tasks under a heading per project (Markdown only).
    var groupByProject: Bool = true
}
