import Foundation

/// Expands `{{token}}` placeholders in webhook URLs and bodies.
///
/// Built-in tokens: `task`, `project`, `project_id`, `status`, `date`, `start_time`, `end_time`,
/// `reference`, `comments`, plus `{{<key>}}` for each custom field's `normalizedKey`.
enum TemplateRenderer {
    static let builtInTokens = [
        "task", "project", "project_id", "status", "date",
        "start_time", "end_time", "reference", "comments",
    ]

    private struct Match {
        let name: String
        let range: Range<String.Index>
    }

    private enum ContentKind {
        case json, form, raw
    }

    // MARK: Public API

    /// Human-readable problems with a template; an empty array means it is valid.
    ///
    /// `knownFieldKeys` are the custom field keys (normalized internally); built-in tokens are always known.
    /// For JSON content types, tokens expand to quoted string literals, so a token inside quotes or a template
    /// that doesn't render to valid JSON is reported.
    static func validate(template: String, contentType: String, knownFieldKeys: [String]) -> [String] {
        var problems: [String] = []
        for name in unknownTokens(in: template, knownKeys: knownFieldKeys) {
            problems.append("Unknown token {{\(name)}}.")
        }
        guard kind(for: contentType) == .json else { return problems }

        var reported = Set<String>()
        for match in scan(template) where isInsideJSONString(template, at: match.range.lowerBound) {
            let lowered = match.name.lowercased()
            guard reported.insert(lowered).inserted else { continue }
            problems.append("Token {{\(match.name)}} is inside a quoted string. JSON tokens already include their own quotes; write {{\(match.name)}} without surrounding quotes.")
        }

        let rendered = render(
            template: template,
            contentType: contentType,
            values: sampleValues(knownFieldKeys: knownFieldKeys)
        )
        if !isValidJSON(rendered) {
            problems.append("The template does not produce valid JSON.")
        }
        return problems
    }

    /// Token names in `template` that aren't built in or in `knownKeys`, in order of first appearance.
    static func unknownTokens(in template: String, knownKeys: [String]) -> [String] {
        let known = knownTokenSet(knownFieldKeys: knownKeys)
        var seen = Set<String>()
        var result: [String] = []
        for match in scan(template) {
            let lowered = match.name.lowercased()
            guard !known.contains(lowered), seen.insert(lowered).inserted else { continue }
            result.append(match.name)
        }
        return result
    }

    /// Replaces tokens with values formatted for `contentType`:
    /// JSON → escaped, quoted string literals; form-urlencoded → percent-encoded; otherwise raw.
    static func render(template: String, contentType: String, values: [String: String]) -> String {
        let kind = kind(for: contentType)
        return replacingTokens(in: template, values: values) { value in
            switch kind {
            case .json: return jsonStringLiteral(value)
            case .form: return percentEncode(value)
            case .raw: return value
            }
        }
    }

    /// Replaces tokens in a URL template with percent-encoded values; literal text is left untouched.
    static func renderURL(_ template: String, values: [String: String]) -> String {
        replacingTokens(in: template, values: values) { percentEncode($0) }
    }

    /// Placeholder values used when validating templates and URLs.
    static func sampleValues(knownFieldKeys: [String], date: String = "2026-01-15") -> [String: String] {
        var values: [String: String] = [
            "task": "Sample task",
            "project": "Sample project",
            "project_id": "sample-project-id",
            "status": TaskStatus.inProgress.rawValue,
            "date": date,
            "start_time": "09:00",
            "end_time": "10:00",
            "reference": "REF-1",
            "comments": "Sample comment",
        ]
        for key in knownFieldKeys {
            let normalized = normalizeKey(key)
            if !normalized.isEmpty { values[normalized] = "sample" }
        }
        return values
    }

    /// Normalized custom field key used as a token name.
    static func normalizeKey(_ key: String) -> String {
        key.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    // MARK: Rendering helpers

    private static func replacingTokens(in template: String, values: [String: String], transform: (String) -> String) -> String {
        let matches = scan(template)
        guard !matches.isEmpty else { return template }
        var out = ""
        var cursor = template.startIndex
        for match in matches {
            out += template[cursor..<match.range.lowerBound]
            let value = values[match.name] ?? values[match.name.lowercased()] ?? ""
            out += transform(value)
            cursor = match.range.upperBound
        }
        out += template[cursor...]
        return out
    }

    private static func scan(_ template: String) -> [Match] {
        var matches: [Match] = []
        var index = template.startIndex
        while index < template.endIndex, let open = template[index...].range(of: "{{") {
            guard let close = template[open.upperBound...].range(of: "}}") else { break }
            let inner = template[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            let valid = !inner.isEmpty
                && !inner.contains("{") && !inner.contains("}")
                && !inner.contains("\n") && !inner.contains("\r")
            if valid {
                matches.append(Match(name: inner, range: open.lowerBound..<close.upperBound))
                index = close.upperBound
            } else {
                index = template.index(after: open.lowerBound)
            }
        }
        return matches
    }

    private static func knownTokenSet(knownFieldKeys: [String]) -> Set<String> {
        var known = Set(builtInTokens)
        for key in knownFieldKeys {
            let normalized = normalizeKey(key)
            if !normalized.isEmpty { known.insert(normalized) }
        }
        return known
    }

    private static func kind(for contentType: String) -> ContentKind {
        let lower = contentType.lowercased()
        if lower.contains("json") { return .json }
        if lower.contains("x-www-form-urlencoded") || lower.contains("form-urlencoded") { return .form }
        return .raw
    }

    private static func isInsideJSONString(_ text: String, at target: String.Index) -> Bool {
        var inString = false
        var escaped = false
        var index = text.startIndex
        while index < target && index < text.endIndex {
            let character = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else if character == "\"" {
                inString = true
            }
            index = text.index(after: index)
        }
        return inString
    }

    private static func isValidJSON(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil
    }

    /// A complete JSON string literal, including quotes, with quotes, backslashes, control characters
    /// and non-ASCII scalars escaped so a value can never inject JSON structure.
    static func jsonStringLiteral(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 || scalar.value > 0x7E {
                    if scalar.value <= 0xFFFF {
                        out += String(format: "\\u%04x", scalar.value)
                    } else {
                        for unit in String(scalar).utf16 {
                            out += String(format: "\\u%04x", unit)
                        }
                    }
                } else {
                    out.append(Character(scalar))
                }
            }
        }
        out += "\""
        return out
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func percentEncode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }
}
