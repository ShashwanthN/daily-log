import Foundation
import Testing
@testable import DailyLog

@Suite("Profile import summary")
struct ProfileImportSummaryTests {
    private let home = "/Users/tester"

    @Test("API profile summary lists names and hosts but never values or secrets")
    func apiSummary() throws {
        let original = ServerProfile(
            name: "  Acme Prod  ",
            baseURL: "https://tasks.example.com/api?token=hidden#frag",
            apiPrefix: "/api",
            webURL: "https://tasks.example.com/app?secret=xyz",
            authMode: .apiKey(header: "X-API-Key", prefix: "Bearer"),
            customHeaders: [
                CustomHeader(name: "X-Org", value: "acme"),
                CustomHeader(name: "X-Api-Key", value: "s3cret"),
                CustomHeader(name: "Authorization", value: "Bearer abc"),
            ],
            environmentKind: .experiment,
            statusMapping: StatusMapping(labels: ["Completed": "Done", "In Progress": "Doing", "Blocked": "  "]),
            customFields: [
                CustomFieldDef(key: "category", label: "Category", options: ["a", "b"]),
                CustomFieldDef(key: "tags", label: "Tags"),
            ]
        )

        let data = try ProfileExchange.encode(ProfileExchange.export([original], homeDirectory: home))
        let imported = try #require(try ProfileExchange.preview(data: data, homeDirectory: home).profiles.first)
        let summary = ProfileImportSummary(imported)

        #expect(summary.name == "Acme Prod")
        #expect(summary.destinationKind == .standardAPI)
        #expect(summary.kindLabel == "Daily Log API")
        #expect(summary.environmentKind == .experiment)
        #expect(summary.destination == "Sends to tasks.example.com")
        #expect(summary.auth == "API key (X-API-Key: Bearer)")
        #expect(summary.headerNames == ["X-Org", "X-Api-Key", "Authorization"])
        #expect(summary.customFieldLabels == ["Category", "Tags"])
        #expect(summary.statusMapping == "In Progress → Doing, Completed → Done")
        #expect(summary.needsCredential)
        #expect(Set(summary.blankedHeaders) == ["X-Api-Key", "Authorization"])
        #expect(summary.warnings.isEmpty)

        let combined = [
            summary.name, summary.destination, summary.auth,
            summary.headerNames.joined(separator: ","),
            summary.customFieldLabels.joined(separator: ","),
            summary.statusMapping,
            summary.warnings.joined(separator: " "),
        ].joined(separator: " ")
        for secret in ["token", "hidden", "secret", "xyz", "s3cret", "Bearer abc", "acme", "?"] {
            #expect(!combined.contains(secret))
        }
    }

    @Test("webhook summary shows write and read hosts only")
    func webhookSummary() {
        var hook = ServerProfile(name: "Hook", baseURL: "")
        hook.destinationKind = .webhook
        hook.authMode = .bearer
        hook.webhook.url = "https://hooks.example.com/tasks/{{date}}?secret=abc"

        var summary = ProfileImportSummary(ImportedProfile(
            profile: hook,
            warnings: ["The body template has a problem: unknown token."],
            blankedHeaders: []
        ))
        #expect(summary.kindLabel == "Custom webhook")
        #expect(summary.destination == "Sends to hooks.example.com · write-only")
        #expect(summary.auth == "Bearer token")
        #expect(summary.warnings == ["The body template has a problem: unknown token."])
        #expect(summary.needsCredential)
        #expect(!summary.destination.contains("secret"))

        hook.webhook.read = WebhookReadConfig(url: "https://read.example.com:8443/items?key=shh")
        summary = ProfileImportSummary(ImportedProfile(profile: hook, warnings: [], blankedHeaders: []))
        #expect(summary.destination == "Sends to hooks.example.com · reads from read.example.com:8443")
        #expect(!summary.destination.contains("key"))
        #expect(!summary.destination.contains("shh"))
    }

