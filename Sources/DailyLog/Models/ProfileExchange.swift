import Foundation

/// Portable, credential-free description of one or more profiles, for sharing a team's setup.
///
/// A shared file never contains secrets: credentials (tokens, API keys, cookies) are not exported, and custom
/// header values whose names look sensitive are blanked. Importing always creates fresh profile IDs and never
/// activates a profile or sends anything; the user reviews what was imported first.
struct ProfileBundle: Codable, Equatable {
    static let formatID = "dailylog.profile"
    static let currentVersion = 1
    static let fileExtension = "dailylog"

    var format: String = ProfileBundle.formatID
    var version: Int = ProfileBundle.currentVersion
    var exportedAt: String
    var profiles: [SharedProfile]
}

struct SharedAuth: Codable, Equatable {
    /// `bearer`, `apiKey`, `cookie` or `none`.
    var mode: String
    var header: String?
    var prefix: String?
    var cookieName: String?
    var sendOrigin: Bool?
}

struct SharedHeader: Codable, Equatable {
    var name: String
    var value: String
    var enabled: Bool = true
}

/// A custom field as written to a profile file: no internal id.
struct SharedCustomField: Codable, Equatable {
    var key: String
    var label: String
    var options: [String]
    var defaultValue: String

    init(key: String, label: String, options: [String] = [], defaultValue: String = "") {
        self.key = key
        self.label = label
        self.options = options
        self.defaultValue = defaultValue
    }

    init(_ field: CustomFieldDef) {
        self.init(key: field.key, label: field.label, options: field.options, defaultValue: field.defaultValue)
    }

    var definition: CustomFieldDef {
        CustomFieldDef(key: key, label: label, options: options, defaultValue: defaultValue)
    }

    private enum CodingKeys: String, CodingKey { case key, label, options, defaultValue }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let key = try c.decode(String.self, forKey: .key)
        self.init(
            key: key,
            label: try c.decodeIfPresent(String.self, forKey: .label) ?? key,
            options: try c.decodeIfPresent([String].self, forKey: .options) ?? [],
            defaultValue: try c.decodeIfPresent(String.self, forKey: .defaultValue) ?? ""
        )
    }
}

struct SharedProfile: Codable, Equatable {
    var name: String
    var destination: String
    var environment: String
    var baseURL: String?
    var apiPrefix: String?
    var webURL: String?
    var auth: SharedAuth
    var headers: [SharedHeader]
    var webhook: WebhookConfig?
    var localFile: LocalFileConfig?
    var statusMapping: [String: String]
    var customFields: [SharedCustomField]
}

enum ProfileExchangeError: LocalizedError, Equatable {
    case notAProfileFile
    case newerVersion(Int)
    case tooLarge
    case empty
    case unreadable(String)
    case nothingValid([String])

    var errorDescription: String? {
        switch self {
        case .notAProfileFile:
            return "This isn't a Daily Log profile file."
        case .newerVersion(let version):
            return "This profile file was made by a newer Daily Log (format v\(version)). Update the app and try again."
        case .tooLarge:
            return "This file is too large to be a profile file."
        case .empty:
            return "This profile file doesn't contain any profiles."
        case .unreadable(let message):
            return "Couldn't read the profile file: \(message)"
        case .nothingValid(let reasons):
            return "None of the profiles in this file could be imported. \(reasons.joined(separator: " "))"
        }
    }
}

struct ImportedProfile: Identifiable, Equatable {
    var id: UUID { profile.id }
    var profile: ServerProfile
    /// Things the user should know before keeping this profile (blanked headers, adjusted values).
    var warnings: [String]
    /// True when the profile still needs a credential entered on this Mac.
    var needsCredential: Bool { profile.authMode.requiresCredential }
    /// Header names that were exported blank and need a value.
    var blankedHeaders: [String]
}

struct ImportPreview: Equatable {
    var profiles: [ImportedProfile]
    /// Profiles that were skipped, with the reason.
    var rejected: [String]
}

enum ProfileExchange {
    static let maxFileBytes = 1_000_000
    static let maxProfiles = 50
    static let maxHeaders = 20
    static let maxNameLength = 80
    static let maxTemplateLength = 20_000
    static let maxProjectNames = 50

