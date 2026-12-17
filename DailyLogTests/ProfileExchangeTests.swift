import Foundation
import Testing
@testable import DailyLog

@Suite("Profile export and import")
struct ProfileExchangeTests {
    private let home = "/Users/tester"

    private func apiProfile() -> ServerProfile {
        ServerProfile(
            name: "Acme Prod",
            baseURL: "https://tasks.example.com",
            apiPrefix: "/api",
            webURL: "https://tasks.example.com/app",
            authMode: .apiKey(header: "X-API-Key", prefix: ""),
            customHeaders: [
                CustomHeader(name: "X-Org", value: "acme"),
                CustomHeader(name: "X-Internal-Token", value: "s3cret-value"),
                CustomHeader(name: "Authorization", value: "Bearer abc"),
            ],
            statusMapping: StatusMapping(labels: ["Completed": "Done"]),
            customFields: [CustomFieldDef(key: "category", label: "Category", options: ["a", "b"])]
        )
    }

    private func roundTrip(_ profiles: [ServerProfile], existing: [String] = []) throws -> ImportPreview {
        let data = try ProfileExchange.encode(ProfileExchange.export(profiles, homeDirectory: home))
        return try ProfileExchange.preview(data: data, existingNames: existing, homeDirectory: home)
    }

    @Test("export never contains credentials, ids or sensitive header values")
    func exportIsCredentialFree() throws {
        let data = try ProfileExchange.encode(ProfileExchange.export([apiProfile()], homeDirectory: home))
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("s3cret-value"))
        #expect(!text.contains("Bearer abc"))
        #expect(text.contains("\"X-Org\""))
        #expect(text.contains("acme"))
        #expect(!text.contains(apiProfile().id.uuidString))
        #expect(text.contains("\"format\" : \"dailylog.profile\""))
    }

    @Test("API profile round-trips with a new id, mapping, fields and blanked headers reported")
    func apiRoundTrip() throws {
        let original = apiProfile()
        let preview = try roundTrip([original])
        let imported = try #require(preview.profiles.first)
        let profile = imported.profile

        #expect(profile.id != original.id)
        #expect(profile.name == "Acme Prod")
        #expect(profile.destinationKind == .standardAPI)
        #expect(profile.baseURL == "https://tasks.example.com")
        #expect(profile.authMode == .apiKey(header: "X-API-Key", prefix: ""))
        #expect(profile.statusMapping.labels["Completed"] == "Done")
        #expect(profile.customFields.map(\.key) == ["category"])
        #expect(imported.needsCredential)
        #expect(Set(imported.blankedHeaders) == ["X-Internal-Token", "Authorization"])
        #expect(profile.customHeaders.first { $0.name == "X-Org" }?.value == "acme")
        #expect(profile.customHeaders.first { $0.name == "X-Internal-Token" }?.value == "")
    }

    @Test("webhook and local-file profiles round-trip; local folder is home-relative")
    func otherKindsRoundTrip() throws {
        var hook = ServerProfile(name: "Hook", baseURL: "")
        hook.destinationKind = .webhook
        hook.authMode = .bearer
        hook.webhook.url = "https://hooks.example.com/tasks/{{date}}"
        hook.webhook.projectNames = ["Alpha", " ", "Beta"]
        var local = ServerProfile(name: "Files", baseURL: "")
        local.destinationKind = .localFile
        local.authMode = .none
        local.localFile.folderPath = "/Users/tester/Documents/Daily Log"

        let data = try ProfileExchange.encode(ProfileExchange.export([hook, local], homeDirectory: home))
        #expect(String(decoding: data, as: UTF8.self).contains("~/Documents/Daily Log"))

        let preview = try ProfileExchange.preview(data: data, homeDirectory: "/Users/other")
        #expect(preview.profiles.count == 2)
        let importedHook = preview.profiles[0].profile
        #expect(importedHook.destinationKind == .webhook)
        #expect(importedHook.webhook.url == "https://hooks.example.com/tasks/{{date}}")
        #expect(importedHook.webhook.projectNames == ["Alpha", "Beta"])
        let importedLocal = preview.profiles[1]
        #expect(importedLocal.profile.localFile.folderPath == "/Users/other/Documents/Daily Log")
        #expect(importedLocal.profile.authMode == .none)
        #expect(!importedLocal.needsCredential)
    }

    @Test("exported files carry no internal ids, and local-files exports carry no auth or headers")
    func noIdsAndNoLocalAuth() throws {
        let text = String(decoding: try ProfileExchange.encode(ProfileExchange.export([apiProfile()], homeDirectory: home)), as: UTF8.self)
        #expect(!text.contains("\"id\""))
        let field = apiProfile().customFields[0]
        #expect(!text.contains(field.id.uuidString))

        var local = apiProfile()
        local.destinationKind = .localFile
        local.localFile.folderPath = "/Users/tester/Logs"
        let shared = ProfileExchange.shared(local, homeDirectory: home)
        #expect(shared.auth.mode == "none")
        #expect(shared.headers.isEmpty)
        #expect(shared.baseURL == nil)
    }

    @Test("files from an older version that carry an environment field still import")
    func legacyEnvironmentFieldIsIgnored() throws {
        let json = """
        {"format":"dailylog.profile","version":1,"exportedAt":"","profiles":[
          {"name":"Old","destination":"standardAPI","environment":"Experiment","baseURL":"https://tasks.example.com","auth":{"mode":"bearer"}}]}
        """
        let imported = try #require(try ProfileExchange.preview(data: Data(json.utf8)).profiles.first)
        #expect(imported.profile.name == "Old")
        let exported = String(decoding: try ProfileExchange.encode(ProfileExchange.export([imported.profile])), as: UTF8.self)
        #expect(!exported.lowercased().contains("environment"))
        #expect(!exported.lowercased().contains("experiment"))
    }

    @Test("duplicate names get a numeric suffix and a warning")
    func uniqueNames() throws {
        let preview = try roundTrip([apiProfile(), apiProfile()], existing: ["acme prod"])
        #expect(preview.profiles.map(\.profile.name) == ["Acme Prod (2)", "Acme Prod (3)"])
        #expect(preview.profiles[0].warnings.contains { $0.contains("Renamed") })
    }

    @Test("rejects files that aren't profile files")
    func rejectsForeignFiles() throws {
        #expect(throws: ProfileExchangeError.self) { try ProfileExchange.preview(data: Data("not json".utf8)) }
        #expect(throws: ProfileExchangeError.notAProfileFile) { try ProfileExchange.preview(data: Data("{\"hello\": 1}".utf8)) }
        #expect(throws: ProfileExchangeError.notAProfileFile) {
            try ProfileExchange.preview(data: Data("{\"format\":\"other\",\"version\":1,\"exportedAt\":\"\",\"profiles\":[]}".utf8))
        }
        #expect(throws: ProfileExchangeError.empty) {
            try ProfileExchange.preview(data: Data("{\"format\":\"dailylog.profile\",\"version\":1,\"exportedAt\":\"\",\"profiles\":[]}".utf8))
        }
        #expect(throws: ProfileExchangeError.newerVersion(99)) {
            try ProfileExchange.preview(data: Data("{\"format\":\"dailylog.profile\",\"version\":99,\"exportedAt\":\"\",\"profiles\":[]}".utf8))
        }
        #expect(throws: ProfileExchangeError.tooLarge) {
            try ProfileExchange.preview(data: Data(repeating: 0x20, count: ProfileExchange.maxFileBytes + 1))
        }
    }

    @Test("hand-written minimal file imports with defaults")
    func minimalHandWrittenFile() throws {
        let json = """
        {"format":"dailylog.profile","version":1,"exportedAt":"2026-01-01T00:00:00Z",
         "profiles":[{"name":"Team","destination":"standardAPI","baseURL":"https://tasks.example.com","auth":{"mode":"bearer"}}]}
        """
        let preview = try ProfileExchange.preview(data: Data(json.utf8))
        let profile = try #require(preview.profiles.first?.profile)
        #expect(profile.apiPrefix == "/api")
        #expect(profile.authMode == .bearer)
        #expect(profile.customFields.isEmpty)
    }

    @Test("invalid profiles are skipped with a reason; all-invalid files throw")
    func invalidProfiles() throws {
        let json = """
        {"format":"dailylog.profile","version":1,"exportedAt":"",
         "profiles":[
           {"name":"Bad URL","destination":"standardAPI","baseURL":"ftp://nope","auth":{"mode":"bearer"}},
           {"name":"Bad kind","destination":"carrierPigeon","auth":{"mode":"none"}},
           {"name":"Bad auth","destination":"standardAPI","baseURL":"https://ok.example.com","auth":{"mode":"magic"}},
           {"name":"Good","destination":"standardAPI","baseURL":"https://ok.example.com","auth":{"mode":"none"}}
         ]}
        """
        let preview = try ProfileExchange.preview(data: Data(json.utf8))
        #expect(preview.profiles.map(\.profile.name) == ["Good"])
        #expect(preview.rejected.count == 3)

        let allBad = """
        {"format":"dailylog.profile","version":1,"exportedAt":"","profiles":[{"name":"x","destination":"webhook","auth":{"mode":"none"}}]}
        """
        #expect(throws: ProfileExchangeError.self) { try ProfileExchange.preview(data: Data(allBad.utf8)) }
    }

    @Test("header names and values are validated; local folder must be absolute")
    func hostileValuesAreRejected() throws {
        let json = """
        {"format":"dailylog.profile","version":1,"exportedAt":"","profiles":[
          {"name":"H","destination":"standardAPI","baseURL":"https://ok.example.com","auth":{"mode":"none"},
           "headers":[{"name":"X-Good","value":"1"},{"name":"Bad Name","value":"1"},{"name":"X-Inject","value":"a\\r\\nX-Evil: 1"}]},
          {"name":"L","destination":"localFile","auth":{"mode":"none"},"localFile":{"folderPath":"relative/path"}}
        ]}
        """
        let preview = try ProfileExchange.preview(data: Data(json.utf8))
        #expect(preview.profiles.count == 1)
        #expect(preview.profiles[0].profile.customHeaders.map(\.name) == ["X-Good"])
        #expect(preview.profiles[0].warnings.count == 2)
        #expect(preview.rejected.count == 1)
    }

    @Test("status mapping and custom fields are sanitised on import")
    func sanitisesMappingAndFields() throws {
        let json = """
        {"format":"dailylog.profile","version":1,"exportedAt":"","profiles":[
          {"name":"S","destination":"localFile","auth":{"mode":"none"},"localFile":{"folderPath":"~/Logs"},
           "statusMapping":{"Completed":"Done","Bogus":"x","Blocked":"  "},
           "customFields":[{"key":"Team!","label":"Team"},{"key":"team","label":"Dup"},{"key":"status","label":"Reserved"},
                           {"key":"a1"},{"key":"a2"},{"key":"a3"}]}
        ]}
        """
        let imported = try #require(try ProfileExchange.preview(data: Data(json.utf8), homeDirectory: "/Users/t").profiles.first)
        #expect(imported.profile.statusMapping.labels == ["Completed": "Done"])
        #expect(imported.profile.customFields.count <= CustomFieldDef.maxCount)
        #expect(!imported.profile.customFields.contains { $0.normalizedKey == "status" })
        #expect(imported.warnings.contains { $0.contains("custom fields") })
        #expect(imported.profile.localFile.folderPath == "/Users/t/Logs")
    }

    @Test("a mis-quoted webhook template imports but carries a warning")
    func templateWarning() throws {
        var hook = ServerProfile(name: "Hook", baseURL: "")
        hook.destinationKind = .webhook
        hook.webhook.url = "https://hooks.example.com/x"
        hook.webhook.bodyTemplate = "{\"task\": \"{{task}}\"}"
        let imported = try #require(try roundTrip([hook]).profiles.first)
        #expect(imported.warnings.contains { $0.contains("template") })
    }

    @Test("suggested file name is filesystem-safe")
    func fileName() {
        var p = ServerProfile(name: "Acme / Prod: EU", baseURL: "https://x.example.com")
        #expect(ProfileExchange.suggestedFileName(for: [p]) == "Acme - Prod- EU.dailylog")
        p.name = "x"
        #expect(ProfileExchange.suggestedFileName(for: [p, p]) == "Daily Log profiles.dailylog")
    }

    @Test("sensitive header detection")
    func sensitiveHeaders() {
        for name in ["Authorization", "X-API-Key", "Cookie", "X-Auth-Token", "x-secret"] {
            #expect(ProfileExchange.isSensitiveHeader(name))
        }
        for name in ["X-Org", "Accept-Language", "X-Tenant"] {
            #expect(!ProfileExchange.isSensitiveHeader(name))
        }
    }
}
