import Foundation

/// Sanitising, value validation and prompt/schema helpers for per-profile custom fields.
extension CustomFieldDef {
    /// Keys that would collide with the task payload, the extraction schema or webhook tokens.
    static let reservedKeys: Set<String> = [
        "task", "project", "project_id", "status", "date", "start_time", "end_time",
        "reference", "comments", "entries",
    ]

    /// Sentinel offered to the model as "no value" for choice fields.
    static let noneOption = "none"

    static let maxOptions = 12
    static let maxValueLength = 80
    static let maxLabelLength = 40

    var isChoice: Bool { !options.isEmpty }

    /// Trimmed, non-blank, de-duplicated (case-insensitive) options, capped at `maxOptions`.
    var cleanOptions: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for option in options {
            let value = Self.collapse(option)
            guard !value.isEmpty, seen.insert(value.lowercased()).inserted else { continue }
            result.append(String(value.prefix(Self.maxValueLength)))
            if result.count >= Self.maxOptions { break }
        }
        return result
    }

    /// Drops blank, reserved and duplicate keys, cleans labels/options/defaults and caps the list at `maxCount`.
    static func sanitized(_ fields: [CustomFieldDef]) -> [CustomFieldDef] {
        var seen = Set<String>()
        var result: [CustomFieldDef] = []
        for var field in fields {
            let key = field.normalizedKey
            guard !key.isEmpty, !reservedKeys.contains(key), seen.insert(key).inserted else { continue }
            field.key = key
            let label = collapse(field.label)
            field.label = label.isEmpty ? key : String(label.prefix(maxLabelLength))
            field.options = field.cleanOptions
            field.defaultValue = field.normalized(field.defaultValue, fallbackToDefault: false) ?? ""
            result.append(field)
            if result.count >= maxCount { break }
        }
        return result
    }

    /// Validates `raw` against this field. Choice fields return the matching option (case-insensitive, canonical
    /// spelling); free-text fields return the whitespace-collapsed value capped at `maxValueLength`.
    /// Missing, blank, `none` or unrecognised values fall back to `defaultValue` unless `fallbackToDefault` is false,
    /// in which case they return nil.
    func normalized(_ raw: String?, fallbackToDefault: Bool = true) -> String? {
        let value = Self.collapse(raw ?? "")
        let fallback: String? = {
            guard fallbackToDefault else { return nil }
            let d = defaultValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if d.isEmpty { return nil }
            if isChoice { return cleanOptions.first { $0.caseInsensitiveCompare(d) == .orderedSame } }
            return String(Self.collapse(d).prefix(Self.maxValueLength))
        }()
        guard !value.isEmpty else { return fallback }
        if isChoice {
            if let match = cleanOptions.first(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) { return match }
            return fallback
        }
        return String(value.prefix(Self.maxValueLength))
    }

    /// Choice values offered to the model: the options plus a "none" escape hatch (unless an option already is "none").
    var schemaChoices: [String] {
        let choices = cleanOptions
        if choices.contains(where: { $0.caseInsensitiveCompare(Self.noneOption) == .orderedSame }) { return choices }
        return choices + [Self.noneOption]
    }

    /// One short instruction line for the extraction prompt.
    var promptLine: String {
        let name = Self.collapse(label).isEmpty ? normalizedKey : String(Self.collapse(label).prefix(Self.maxLabelLength))
        if isChoice {
            return "\(name) (\(normalizedKey)): pick one of \(cleanOptions.joined(separator: ", ")); use \(Self.noneOption) if unclear."
        }
        return "\(name) (\(normalizedKey)): a few words, or empty if not mentioned."
    }

    /// Prompt paragraph for all fields; empty string when there are none so the base prompt is unchanged.
    static func promptBlock(_ fields: [CustomFieldDef]) -> String {
        guard !fields.isEmpty else { return "" }
        return "\nExtra fields for each entry:\n" + fields.map { "- " + $0.promptLine }.joined(separator: "\n")
    }

    /// Extras for a draft from raw model output. `read` returns the raw string for a field key, or nil if absent.
    /// Only non-empty values are kept (blank ones fall back to the field default).
    static func extras(from read: (String) -> String?, fields: [CustomFieldDef]) -> [String: String] {
        var values: [String: String] = [:]
        for field in fields {
            let key = field.normalizedKey
            if let value = field.normalized(read(key)) { values[key] = value }
        }
        return values
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
