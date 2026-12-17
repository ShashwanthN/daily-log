import Foundation
import FoundationModels
import Testing
@testable import DailyLog

@Suite struct CustomFieldsTests {
    private func choice(_ key: String = "category", options: [String] = ["Bug", "Feature", "Chore"], defaultValue: String = "") -> CustomFieldDef {
        CustomFieldDef(key: key, label: "Category", options: options, defaultValue: defaultValue)
    }

    private func text(_ key: String = "tags", defaultValue: String = "") -> CustomFieldDef {
        CustomFieldDef(key: key, label: "Tags", defaultValue: defaultValue)
    }

    @Test func normalizedKeyStripsInvalidCharacters() {
        #expect(CustomFieldDef(key: " Bug-Type! ", label: "x").normalizedKey == "bugtype")
        #expect(CustomFieldDef(key: "my_key2", label: "x").normalizedKey == "my_key2")
    }

    @Test func sanitizedDropsBlankReservedAndDuplicateKeys() {
        let fields = [
            CustomFieldDef(key: "  ", label: "Blank"),
            CustomFieldDef(key: "!!!", label: "Symbols"),
            CustomFieldDef(key: "Status", label: "Reserved"),
            CustomFieldDef(key: "Tags", label: "Tags"),
            CustomFieldDef(key: "tags", label: "Dup"),
            CustomFieldDef(key: "area", label: "Area"),
        ]
        let result = CustomFieldDef.sanitized(fields)
        #expect(result.map(\.key) == ["tags", "area"])
    }

    @Test func sanitizedCapsAtMaxCount() {
        let fields = (0..<6).map { CustomFieldDef(key: "f\($0)", label: "F\($0)") }
        #expect(CustomFieldDef.sanitized(fields).count == CustomFieldDef.maxCount)
    }

    @Test func sanitizedCleansLabelOptionsAndDefault() {
        let field = CustomFieldDef(key: "Kind", label: "  ", options: [" Bug ", "bug", "", "Feature"], defaultValue: "FEATURE")
        let result = CustomFieldDef.sanitized([field])[0]
        #expect(result.label == "kind")
        #expect(result.options == ["Bug", "Feature"])
        #expect(result.defaultValue == "Feature")
        let bad = CustomFieldDef.sanitized([CustomFieldDef(key: "kind", label: "K", options: ["A"], defaultValue: "zzz")])[0]
        #expect(bad.defaultValue == "")
    }

    @Test func sanitizedCapsOptions() {
        let options = (0..<30).map { "o\($0)" }
        #expect(CustomFieldDef.sanitized([choice(options: options)])[0].options.count == CustomFieldDef.maxOptions)
    }

    @Test func choiceMatchesOptionCaseInsensitively() {
        let field = choice()
        #expect(field.normalized("bug") == "Bug")
        #expect(field.normalized("  FEATURE ") == "Feature")
    }

    @Test func choiceFallsBackToDefaultOrNil() {
        #expect(choice().normalized("banana") == nil)
        #expect(choice().normalized(nil) == nil)
        #expect(choice().normalized("none") == nil)
        #expect(choice(defaultValue: "chore").normalized("banana") == "Chore")
        #expect(choice(defaultValue: "chore").normalized("") == "Chore")
        #expect(choice(defaultValue: "nope").normalized("") == nil)
    }

    @Test func freeTextIsCollapsedAndCapped() {
        #expect(text().normalized("  a   b\nc ") == "a b c")
        #expect(text().normalized(String(repeating: "x", count: 500))?.count == CustomFieldDef.maxValueLength)
        #expect(text().normalized("") == nil)
        #expect(text(defaultValue: "misc").normalized("   ") == "misc")
    }

    @Test func schemaChoicesAppendNoneUnlessPresent() {
        #expect(choice().schemaChoices == ["Bug", "Feature", "Chore", "none"])
        #expect(choice(options: ["Yes", "None"]).schemaChoices == ["Yes", "None"])
    }

    @Test func promptLinesStayShort() {
        #expect(choice().promptLine == "Category (category): pick one of Bug, Feature, Chore; use none if unclear.")
        #expect(text().promptLine == "Tags (tags): a few words, or empty if not mentioned.")
        #expect(CustomFieldDef.promptBlock([]) == "")
        let block = CustomFieldDef.promptBlock([choice(), text()])
        #expect(block.hasPrefix("\nExtra fields for each entry:\n- Category"))
        #expect(block.components(separatedBy: "\n").count == 4)
    }

    @Test func extrasParseDefensively() {
        let fields = [choice(defaultValue: "Chore"), text()]
        let extras = CustomFieldDef.extras(from: { ["category": "weird", "tags": " ui,  polish "][$0] }, fields: fields)
        #expect(extras == ["category": "Chore", "tags": "ui, polish"])
        #expect(CustomFieldDef.extras(from: { _ in nil }, fields: [choice(), text()]).isEmpty)
        #expect(CustomFieldDef.extras(from: { _ in "Bug" }, fields: []).isEmpty)
    }

    @Test func schemaPropertiesMatchFields() throws {
        #expect(Organizer.customFieldProperties([]).isEmpty)
        let props = Organizer.customFieldProperties([choice(), text()])
        #expect(props.count == 2)
        let item = DynamicGenerationSchema(name: "Entry", properties: [
            .init(name: "task", schema: .init(type: String.self)),
        ] + props)
        let root = DynamicGenerationSchema(name: "Log", properties: [.init(name: "entries", schema: .init(arrayOf: item))])
        _ = try GenerationSchema(root: root, dependencies: [])
    }

    @Test func filterDuplicatesPreservesExtras() {
        var draft = Draft(task: "Ship the custom fields extraction", projectID: "p1", newProjectName: nil, status: .completed)
        draft.extras = ["category": "Feature"]
        let kept = Organizer.filterDuplicates([draft], existingTasks: [])
        #expect(kept.first?.extras == ["category": "Feature"])
    }
}
