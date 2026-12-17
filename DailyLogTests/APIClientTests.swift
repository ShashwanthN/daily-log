import Foundation
import Testing
@testable import DailyLog

private struct ProjectsBox: Decodable {
    var projects: [Project]
}

@Suite("APIClient transport and decoding")
struct APIClientTests {
    private func profile(
        baseURL: String = "https://host:8443",
        apiPrefix: String = "/api",
        authMode: AuthMode = .bearer,
        customHeaders: [CustomHeader] = []
    ) -> ServerProfile {
        ServerProfile(
            name: "Test",
            baseURL: baseURL,
            apiPrefix: apiPrefix,
            authMode: authMode,
            customHeaders: customHeaders
        )
    }

    @Test("bearer request sets authorization and JSON headers without cookies or Origin")
    func bearerRequest() throws {
        let client = APIClient(
            profile: profile(authMode: .bearer),
            credential: "  tok_123 \n"
        )
        let request = try client.makeRequest("POST", "/tasks")

        #expect(request.url?.absoluteString == "https://host:8443/api/tasks")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok_123")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Origin") == nil)
        #expect(request.httpShouldHandleCookies == false)
    }

    @Test("apiKey request applies configured header and prefix")
    func apiKeyRequest() throws {
        let plainClient = APIClient(
            profile: profile(authMode: .apiKey(header: "X-API-Key", prefix: "")),
            credential: "  key-abc  "
        )
        let plainRequest = try plainClient.makeRequest("GET", "/projects")
        #expect(plainRequest.value(forHTTPHeaderField: "X-API-Key") == "key-abc")
        #expect(plainRequest.value(forHTTPHeaderField: "Authorization") == nil)

        let prefixedClient = APIClient(
            profile: profile(authMode: .apiKey(header: "Authorization", prefix: "ApiKey")),
            credential: " key-abc "
        )
        let prefixedRequest = try prefixedClient.makeRequest("GET", "/projects")
        #expect(prefixedRequest.value(forHTTPHeaderField: "Authorization") == "ApiKey key-abc")
        #expect(prefixedRequest.value(forHTTPHeaderField: "X-API-Key") == nil)
    }

    @Test("cookie request sets Cookie and optional Origin")
    func cookieRequest() throws {
        let originClient = APIClient(
            profile: profile(
                baseURL: "https://host:8443",
                authMode: .cookie(name: "app_session", sendOrigin: true)
            ),
            credential: "sess-123"
        )
        let originRequest = try originClient.makeRequest("GET", "/auth-me")
        #expect(originRequest.value(forHTTPHeaderField: "Cookie") == "app_session=sess-123")
        #expect(originRequest.value(forHTTPHeaderField: "Origin") == "https://host:8443")

        let noOriginClient = APIClient(
            profile: profile(
                baseURL: "https://host:8443",
                authMode: .cookie(name: "app_session", sendOrigin: false)
            ),
            credential: "sess-123"
        )
        let noOriginRequest = try noOriginClient.makeRequest("GET", "/auth-me")
        #expect(noOriginRequest.value(forHTTPHeaderField: "Cookie") == "app_session=sess-123")
        #expect(noOriginRequest.value(forHTTPHeaderField: "Origin") == nil)
    }

    @Test("none auth succeeds with empty credential and sets no auth header")
    func noneAuthRequest() throws {
        let client = APIClient(
            profile: profile(authMode: .none),
            credential: ""
        )
        let request = try client.makeRequest("GET", "/projects")

        #expect(request.url?.absoluteString == "https://host:8443/api/projects")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(request.value(forHTTPHeaderField: "X-API-Key") == nil)
    }

    @Test("custom headers apply enabled non-blank names and skip disabled or blank entries")
    func customHeaders() throws {
        let headers = [
            CustomHeader(id: UUID(), name: "X-Trace", value: "abc", enabled: true),
            CustomHeader(id: UUID(), name: "X-Disabled", value: "no", enabled: false),
            CustomHeader(id: UUID(), name: "   ", value: "blank", enabled: true),
            CustomHeader(id: UUID(), name: " X-Trimmed ", value: "yes", enabled: true),
        ]
        let client = APIClient(
            profile: profile(authMode: .none, customHeaders: headers),
            credential: ""
        )
        let request = try client.makeRequest("GET", "/projects")

        #expect(request.value(forHTTPHeaderField: "X-Trace") == "abc")
        #expect(request.value(forHTTPHeaderField: "X-Trimmed") == "yes")
        #expect(request.value(forHTTPHeaderField: "X-Disabled") == nil)
        let values = Set((request.allHTTPHeaderFields ?? [:]).values)
        #expect(!values.contains("no"))
        #expect(!values.contains("blank"))
    }

    @Test("custom apiPrefix builds expected request path")
    func customAPIPrefix() throws {
        let v2Client = APIClient(
            profile: profile(baseURL: "https://host:8443/", apiPrefix: "/v2", authMode: .none),
            credential: ""
        )
        let v2Request = try v2Client.makeRequest("GET", "/projects")
        #expect(v2Request.url?.absoluteString == "https://host:8443/v2/projects")

        let noPrefixClient = APIClient(
            profile: profile(baseURL: "https://host:8443", apiPrefix: "", authMode: .none),
            credential: ""
        )
        let noPrefixRequest = try noPrefixClient.makeRequest("GET", "/projects")
        #expect(noPrefixRequest.url?.absoluteString == "https://host:8443/projects")
    }