    private static let sensitiveHeaderFragments = ["authorization", "cookie", "token", "secret", "key", "password", "auth", "session", "credential"]

    // MARK: Export

    static func export(_ profiles: [ServerProfile], homeDirectory: String = NSHomeDirectory(), now: Date = .now) -> ProfileBundle {
        ProfileBundle(
            exportedAt: ISO8601DateFormatter().string(from: now),
            profiles: profiles.map { shared($0, homeDirectory: homeDirectory) }
        )
    }

    static func encode(_ bundle: ProfileBundle) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(bundle)
    }

    static func suggestedFileName(for profiles: [ServerProfile]) -> String {
        let base = profiles.count == 1 ? profiles[0].name : "Daily Log profiles"
        let cleaned = base.map { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" ? $0 : "-" }
        let name = String(cleaned).trimmingCharacters(in: .whitespaces)
        return "\(name.isEmpty ? "Daily Log profile" : name).\(ProfileBundle.fileExtension)"
    }

    static func isSensitiveHeader(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return sensitiveHeaderFragments.contains { lowered.contains($0) }
    }

    static func shared(_ profile: ServerProfile, homeDirectory: String = NSHomeDirectory()) -> SharedProfile {
        let auth: SharedAuth
        switch profile.authMode {
        case .bearer:
            auth = SharedAuth(mode: "bearer")
        case .apiKey(let header, let prefix):
            auth = SharedAuth(mode: "apiKey", header: header, prefix: prefix)
        case .cookie(let name, let sendOrigin):
            auth = SharedAuth(mode: "cookie", cookieName: name, sendOrigin: sendOrigin)
        case .none:
            auth = SharedAuth(mode: "none")
        }

        let headers = profile.customHeaders.map { header in
            SharedHeader(name: header.name, value: isSensitiveHeader(header.name) ? "" : header.value, enabled: header.enabled)
        }

        var local: LocalFileConfig?
        if profile.destinationKind == .localFile {
            var config = profile.localFile
            config.folderPath = abbreviate(config.folderPath, home: homeDirectory)
            local = config
        }

        var statusLabels: [String: String] = [:]
        for status in TaskStatus.allCases {
            if let label = profile.statusMapping.labels[status.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
                statusLabels[status.rawValue] = label
            }
        }

        let usesServer = profile.destinationKind == .standardAPI
        let isLocal = profile.destinationKind == .localFile
        return SharedProfile(
            name: profile.name,
            destination: profile.destinationKind.rawValue,
            environment: profile.environmentKind.rawValue,
            baseURL: usesServer ? profile.baseURL : nil,
            apiPrefix: usesServer ? profile.apiPrefix : nil,
            webURL: usesServer ? profile.webURL : nil,
            auth: isLocal ? SharedAuth(mode: "none") : auth,
            headers: isLocal ? [] : headers,
            webhook: profile.destinationKind == .webhook ? profile.webhook : nil,
            localFile: local,
            statusMapping: statusLabels,
            customFields: profile.customFields.map(SharedCustomField.init)
        )
    }

    // MARK: Import

    /// Parses and validates a profile file. Never touches the Keychain, UserDefaults or the network.
    static func preview(
        data: Data,
        existingNames: [String] = [],
        homeDirectory: String = NSHomeDirectory(),
        makeID: () -> UUID = { UUID() }
    ) throws -> ImportPreview {
        guard data.count <= maxFileBytes else { throw ProfileExchangeError.tooLarge }

        let bundle: ProfileBundle
        do {
            bundle = try JSONDecoder().decode(ProfileBundle.self, from: data)
        } catch {
            if (try? JSONSerialization.jsonObject(with: data)) == nil {
                throw ProfileExchangeError.unreadable("it isn't valid JSON.")
            }
            throw ProfileExchangeError.notAProfileFile
        }
        guard bundle.format == ProfileBundle.formatID else { throw ProfileExchangeError.notAProfileFile }
        guard bundle.version <= ProfileBundle.currentVersion else { throw ProfileExchangeError.newerVersion(bundle.version) }
        guard !bundle.profiles.isEmpty else { throw ProfileExchangeError.empty }

        var taken = existingNames.map { $0.lowercased() }
        var accepted: [ImportedProfile] = []
        var rejected: [String] = []

        for (index, shared) in bundle.profiles.prefix(maxProfiles).enumerated() {
            let label = shared.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Profile \(index + 1)" : shared.name
            switch makeProfile(from: shared, taken: &taken, homeDirectory: homeDirectory, makeID: makeID) {
            case .success(let imported):
                accepted.append(imported)
            case .failure(let reason):
                rejected.append("“\(label)”: \(reason)")
            }
        }
        if bundle.profiles.count > maxProfiles {
            rejected.append("Only the first \(maxProfiles) profiles were read.")
        }
        guard !accepted.isEmpty else { throw ProfileExchangeError.nothingValid(rejected) }
        return ImportPreview(profiles: accepted, rejected: rejected)
    }

    private struct Rejection: Error { let reason: String }

    private enum Outcome {
        case success(ImportedProfile)
        case failure(String)
    }

    private static func makeProfile(
        from shared: SharedProfile,
        taken: inout [String],
        homeDirectory: String,
        makeID: () -> UUID
    ) -> Outcome {
        guard let kind = DestinationKind(rawValue: shared.destination) else {
            return .failure("unknown destination “\(shared.destination)”.")
        }
        var warnings: [String] = []

        var profile = ServerProfile(name: "", baseURL: "")
        profile.id = makeID()
        profile.destinationKind = kind
        profile.environmentKind = EnvironmentKind(rawValue: shared.environment) ?? .standard

        // Name, made unique against existing and earlier-imported profiles.
        var name = String(shared.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
        if name.isEmpty { name = kind.displayName }
        var candidate = name
        var counter = 2
        while taken.contains(candidate.lowercased()) {
            candidate = "\(name) (\(counter))"
            counter += 1
        }
        if candidate != name { warnings.append("Renamed to “\(candidate)” because that name was already used.") }
        taken.append(candidate.lowercased())
        profile.name = candidate

        // Authentication.
        switch shared.auth.mode {
        case "bearer": profile.authMode = .bearer
        case "apiKey": profile.authMode = .apiKey(header: shared.auth.header ?? "X-API-Key", prefix: shared.auth.prefix ?? "")
        case "cookie": profile.authMode = .cookie(name: shared.auth.cookieName ?? "session", sendOrigin: shared.auth.sendOrigin ?? true)
        case "none": profile.authMode = .none
        default: return .failure("unknown auth mode “\(shared.auth.mode)”.")
        }

        // Custom headers.
        var blanked: [String] = []
        var headers: [CustomHeader] = []
        for header in shared.headers.prefix(maxHeaders) {
            let headerName = header.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidHeaderName(headerName) else {
                warnings.append("Skipped a header with an invalid name.")
                continue
            }
            guard !header.value.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\n" }) else {
                warnings.append("Skipped header “\(headerName)” because its value contains a line break.")
                continue
            }
            headers.append(CustomHeader(name: headerName, value: header.value, enabled: header.enabled))
            if header.value.isEmpty && isSensitiveHeader(headerName) { blanked.append(headerName) }
        }
        profile.customHeaders = headers

        // Destination-specific configuration.
        switch kind {
        case .standardAPI:
            let base = (shared.baseURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard ServerProfile.isHTTPURL(base) else { return .failure("the server URL is missing or isn't an http(s) address.") }
            profile.baseURL = base
            profile.apiPrefix = (shared.apiPrefix ?? "/api").trimmingCharacters(in: .whitespacesAndNewlines)
            if let web = shared.webURL?.trimmingCharacters(in: .whitespacesAndNewlines), !web.isEmpty {
                if ServerProfile.isHTTPURL(web) { profile.webURL = web } else { warnings.append("Ignored an invalid web URL.") }
            }
        case .webhook:
            guard var webhook = shared.webhook else { return .failure("the webhook settings are missing.") }
            webhook.url = webhook.url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ServerProfile.isHTTPURL(webhook.url) else { return .failure("the webhook URL is missing or isn't an http(s) address.") }
            if webhook.bodyTemplate.count > maxTemplateLength {
                return .failure("the body template is too long.")
            }
            webhook.projectNames = Array(webhook.projectNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(maxProjectNames))
            if let read = webhook.read, !ServerProfile.isHTTPURL(read.url.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "{{date}}", with: "2000-01-01")) {
                webhook.read = nil
                warnings.append("Dropped the read endpoint because its URL isn't an http(s) address.")
            }
            profile.webhook = webhook
        case .localFile:
            guard var local = shared.localFile else { return .failure("the local file settings are missing.") }
            let expanded = expand(local.folderPath, home: homeDirectory)
            guard expanded.hasPrefix("/") else { return .failure("the folder isn't an absolute path.") }
            local.folderPath = expanded
            profile.localFile = local
            profile.authMode = .none
            profile.customHeaders = []
            blanked = []
        }

        // Status mapping: only the five canonical keys, short labels.
        var labels: [String: String] = [:]
        for status in TaskStatus.allCases {
            if let label = shared.statusMapping[status.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
                labels[status.rawValue] = String(label.prefix(60))
            }
        }
        profile.statusMapping = StatusMapping(labels: labels)

        let sanitizedFields = CustomFieldDef.sanitized(shared.customFields.map(\.definition))
        if sanitizedFields.count != shared.customFields.count {
            warnings.append("Some custom fields were dropped because they were invalid or over the limit of \(CustomFieldDef.maxCount).")
        }
        profile.customFields = sanitizedFields

        if kind == .webhook {
            let problems = TemplateRenderer.validate(
                template: profile.webhook.bodyTemplate,
                contentType: profile.webhook.contentType,
                knownFieldKeys: sanitizedFields.map(\.normalizedKey)
            )
            if let first = problems.first { warnings.append("The body template has a problem: \(first)") }
        }

        return .success(ImportedProfile(profile: profile, warnings: warnings, blankedHeaders: blanked))
    }

    // MARK: Helpers

    static func isValidHeaderName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 100 else { return false }
        let allowed = CharacterSet(charactersIn: "!#$%&'*+-.^_`|~").union(.alphanumerics)
        return name.unicodeScalars.allSatisfy { $0.isASCII && allowed.contains($0) }
    }

    static func abbreviate(_ path: String, home: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !home.isEmpty, home != "/" else { return trimmed }
        if trimmed == home { return "~" }
        if trimmed.hasPrefix(home + "/") { return "~" + trimmed.dropFirst(home.count) }
        return trimmed
    }

    static func expand(_ path: String, home: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "~" { return home }
        if trimmed.hasPrefix("~/") { return home + trimmed.dropFirst(1) }
        return trimmed
    }
}