    @Test("local files summary shows the folder path and canonical mapping")
    func localFileSummary() {
        var local = ServerProfile(name: "Files", baseURL: "")
        local.destinationKind = .localFile
        local.authMode = .none
        local.localFile.folderPath = "/Users/tester/Documents/Daily Log"
        let summary = ProfileImportSummary(ImportedProfile(profile: local, warnings: [], blankedHeaders: []))

        #expect(summary.destinationKind == .localFile)
        #expect(summary.kindLabel == "Local files")
        #expect(summary.destination == "Writes to /Users/tester/Documents/Daily Log")
        #expect(summary.auth == "No authentication")
        #expect(summary.statusMapping == "Canonical statuses")
        #expect(summary.headerNames.isEmpty)
        #expect(summary.customFieldLabels.isEmpty)
        #expect(!summary.needsCredential)
        #expect(summary.warnings.isEmpty)
    }

    @Test("host display drops user info, paths, queries and fragments")
    func hostDisplay() {
        #expect(ProfileImportSummary.hostDisplay(for: "https://user:pass@tasks.example.com:9443/path?token=abc#frag") == "tasks.example.com:9443")
        #expect(ProfileImportSummary.hostDisplay(for: "http://localhost:3000/api") == "localhost:3000")
        #expect(ProfileImportSummary.hostDisplay(for: "https://hooks.example.com/{{date}}") == "hooks.example.com")
        #expect(ProfileImportSummary.hostDisplay(for: "https://tasks.example.com/app") == "tasks.example.com")
        #expect(ProfileImportSummary.hostDisplay(for: "ftp://tasks.example.com") == nil)
        #expect(ProfileImportSummary.hostDisplay(for: "not a url") == nil)
        #expect(ProfileImportSummary.hostDisplay(for: "   ") == nil)
    }

    @Test("follow-up hint lists what the imported profile still needs")
    func followUpHints() {
        var profile = ServerProfile(name: "Needs", baseURL: "https://tasks.example.com", authMode: .bearer)
        #expect(ProfileImportSummary.followUpHint(for: ImportedProfile(profile: profile, warnings: [], blankedHeaders: ["Authorization"]))
            == "Add your credential and blank header values, then press Test Connection.")
        #expect(ProfileImportSummary.followUpHint(for: ImportedProfile(profile: profile, warnings: [], blankedHeaders: []))
            == "Add your credential, then press Test Connection.")

        profile.authMode = .none
        #expect(ProfileImportSummary.followUpHint(for: ImportedProfile(profile: profile, warnings: [], blankedHeaders: ["X-Api-Key"]))
            == "Add the blank header values, then press Test Connection.")
        #expect(ProfileImportSummary.followUpHint(for: ImportedProfile(profile: profile, warnings: [], blankedHeaders: [])) == nil)
    }

    @Test("profile file reader checks extension and size before decoding")
    func readProfileDataChecks() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dailylog-profile-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let payload = Data("{}".utf8)
        let valid = directory.appendingPathComponent("team.dailylog")
        try payload.write(to: valid)
        #expect(try ProfileFilePanels.readProfileData(from: valid) == payload)

        let json = directory.appendingPathComponent("TEAM.JSON")
        try payload.write(to: json)
        #expect(try ProfileFilePanels.readProfileData(from: json) == payload)

        let text = directory.appendingPathComponent("team.txt")
        try payload.write(to: text)
        #expect(throws: ProfileExchangeError.notAProfileFile) {
            try ProfileFilePanels.readProfileData(from: text)
        }

        let big = directory.appendingPathComponent("big.dailylog")
        try Data(repeating: 0x20, count: ProfileExchange.maxFileBytes + 1).write(to: big)
        #expect(throws: ProfileExchangeError.tooLarge) {
            try ProfileFilePanels.readProfileData(from: big)
        }
    }
}