    @Test("missing credential throws noSession when auth requires one")
    func missingCredentialThrowsNoSession() {
        let client = APIClient(
            profile: profile(authMode: .bearer),
            credential: "   "
        )
        do {
            _ = try client.makeRequest("GET", "/auth-me")
            Issue.record("Expected APIError.noSession")
        } catch APIError.noSession {
            // Expected.
        } catch {
            Issue.record("Expected APIError.noSession, got \(error)")
        }
    }

    @Test("invalid base URL throws invalidConfiguration")
    func invalidBaseURLThrowsInvalidConfiguration() {
        let client = APIClient(
            profile: profile(baseURL: "ftp://example.com", authMode: .none),
            credential: ""
        )
        do {
            _ = try client.makeRequest("GET", "/projects")
            Issue.record("Expected APIError.invalidConfiguration")
        } catch APIError.invalidConfiguration {
            // Expected.
        } catch {
            Issue.record("Expected APIError.invalidConfiguration, got \(error)")
        }
    }

    @Test("decodeResponse maps 401 to unauthorized")
    func decodeResponseUnauthorized() {
        let client = APIClient(profile: profile(authMode: .none), credential: "")
        do {
            _ = try client.decodeResponse(Data(), statusCode: 401, as: Project.self)
            Issue.record("Expected APIError.unauthorized")
        } catch APIError.unauthorized {
            // Expected.
        } catch {
            Issue.record("Expected APIError.unauthorized, got \(error)")
        }
    }

    @Test("decodeResponse maps 422 error payload to server error")
    func decodeResponseServerError() {
        let client = APIClient(profile: profile(authMode: .none), credential: "")
        do {
            _ = try client.decodeResponse(
                Data(#"{"error":"bad"}"#.utf8),
                statusCode: 422,
                as: Project.self
            )
            Issue.record("Expected APIError.server(422, bad)")
        } catch APIError.server(let code, let message) {
            #expect(code == 422)
            #expect(message == "bad")
        } catch {
            Issue.record("Expected APIError.server(422, bad), got \(error)")
        }
    }

    @Test("decodeResponse decodes Project with FlexBool 0/1 and true/false")
    func decodeProjectFlexBool() throws {
        let client = APIClient(profile: profile(authMode: .none), credential: "")
        let json = """
        {
          "projects": [
            { "id": "p0", "name": "Zero", "pinned": 0 },
            { "id": "p1", "name": "One", "pinned": 1 },
            { "id": "p2", "name": "True", "pinned": true },
            { "id": "p3", "name": "False", "pinned": false }
          ]
        }
        """
        let box = try client.decodeResponse(
            Data(json.utf8),
            statusCode: 200,
            as: ProjectsBox.self
        )
        #expect(box.projects.map(\.id) == ["p0", "p1", "p2", "p3"])
        #expect(box.projects.map(\.isPinned) == [false, true, true, false])
    }

    @Test("identityEndpointOrder prioritizes /whoami for token auth and /auth-me for cookie auth")
    func identityEndpointOrder() {
        #expect(APIClient.identityEndpointOrder(for: .bearer) == ["/whoami", "/auth-me"])
        #expect(APIClient.identityEndpointOrder(for: .apiKey(header: "X-API-Key", prefix: "")) == ["/whoami", "/auth-me"])
        #expect(APIClient.identityEndpointOrder(for: .none) == ["/whoami", "/auth-me"])
        #expect(APIClient.identityEndpointOrder(for: .cookie(name: "session", sendOrigin: true)) == ["/auth-me", "/whoami"])
    }

    @Test("shouldFallbackIdentityEndpoint falls back on 401/404/405 only")
    func identityEndpointFallbackPolicy() {
        #expect(APIClient.shouldFallbackIdentityEndpoint(after: .unauthorized) == true)
        #expect(APIClient.shouldFallbackIdentityEndpoint(after: .server(404, "Not found")) == true)
        #expect(APIClient.shouldFallbackIdentityEndpoint(after: .server(405, "Method not allowed")) == true)
        #expect(APIClient.shouldFallbackIdentityEndpoint(after: .server(500, "Server error")) == false)
        #expect(APIClient.shouldFallbackIdentityEndpoint(after: .noSession) == false)
        #expect(APIClient.shouldFallbackIdentityEndpoint(after: .invalidConfiguration) == false)
    }

    @Test("decodeResponse decodes both /whoami boxed user payload and top-level User")
    func decodeIdentityPayloads() throws {
        let client = APIClient(profile: profile(authMode: .bearer), credential: "tok_123")
        let whoamiJSON = """
        {
          "user": { "id": "u1", "name": "Ada Lovelace", "email": "ada@example.com" },
          "via": "api_key",
          "key": { "id": "k1", "name": "Laptop", "scopes": ["tasks:read"] }
        }
        """
        let boxed = try client.decodeResponse(
            Data(whoamiJSON.utf8),
            statusCode: 200,
            as: APIClient.UserResponse.self
        )
        #expect(boxed.user.id == "u1")
        #expect(boxed.user.name == "Ada Lovelace")
        #expect(boxed.user.email == "ada@example.com")

        let directJSON = """
        { "id": "u2", "name": "Grace Hopper", "role": "engineer" }
        """
        let direct = try client.decodeResponse(
            Data(directJSON.utf8),
            statusCode: 200,
            as: APIClient.UserResponse.self
        )
        #expect(direct.user.id == "u2")
        #expect(direct.user.name == "Grace Hopper")
        #expect(direct.user.role == "engineer")
    }
}
