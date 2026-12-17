import Foundation

/// Pure validation, normalisation and preview helpers shared by the destination forms.
enum DestinationFormLogic {
    static let webhookBaseTokens = [
        "task", "project", "project_id", "status", "date",
        "start_time", "end_time", "reference", "comments",
    ]
    static let webhookMethods = ["POST", "PUT", "PATCH"]
    static let webhookReadMethods = ["GET", "POST"]
    static let webhookContentTypes = ["application/json", "application/x-www-form-urlencoded", "text/plain"]

    /// Default local-files folder: `~/Documents/Daily Log`.
    static func suggestedLocalFolder(documentsDirectory: URL? = nil) -> String {
        let docs = documentsDirectory
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Documents", isDirectory: true)
        return docs.appendingPathComponent("Daily Log", isDirectory: true).path
    }

    static func resolvedFolderPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return (trimmed as NSString).expandingTildeInPath
    }

    static func fileNamePreview(template: String, format: LocalFileFormat, date: Date = .now) -> String {
        let day = DayFormat.api.string(from: date)
        let base = LocalFileRenderer.sanitizedFileName(template: template, date: day)
        return "\(base).\(format.fileExtension)"
    }

    /// Derives a custom-field key from its label, for example "Due Date" -> "due_date".
    static func derivedKey(from label: String) -> String {
        var result = ""
        var lastWasSeparator = true
        for character in label.lowercased() {
            if character.isLetter || character.isNumber {
                result.append(character)
                lastWasSeparator = false
            } else if !lastWasSeparator && !result.isEmpty {
                result.append("_")
                lastWasSeparator = true
            }
        }
        while result.hasSuffix("_") {
            result.removeLast()
        }
        return result
    }

    /// Key after editing a field's label. New fields follow the label while the key is blank or
    /// still matches the key derived from the previous label; saved or manually edited keys stay put.
    static func keyAfterLabelEdit(
        previousLabel: String,
        currentKey: String,
        newLabel: String,
        isNewField: Bool,
        manuallyEditedKey: Bool
    ) -> String {
        let key = currentKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty && !manuallyEditedKey {
            return derivedKey(from: newLabel)
        }
        guard isNewField, !manuallyEditedKey, key == derivedKey(from: previousLabel) else {
            return currentKey
        }
        return derivedKey(from: newLabel)
    }

    static func usesEnvironmentKind(_ kind: DestinationKind) -> Bool {
        kind != .localFile
    }

    static func usesWebURL(_ kind: DestinationKind) -> Bool {
        kind == .standardAPI
    }

    /// Auth mode after switching destination kind. Local files force `.none`; leaving Local files
    /// restores the remembered auth mode when present.
    static func authMode(
        afterSwitchingFrom previousKind: DestinationKind,
        to newKind: DestinationKind,
        previous: AuthMode?,
        current: AuthMode
    ) -> AuthMode {
        if newKind == .localFile { return .none }
        if previousKind == .localFile {
            if let previous { return previous }
            return current == .none ? .bearer : current
        }
        return current
    }

    /// Human-readable problems that must block Save/Connect/Test/Send-test. Empty means clear.
    static func blockingIssues(profile: ServerProfile) -> [String] {
        var issues: [String] = []
        let issuesByField = fieldIssues(profile.customFields)
        for field in profile.customFields {
            guard let messages = issuesByField[field.id] else { continue }
            let label = field.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = field.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = label.isEmpty ? key : label
            for message in messages {
                issues.append(name.isEmpty ? message : "\(name): \(message)")
            }
        }
        if profile.destinationKind == .webhook {
            let webhook = normalizedWebhook(profile.webhook)
            issues.append(contentsOf: TemplateRenderer.validate(
                template: webhook.bodyTemplate,
                contentType: webhook.contentType,
                knownFieldKeys: knownFieldKeys(profile.customFields)
            ))
        }
        return issues
    }

    static func parseOptions(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func normalizedStatusMapping(_ mapping: StatusMapping) -> StatusMapping {
        var labels: [String: String] = [:]
        for (key, value) in mapping.labels {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { labels[key] = trimmed }
        }
        return StatusMapping(labels: labels)
    }

    static func normalizedWebhook(_ config: WebhookConfig) -> WebhookConfig {
        var copy = config
        copy.url = copy.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let method = copy.method.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        copy.method = method.isEmpty ? "POST" : method
        let contentType = copy.contentType.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.contentType = contentType.isEmpty ? "application/json" : contentType

        var seen = Set<String>()
        copy.projectNames = copy.projectNames.compactMap { raw in
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            return name
        }

        if var read = copy.read {
            read.url = read.url.trimmingCharacters(in: .whitespacesAndNewlines)
            let readMethod = read.method.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            read.method = readMethod.isEmpty ? "GET" : readMethod
            read.itemsPath = read.itemsPath.trimmingCharacters(in: .whitespacesAndNewlines)
            read.idKey = nonEmpty(read.idKey) ?? "id"
            read.titleKey = nonEmpty(read.titleKey) ?? "title"
            read.statusKey = nonEmpty(read.statusKey) ?? "status"
            read.projectKey = nonEmpty(read.projectKey) ?? "project"
            copy.read = read.url.isEmpty ? nil : read
        }
        return copy
    }

    static func normalizedLocalFile(_ config: LocalFileConfig) -> LocalFileConfig {
        var copy = config
        copy.folderPath = resolvedFolderPath(copy.folderPath)
        let template = copy.fileNameTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.fileNameTemplate = template.isEmpty ? "{{date}}" : template
        return copy
    }

    static func normalizedDestination(_ profile: ServerProfile) -> ServerProfile {
        var copy = profile
        copy.webhook = normalizedWebhook(profile.webhook)
        copy.localFile = normalizedLocalFile(profile.localFile)
        copy.statusMapping = normalizedStatusMapping(profile.statusMapping)
        copy.customFields = CustomFieldDef.sanitized(profile.customFields)
        return copy
    }

    static func knownFieldKeys(_ fields: [CustomFieldDef]) -> [String] {
        CustomFieldDef.sanitized(fields).map(\.key)
    }

    static func webhookTokens(customFields: [CustomFieldDef]) -> [String] {
        var tokens = webhookBaseTokens
        for key in knownFieldKeys(customFields) where !tokens.contains(key) {
            tokens.append(key)
        }
        return tokens
    }

    /// Validation messages keyed by field id. Empty messages mean the field is valid.
    static func fieldIssues(_ fields: [CustomFieldDef]) -> [UUID: [String]] {
        var counts: [String: Int] = [:]
        for field in fields {
            let key = field.normalizedKey
            if !key.isEmpty { counts[key, default: 0] += 1 }
        }

        var issues: [UUID: [String]] = [:]
        for field in fields {
            var messages: [String] = []
            let rawKey = field.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = field.normalizedKey
            if key.isEmpty {
                messages.append("Key is required.")
            } else {
                if rawKey != key {
                    messages.append("Use lowercase letters, digits and underscores only.")
                }
                if CustomFieldDef.reservedKeys.contains(key) {
                    messages.append("Key “\(key)” is reserved.")
                }
                if (counts[key] ?? 0) > 1 {
                    messages.append("Key “\(key)” is used more than once.")
                }
            }

            let options = field.cleanOptions
            let defaultValue = field.defaultValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !options.isEmpty, !defaultValue.isEmpty,
               !options.contains(where: { $0.caseInsensitiveCompare(defaultValue) == .orderedSame }) {
                messages.append("Default must match one of the options.")
            }
            let enteredOptions = field.options
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if Set(enteredOptions.map { $0.lowercased() }).count > CustomFieldDef.maxOptions {
                messages.append("Only the first \(CustomFieldDef.maxOptions) options are kept.")
            }
            if !messages.isEmpty { issues[field.id] = messages }
        }
        return issues
    }

    static func credentialSatisfied(
        profile: ServerProfile,
        credential: String,
        hasSavedCredential: Bool = false
    ) -> Bool {
        guard profile.authMode.requiresCredential else { return true }
        let entered = credential.trimmingCharacters(in: .whitespacesAndNewlines)
        return !entered.isEmpty || hasSavedCredential
    }

    static func canConnect(
        profile: ServerProfile,
        credential: String,
        hasSavedCredential: Bool = false
    ) -> Bool {
        profile.isConfigured
            && credentialSatisfied(profile: profile, credential: credential, hasSavedCredential: hasSavedCredential)
    }

    static func fingerprint(
        profile: ServerProfile,
        credential: String,
        hasSavedCredential: Bool = false
    ) -> String {
        var parts: [String] = []
        parts.append(profile.baseURL)
        parts.append(profile.apiPrefix)
        parts.append(profile.webURL ?? "")
        parts.append(authFingerprint(profile.authMode))
        parts.append(profile.environmentKind.rawValue)
        parts.append(profile.destinationKind.rawValue)
        parts.append(profile.customHeaders.map { "\($0.name)=\($0.value):\($0.enabled)" }.joined(separator: "|"))

        let webhook = profile.webhook
        parts.append([
            webhook.url, webhook.method, webhook.contentType, webhook.bodyTemplate,
            webhook.projectNames.joined(separator: ","),
        ].joined(separator: "\u{1E}"))
        if let read = webhook.read {
            parts.append([
                read.url, read.method, read.itemsPath, read.idKey,
                read.titleKey, read.statusKey, read.projectKey,
            ].joined(separator: "\u{1E}"))
        } else {
            parts.append("no-read")
        }

        let local = profile.localFile
        parts.append([
            local.folderPath, local.format.rawValue, local.fileNameTemplate, "\(local.groupByProject)",
        ].joined(separator: "\u{1E}"))

        let mapping = profile.statusMapping.labels.keys.sorted()
            .map { "\($0)=\(profile.statusMapping.labels[$0] ?? "")" }
            .joined(separator: ",")
        parts.append(mapping)
        parts.append(profile.customFields.map {
            "\($0.key)|\($0.label)|\($0.options.joined(separator: ","))|\($0.defaultValue)"
        }.joined(separator: ";"))
        parts.append(credential)
        parts.append(hasSavedCredential ? "saved" : "none")
        return parts.joined(separator: "\u{1F}")
    }

    private static func authFingerprint(_ mode: AuthMode) -> String {
        switch mode {
        case .bearer:
            return "bearer"
        case .apiKey(let header, let prefix):
            return "apiKey:\(header):\(prefix)"
        case .cookie(let name, let sendOrigin):
            return "cookie:\(name):\(sendOrigin)"
        case .none:
            return "none"
        }
    }

    private static func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
