import Foundation

/// Display-ready lines for one imported profile, used by the confirmation sheet.
struct ProfileImportSummary: Equatable {
    var name: String
    var destinationKind: DestinationKind
    var environmentKind: EnvironmentKind
    var destination: String
    var auth: String
    var headerNames: [String]
    var customFieldLabels: [String]
    var statusMapping: String
    var warnings: [String]
    var needsCredential: Bool
    var blankedHeaders: [String]

    init(_ imported: ImportedProfile) {
        let profile = imported.profile
        let trimmedName = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        name = trimmedName.isEmpty ? "Untitled" : trimmedName
        destinationKind = profile.destinationKind
        environmentKind = profile.environmentKind
        destination = Self.destinationLine(for: profile)
        auth = profile.authMode.displayName
        headerNames = profile.customHeaders.map(\.name)
        customFieldLabels = profile.customFields.map(\.label)
        statusMapping = Self.statusMappingLine(for: profile.statusMapping)
        warnings = imported.warnings
        needsCredential = imported.needsCredential
        blankedHeaders = imported.blankedHeaders
    }

    var kindLabel: String {
        destinationKind.displayName
    }

    /// One-line follow-up shown after importing when the profile needs attention before testing.
    static func followUpHint(for imported: ImportedProfile) -> String? {
        switch (imported.needsCredential, !imported.blankedHeaders.isEmpty) {
        case (true, true):
            return "Add your credential and blank header values, then press Test Connection."
        case (true, false):
            return "Add your credential, then press Test Connection."
        case (false, true):
            return "Add the blank header values, then press Test Connection."
        case (false, false):
            return nil
        }
    }

    /// Host (plus explicit port) of an http(s) URL. Never includes user info, path, query or fragment.
    static func hostDisplay(for raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let sanitized = trimmed.filter { $0 != "{" && $0 != "}" }
        guard let components = URLComponents(string: sanitized),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else { return nil }
        if let port = components.port {
            return "\(host):\(port)"
        }
        return host
    }

    private static func destinationLine(for profile: ServerProfile) -> String {
        switch profile.destinationKind {
        case .standardAPI:
            guard let host = hostDisplay(for: profile.baseURL) else { return "No server address" }
            return "Sends to \(host)"
        case .webhook:
            guard let writeHost = hostDisplay(for: profile.webhook.url) else { return "No webhook address" }
            if let readURL = profile.webhook.read?.url, let readHost = hostDisplay(for: readURL) {
                return "Sends to \(writeHost) · reads from \(readHost)"
            }
            return "Sends to \(writeHost) · write-only"
        case .localFile:
            let folder = profile.localFile.folderPath.trimmingCharacters(in: .whitespacesAndNewlines)
            return folder.isEmpty ? "No folder chosen" : "Writes to \(folder)"
        }
    }

    private static func statusMappingLine(for mapping: StatusMapping) -> String {
        let parts = TaskStatus.allCases.compactMap { status -> String? in
            let label = mapping.labels[status.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !label.isEmpty, label != status.rawValue else { return nil }
            return "\(status.rawValue) → \(label)"
        }
        return parts.isEmpty ? "Canonical statuses" : parts.joined(separator: ", ")
    }
}
