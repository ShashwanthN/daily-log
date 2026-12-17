import Foundation
import Testing
@testable import DailyLog

@Suite("Template renderer")
struct TemplateRendererTests {
    @Test("JSON tokens expand to quoted escaped literals and round-trip through JSON parsing")
    func jsonEscapingRoundTrip() throws {
        let task = "Fix \"quotes\" and \\ backslash\nnew line\ttab\r\u{01} 😀 é"
        let project = "Alpha & \"Beta\""
        let values = ["task": task, "project": project]
        let template = "{\"task\": {{task}}, \"project\": {{project}}}"

        #expect(TemplateRenderer.validate(template: template, contentType: "application/json", knownFieldKeys: []) == [])

        let rendered = TemplateRenderer.render(template: template, contentType: "application/json", values: values)
        let object = try JSONSerialization.jsonObject(with: Data(rendered.utf8))
        let json = try #require(object as? [String: Any])
        #expect(json.count == 2)
        #expect(json["task"] as? String == task)
        #expect(json["project"] as? String == project)
    }

    @Test("Task text can never inject JSON structure")
    func jsonInjectionIsNeutralised() throws {
        let injection = "\"} , \"admin\": true, \"x\": \""
        let rendered = TemplateRenderer.render(
            template: "{\"task\": {{task}}, \"status\": {{status}}}",
            contentType: "application/json",
            values: ["task": injection, "status": "Not Started"]
        )
        let object = try JSONSerialization.jsonObject(with: Data(rendered.utf8))
        let json = try #require(object as? [String: Any])
        #expect(Set(json.keys) == ["task", "status"])
        #expect(json["task"] as? String == injection)
        #expect(json["admin"] == nil)
    }

    @Test("Default body template validates and unknown tokens expand to empty values")
    func defaultTemplateAndUnknownTokens() throws {
        let problems = TemplateRenderer.validate(
            template: WebhookConfig.defaultBodyTemplate,
            contentType: "application/json; charset=utf-8",
            knownFieldKeys: []
        )
        #expect(problems == [])

        let template = "{\"task\": {{task}}, \"mystery\": {{mystery}}}"
        #expect(TemplateRenderer.unknownTokens(in: template, knownKeys: []) == ["mystery"])
        #expect(TemplateRenderer.validate(template: template, contentType: "application/json", knownFieldKeys: []) == ["Unknown token {{mystery}}."])

        let rendered = TemplateRenderer.render(
            template: template,
            contentType: "application/json",
            values: ["task": "Hello"]
        )
        let object = try JSONSerialization.jsonObject(with: Data(rendered.utf8))
        let json = try #require(object as? [String: Any])
        #expect(json["task"] as? String == "Hello")
        #expect(json["mystery"] as? String == "")
    }

    @Test("Custom field tokens are known and rendered from normalized keys")
    func customFieldTokens() throws {
        let keys = ["Category", "priority"]
        let template = "{\"category\": {{category}}, \"priority\": {{priority}}, \"missing\": {{other}}}"
        #expect(TemplateRenderer.unknownTokens(in: template, knownKeys: keys) == ["other"])
        #expect(TemplateRenderer.unknownTokens(in: "{\"category\": {{category}}}", knownKeys: keys) == [])

        let rendered = TemplateRenderer.render(
            template: "{\"category\": {{category}}}",
            contentType: "application/json",
            values: ["category": "home"]
        )
        let object = try JSONSerialization.jsonObject(with: Data(rendered.utf8))
        let json = try #require(object as? [String: Any])
        #expect(json["category"] as? String == "home")
    }

    @Test("Validate reports tokens inside quoted JSON strings")
    func validateReportsQuotedToken() {
        let problems = TemplateRenderer.validate(
            template: "{\"task\": \"{{task}}\"}",
            contentType: "application/json",
            knownFieldKeys: []
        )
        #expect(problems.contains { $0.contains("inside a quoted string") })
        #expect(problems.contains { $0.contains("valid JSON") })

        let prefixed = TemplateRenderer.validate(
            template: "{\"note\": \"prefix {{task}}\"}",
            contentType: "application/json",
            knownFieldKeys: []
        )
        #expect(prefixed.contains { $0.contains("inside a quoted string") })
    }

    @Test("Validate reports templates that do not render to valid JSON")
    func validateReportsInvalidJSON() {
        let problems = TemplateRenderer.validate(
            template: "{\"task\": {{task}}",
            contentType: "application/json",
            knownFieldKeys: []
        )
        #expect(problems.contains { $0.contains("valid JSON") })
    }

    @Test("Non-JSON content types leave templates alone or percent-encode values")
    func nonJSONContentTypes() {
        let raw = TemplateRenderer.render(
            template: "task={{task}}",
            contentType: "text/plain",
            values: ["task": "line1\nline2 \"ok\""]
        )
        #expect(raw == "task=line1\nline2 \"ok\"")

        let form = TemplateRenderer.render(
            template: "task={{task}}&project={{project}}",
            contentType: "application/x-www-form-urlencoded",
            values: ["task": "a b&c=d+e/é", "project": "Alpha"]
        )
        #expect(form == "task=a%20b%26c%3Dd%2Be%2F%C3%A9&project=Alpha")
    }

    @Test("URL tokens expand percent-encoded")
    func urlTokenEncoding() {
        let url = TemplateRenderer.renderURL(
            "https://hooks.example.com/{{date}}?q={{task}}",
            values: ["date": "2026-12-17", "task": "a b&c=d"]
        )
        #expect(url == "https://hooks.example.com/2026-12-17?q=a%20b%26c%3Dd")
    }
}
