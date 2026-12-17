import Foundation
import Testing
@testable import DailyLog

@Suite struct DestinationFormTests {
    @Test func suggestedLocalFolderAppendsDailyLog() {
        let docs = URL(fileURLWithPath: "/tmp/someone/Documents", isDirectory: true)
        #expect(DestinationFormLogic.suggestedLocalFolder(documentsDirectory: docs) == "/tmp/someone/Documents/Daily Log")
    }

    @Test func fileNamePreviewExpandsDateAndExtension() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let day = DayFormat.api.string(from: date)

        #expect(DestinationFormLogic.fileNamePreview(template: "{{date}}", format: .markdown, date: date) == "\(day).md")
        #expect(DestinationFormLogic.fileNamePreview(template: "log-{{date}}", format: .jsonl, date: date) == "log-\(day).jsonl")
        #expect(DestinationFormLogic.fileNamePreview(template: "  ", format: .markdown, date: date) == "\(day).md")
        #expect(DestinationFormLogic.fileNamePreview(template: "a/b", format: .markdown, date: date) == "ab.md")
        #expect(DestinationFormLogic.fileNamePreview(template: "..", format: .markdown, date: date) == "\(day).md")
    }

    @Test func customFieldKeyFollowsLabelOnlyForNewFields() {
        #expect(DestinationFormLogic.keyAfterLabelEdit(
            previousLabel: "",
            currentKey: "",
            newLabel: "Due Date",
            isNewField: true,
            manuallyEditedKey: false
        ) == "due_date")
        #expect(DestinationFormLogic.keyAfterLabelEdit(
            previousLabel: "Due Date",
            currentKey: "due_date",
            newLabel: "Due",
            isNewField: true,
            manuallyEditedKey: false
        ) == "due")
        #expect(DestinationFormLogic.keyAfterLabelEdit(
            previousLabel: "Due Date",
            currentKey: "due",
            newLabel: "Deadline",
            isNewField: true,
            manuallyEditedKey: true
        ) == "due")
        #expect(DestinationFormLogic.keyAfterLabelEdit(
            previousLabel: "Due Date",
            currentKey: "due",
            newLabel: "Deadline",
            isNewField: true,
            manuallyEditedKey: false
        ) == "due")
        #expect(DestinationFormLogic.keyAfterLabelEdit(
            previousLabel: "Category",
            currentKey: "category",
            newLabel: "Type",
            isNewField: false,
            manuallyEditedKey: false
        ) == "category")
        #expect(DestinationFormLogic.keyAfterLabelEdit(
            previousLabel: "",
            currentKey: "",
            newLabel: "Type",
            isNewField: false,
            manuallyEditedKey: false
        ) == "type")
    }

    @Test func destinationSwitchRoundTripsAuthMode() {
        func roundTrip(_ auth: AuthMode) -> AuthMode {
            var remembered: AuthMode?
            var current = auth

            remembered = current
            current = DestinationFormLogic.authMode(
                afterSwitchingFrom: .standardAPI,
                to: .localFile,
                previous: remembered,
                current: current
            )
            #expect(current == .none)

            current = DestinationFormLogic.authMode(
                afterSwitchingFrom: .localFile,
                to: .webhook,
                previous: remembered,
                current: current
            )
            return current
        }

        #expect(roundTrip(.bearer) == .bearer)
        let apiKey = AuthMode.apiKey(header: "X-Key", prefix: "Token")
        #expect(roundTrip(apiKey) == apiKey)
        let cookie = AuthMode.cookie(name: "sid", sendOrigin: false)
        #expect(roundTrip(cookie) == cookie)
        #expect(roundTrip(AuthMode.none) == AuthMode.none)

        let kept = AuthMode.cookie(name: "sid", sendOrigin: true)
        #expect(DestinationFormLogic.authMode(
            afterSwitchingFrom: .standardAPI,
            to: .webhook,
            previous: nil,
            current: kept
        ) == kept)
        #expect(DestinationFormLogic.authMode(
            afterSwitchingFrom: .localFile,
            to: .standardAPI,
            previous: nil,
            current: .none
        ) == .bearer)
    }

    @Test func blockingIssuesReportsFieldsAndWebhookTemplates() {
        var profile = ServerProfile(name: "Hook", baseURL: "")
        profile.destinationKind = .webhook
        profile.webhook.url = "https://example.com/hook"
        #expect(DestinationFormLogic.blockingIssues(profile: profile).isEmpty)

        profile.customFields = [
            CustomFieldDef(key: "tags", label: "Tags"),
            CustomFieldDef(key: "Tags", label: "Other"),
            CustomFieldDef(key: " ", label: "Blank"),
        ]
        let fieldIssues = DestinationFormLogic.blockingIssues(profile: profile)
        #expect(fieldIssues.count >= 2)
        #expect(fieldIssues.contains { $0.contains("used more than once") })
        #expect(fieldIssues.contains { $0.contains("Key is required.") })

        var badTemplate = ServerProfile(name: "Hook", baseURL: "")
        badTemplate.destinationKind = .webhook
        badTemplate.webhook.url = "https://example.com/hook"
        badTemplate.webhook.bodyTemplate = "{\"task\": \"{{unknown}}\"}"
        let templateIssues = DestinationFormLogic.blockingIssues(profile: badTemplate)
        #expect(templateIssues.contains { $0.contains("Unknown token") })

        badTemplate.webhook.bodyTemplate = "{\"task\": \"{{task}}\"}"
        let quotedIssues = DestinationFormLogic.blockingIssues(profile: badTemplate)
        #expect(quotedIssues.contains { $0.contains("inside a quoted string") })

        #expect(DestinationFormLogic.usesEnvironmentKind(.localFile) == false)
        #expect(DestinationFormLogic.usesEnvironmentKind(.webhook))
        #expect(DestinationFormLogic.usesWebURL(.standardAPI))
        #expect(DestinationFormLogic.usesWebURL(.webhook) == false)
    }

    @Test func derivedKeyFromLabel() {
        #expect(DestinationFormLogic.derivedKey(from: "Due Date") == "due_date")
        #expect(DestinationFormLogic.derivedKey(from: "  Bug-Type! 2 ") == "bug_type_2")
        #expect(DestinationFormLogic.derivedKey(from: "category") == "category")
        #expect(DestinationFormLogic.derivedKey(from: "!!") == "")
    }

    @Test func parseOptionsTrimsAndDropsBlanks() {
        #expect(DestinationFormLogic.parseOptions(" Bug , feature,,  ") == ["Bug", "feature"])
        #expect(DestinationFormLogic.parseOptions("") == [])
    }

    @Test func normalizedDestinationNormalizesWebhookAndLocalFile() {
        var profile = ServerProfile(name: "Hook", baseURL: "")
        profile.destinationKind = .webhook
        profile.webhook = WebhookConfig(
            url: "  https://example.com/hook  ",
            method: " post ",
            contentType: "  ",
            bodyTemplate: "{}",
            projectNames: [" Alpha ", "alpha", "", "Beta"],
            read: WebhookReadConfig(
                url: "  ",
                method: "",
                itemsPath: " data.tasks ",
                idKey: " ",
                titleKey: "name",
                statusKey: " ",
                projectKey: "proj"
            )
        )
        profile.statusMapping = StatusMapping(labels: ["In Progress": " doing ", "Blocked": "   "])
        profile.customFields = [
            CustomFieldDef(key: "  ", label: "Blank"),
            CustomFieldDef(key: "Category", label: "Category", options: ["Bug", "bug"], defaultValue: "BUG"),
        ]
        profile.localFile.folderPath = "  ~/Documents/Daily Log  "
        profile.localFile.fileNameTemplate = "  "

        let normalized = DestinationFormLogic.normalizedDestination(profile)
        #expect(normalized.webhook.url == "https://example.com/hook")
        #expect(normalized.webhook.method == "POST")
        #expect(normalized.webhook.contentType == "application/json")
        #expect(normalized.webhook.bodyTemplate == "{}")
        #expect(normalized.webhook.projectNames == ["Alpha", "Beta"])
        // Read config without a URL is dropped.
        #expect(normalized.webhook.read == nil)
        #expect(normalized.statusMapping.labels == ["In Progress": "doing"])
        #expect(normalized.customFields.map(\.key) == ["category"])
        #expect(normalized.customFields.first?.options == ["Bug"])
        #expect(normalized.customFields.first?.defaultValue == "Bug")
        #expect(normalized.localFile.folderPath.hasSuffix("/Documents/Daily Log"))
        #expect(normalized.localFile.folderPath.hasPrefix("/"))
        #expect(normalized.localFile.fileNameTemplate == "{{date}}")
    }

    @Test func normalizedWebhookKeepsReadConfigWithURLAndDefaults() {
        var config = WebhookConfig(url: "https://example.com/hook")
        config.read = WebhookReadConfig(url: " https://example.com/tasks ", method: " ", itemsPath: " data ")
        let normalized = DestinationFormLogic.normalizedWebhook(config)
        let read = normalized.read
        #expect(read?.url == "https://example.com/tasks")
        #expect(read?.method == "GET")
        #expect(read?.itemsPath == "data")
        #expect(read?.idKey == "id")
        #expect(read?.titleKey == "title")
        #expect(read?.statusKey == "status")
        #expect(read?.projectKey == "project")
    }

    @Test func standardAPIProfileIsUnchangedByNormalization() {
        let profile = ServerProfile(
            name: "Production",
            baseURL: "https://example.com/",
            apiPrefix: "/api",
            webURL: "https://example.com",
            authMode: .bearer,
            customHeaders: [CustomHeader(name: "X-Test", value: "1")],
            environmentKind: .standard
        )
        let normalized = DestinationFormLogic.normalizedDestination(profile)
        #expect(normalized.destinationKind == .standardAPI)
        #expect(normalized.baseURL == profile.baseURL)
        #expect(normalized.apiPrefix == profile.apiPrefix)
        #expect(normalized.webURL == profile.webURL)
        #expect(normalized.authMode == profile.authMode)
        #expect(normalized.customHeaders == profile.customHeaders)
        #expect(normalized.environmentKind == profile.environmentKind)
        #expect(normalized.statusMapping == .identity)
        #expect(normalized.customFields.isEmpty)
        #expect(normalized.webhook == WebhookConfig())
        #expect(normalized.localFile == LocalFileConfig())
    }

    @Test func fieldIssuesReportsValidationProblems() {
        let blank = CustomFieldDef(key: " ", label: "Blank")
        let reserved = CustomFieldDef(key: "Status", label: "Status")
        let badChars = CustomFieldDef(key: "Due Date", label: "Due")
        let duplicateA = CustomFieldDef(key: "tags", label: "Tags")
        let duplicateB = CustomFieldDef(key: "Tags", label: "Other")
        let badDefault = CustomFieldDef(key: "kind", label: "Kind", options: ["Bug", "Feature"], defaultValue: "Chore")
        let valid = CustomFieldDef(key: "area", label: "Area", options: ["Backend", "Frontend"], defaultValue: "backend")

        let issues = DestinationFormLogic.fieldIssues([
            blank, reserved, badChars, duplicateA, duplicateB, badDefault, valid,
        ])
        #expect(issues[blank.id]?.contains("Key is required.") == true)
        #expect(issues[reserved.id]?.contains("Key “status” is reserved.") == true)
        #expect(issues[badChars.id]?.contains("Use lowercase letters, digits and underscores only.") == true)
        #expect(issues[duplicateA.id]?.contains("Key “tags” is used more than once.") == true)
        #expect(issues[duplicateB.id]?.contains("Key “tags” is used more than once.") == true)
        #expect(issues[badDefault.id]?.contains("Default must match one of the options.") == true)
        #expect(issues[valid.id] == nil)
    }

    @Test func fieldIssuesFlagsExtraOptionsOverCap() {
        let options = (0..<6).map { "o\($0)" } + ["extra1", "extra2", "extra3", "extra4", "extra5", "extra6", "extra7", "extra8"]
        let field = CustomFieldDef(key: "many", label: "Many", options: options)
        let issues = DestinationFormLogic.fieldIssues([field])
        #expect(issues[field.id]?.contains("Only the first \(CustomFieldDef.maxOptions) options are kept.") == true)
    }

    @Test func webhookTokensIncludeSanitizedCustomFieldKeys() {
        let fields = [
            CustomFieldDef(key: "status", label: "Reserved"),
            CustomFieldDef(key: "Category", label: "Category"),
        ]
        let tokens = DestinationFormLogic.webhookTokens(customFields: fields)
        #expect(tokens.contains("task"))
        #expect(tokens.contains("category"))
        #expect(!tokens.contains("status2"))
        #expect(tokens.filter { $0 == "category" }.count == 1)
        #expect(DestinationFormLogic.knownFieldKeys(fields) == ["category"])
    }

    @Test func canConnectFollowsConfiguredDestinationAndCredential() {
        var api = ServerProfile(name: "API", baseURL: "https://example.com")
        api.authMode = .bearer
        #expect(DestinationFormLogic.canConnect(profile: api, credential: "tok"))
        #expect(!DestinationFormLogic.canConnect(profile: api, credential: "  "))
        #expect(DestinationFormLogic.canConnect(profile: api, credential: "", hasSavedCredential: true))
        api.authMode = .none
        #expect(DestinationFormLogic.canConnect(profile: api, credential: ""))
        api.baseURL = ""
        #expect(!DestinationFormLogic.canConnect(profile: api, credential: "tok"))

        var hook = ServerProfile(name: "Hook", baseURL: "")
        hook.destinationKind = .webhook
        hook.authMode = .none
        #expect(!DestinationFormLogic.canConnect(profile: hook, credential: ""))
        hook.webhook.url = "https://example.com/hook"
        #expect(DestinationFormLogic.canConnect(profile: hook, credential: ""))
        hook.webhook.url = "not a url"
        #expect(!DestinationFormLogic.canConnect(profile: hook, credential: ""))

        var local = ServerProfile(name: "Local", baseURL: "")
        local.destinationKind = .localFile
        local.authMode = .none
        #expect(!DestinationFormLogic.canConnect(profile: local, credential: ""))
        local.localFile.folderPath = "/tmp/daily-log"
        #expect(DestinationFormLogic.canConnect(profile: local, credential: ""))
    }

    @Test func fingerprintChangesWithDestinationConfigAndCredential() {
        var profile = ServerProfile(name: "Hook", baseURL: "")
        profile.destinationKind = .webhook
        profile.webhook.url = "https://example.com/hook"
        let base = DestinationFormLogic.fingerprint(profile: profile, credential: "tok")
        #expect(base == DestinationFormLogic.fingerprint(profile: profile, credential: "tok"))

        var changedTemplate = profile
        changedTemplate.webhook.bodyTemplate = "{\"x\": {{task}}}"
        #expect(base != DestinationFormLogic.fingerprint(profile: changedTemplate, credential: "tok"))

        var changedCredential = profile
        changedCredential.authMode = .none
        #expect(base != DestinationFormLogic.fingerprint(profile: changedCredential, credential: "tok"))

        var changedLocal = profile
        changedLocal.localFile.folderPath = "/tmp/other"
        #expect(base != DestinationFormLogic.fingerprint(profile: changedLocal, credential: "tok"))
    }
}
