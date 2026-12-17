import Foundation
import Testing
@testable import DailyLog

@Suite("ServerConfig and AuthMode")
struct ServerConfigTests {
    @Test("normalizedBaseURL trims whitespace and trailing slashes")
    func normalizedBaseURL() {
        let profile = ServerProfile(
            name: "Test",
            baseURL: "  https://example.com/base///  \n"
        )
        #expect(profile.normalizedBaseURL == "https://example.com/base")

        let rootProfile = ServerProfile(name: "Root", baseURL: "https://example.com/")
        #expect(rootProfile.normalizedBaseURL == "https://example.com")
    }

    @Test("normalizedAPIPrefix normalizes empty and slash variants")
    func normalizedAPIPrefix() {
        func normalized(_ prefix: String) -> String {
            ServerProfile(name: "Test", baseURL: "https://example.com", apiPrefix: prefix).normalizedAPIPrefix
        }

        #expect(normalized("") == "")
        #expect(normalized("   ") == "")
        #expect(normalized("api") == "/api")
        #expect(normalized("/api/") == "/api")
        #expect(normalized("/api/v2/") == "/api/v2")
    }

    @Test("isValidURL accepts http and https hosts and rejects invalid strings")
    func isValidURL() {
        #expect(ServerProfile(name: "Remote", baseURL: "https://example.com").isValidURL)
        #expect(ServerProfile(name: "Local", baseURL: "http://localhost:3000").isValidURL)

        #expect(!ServerProfile(name: "Empty", baseURL: "").isValidURL)
        #expect(!ServerProfile(name: "Whitespace", baseURL: "   ").isValidURL)
        #expect(!ServerProfile(name: "Relative", baseURL: "api/tasks").isValidURL)
        #expect(!ServerProfile(name: "FTP", baseURL: "ftp://example.com").isValidURL)
    }

    @Test("resolvedWebURL returns nil for empty, missing, or invalid URLs")
    func resolvedWebURL() {
        #expect(ServerProfile(name: "Nil", baseURL: "https://example.com", webURL: nil).resolvedWebURL == nil)
        #expect(ServerProfile(name: "Empty", baseURL: "https://example.com", webURL: "   ").resolvedWebURL == nil)
        #expect(ServerProfile(name: "Invalid", baseURL: "https://example.com", webURL: "not a url").resolvedWebURL == nil)
        #expect(ServerProfile(name: "FTP", baseURL: "https://example.com", webURL: "ftp://example.com").resolvedWebURL == nil)

        let resolved = ServerProfile(
            name: "Web",
            baseURL: "https://example.com",
            webURL: "  https://example.com/app  "
        ).resolvedWebURL
        #expect(resolved?.absoluteString == "https://example.com/app")
    }

    @Test("cookie extractCredential extracts named cookie and preserves raw value")
    func cookieCredentialExtraction() {
        let mode = AuthMode.cookie(name: "session", sendOrigin: true)
        #expect(mode.extractCredential(from: "other=1; session=abc123; Path=/") == "abc123")
        #expect(mode.extractCredential(from: "  abc123  ") == "abc123")
    }

    @Test("bearer extractCredential strips prefix case-insensitively and trims")
    func bearerCredentialExtraction() {
        let mode = AuthMode.bearer
        #expect(mode.extractCredential(from: "Bearer tok_123") == "tok_123")
        #expect(mode.extractCredential(from: "bearer tok_123") == "tok_123")
        #expect(mode.extractCredential(from: "Authorization: Bearer tok_123") == "tok_123")
        #expect(mode.extractCredential(from: "  Bearer   tok_123  ") == "tok_123")
        #expect(mode.extractCredential(from: "  tok_123  ") == "tok_123")
    }

    @Test("apiKey extractCredential trims whitespace")
    func apiKeyCredentialExtraction() {
        let mode = AuthMode.apiKey(header: "X-API-Key", prefix: "")
        #expect(mode.extractCredential(from: "  key-abc \n") == "key-abc")
    }

    @Test("Keychain accountKey produces distinct profile keys per UUID")
    func keychainAccountKeys() {
        let first = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let second = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

        let firstKey = Keychain.accountKey(for: first)
        let secondKey = Keychain.accountKey(for: second)

        #expect(firstKey == "profile.11111111-1111-1111-1111-111111111111")
        #expect(secondKey == "profile.22222222-2222-2222-2222-222222222222")
        #expect(firstKey != secondKey)
    }

    @Test("profiles saved by an older version, including a removed environment field, still decode")
    func legacySavedProfileDecodes() throws {
        let json = """
        [{"id":"BBA00B99-503D-4A50-8FC3-F19FEC139D0A","name":"Primary","baseURL":"https://tasks.example.com",
          "apiPrefix":"/api","authMode":{"bearer":{}},"customHeaders":[],"environmentKind":"Experiment"}]
        """
        let profiles = try JSONDecoder().decode([ServerProfile].self, from: Data(json.utf8))
        #expect(profiles.count == 1)
        #expect(profiles[0].name == "Primary")
        #expect(profiles[0].destinationKind == .standardAPI)
        #expect(profiles[0].authMode == .bearer)
        let reencoded = String(decoding: try JSONEncoder().encode(profiles), as: UTF8.self)
        #expect(!reencoded.contains("environmentKind"))
    }
}