// MARK: Tolerant decoding for hand-written files

extension SharedHeader {
    private enum CodingKeys: String, CodingKey { case name, value, enabled }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try c.decode(String.self, forKey: .name),
            value: try c.decodeIfPresent(String.self, forKey: .value) ?? "",
            enabled: try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        )
    }
}

extension SharedProfile {
    private enum CodingKeys: String, CodingKey {
        case name, destination, environment, baseURL, apiPrefix, webURL, auth, headers
        case webhook, localFile, statusMapping, customFields
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
            destination: try c.decodeIfPresent(String.self, forKey: .destination) ?? DestinationKind.standardAPI.rawValue,
            environment: try c.decodeIfPresent(String.self, forKey: .environment) ?? EnvironmentKind.standard.rawValue,
            baseURL: try c.decodeIfPresent(String.self, forKey: .baseURL),
            apiPrefix: try c.decodeIfPresent(String.self, forKey: .apiPrefix),
            webURL: try c.decodeIfPresent(String.self, forKey: .webURL),
            auth: try c.decodeIfPresent(SharedAuth.self, forKey: .auth) ?? SharedAuth(mode: "bearer"),
            headers: try c.decodeIfPresent([SharedHeader].self, forKey: .headers) ?? [],
            webhook: try c.decodeIfPresent(WebhookConfig.self, forKey: .webhook),
            localFile: try c.decodeIfPresent(LocalFileConfig.self, forKey: .localFile),
            statusMapping: try c.decodeIfPresent([String: String].self, forKey: .statusMapping) ?? [:],
            customFields: try c.decodeIfPresent([SharedCustomField].self, forKey: .customFields) ?? []
        )
    }
}
