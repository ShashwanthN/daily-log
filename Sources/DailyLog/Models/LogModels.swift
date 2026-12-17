import SwiftUI

struct User: Codable, Hashable {
    var id: String
    var email: String?
    var name: String?
    var role: String?
}

/// The API returns 0/1 for some booleans.
struct FlexBool: Codable, Hashable {
    var value: Bool
    init(_ value: Bool) { self.value = value }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { value = b }
        else if let i = try? c.decode(Int.self) { value = i != 0 }
        else { value = false }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }
}

struct Project: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var pinned: FlexBool?
    var isPinned: Bool { pinned?.value ?? false }
}

struct LogTask: Codable, Identifiable, Hashable {
    var id: String
    var projectId: String
    var projectName: String?
    var date: String
    var task: String
    var reference: String?
    var comments: String?
    var status: String
    var startTime: String?
    var endTime: String?
    /// Values for the profile's custom fields. Never sent to the Daily Log API.
    var extras: [String: String]?
    /// In-memory warning set when a task was delivered but couldn't be saved to local history.
    /// Never persisted to the ledger or decoded from API responses.
    var deliveryWarning: String? = nil

    private enum CodingKeys: String, CodingKey {
        case id, projectId, projectName, date, task, reference, comments, status, startTime, endTime, extras
    }
}

struct NewTask: Encodable {
    var projectId: String
    var date: String
    var task: String
    var reference = ""
    var comments = ""
    var status: String
    var startTime = ""
    var endTime = ""
    /// Values for the profile's custom fields, keyed by `CustomFieldDef.normalizedKey`. Not part of the Daily Log API body.
    var extras: [String: String] = [:]
    /// Display name of the project, for destinations that have no project IDs.
    var projectName: String = ""

    private enum CodingKeys: String, CodingKey {
        case projectId, date, task, reference, comments, status, startTime, endTime
    }
}

enum TaskStatus: String, CaseIterable, Identifiable {
    case notStarted = "Not Started"
    case inProgress = "In Progress"
    case tomorrow = "Tomorrow"
    case completed = "Completed"
    case blocked = "Blocked"

    var id: String { rawValue }

    init(raw: String) { self = TaskStatus(rawValue: raw) ?? .notStarted }

    // Same palette as the site.
    var background: Color {
        switch self {
        case .notStarted: Color(hex: 0xE8EAED)
        case .inProgress: Color(hex: 0xFCE8B2)
        case .tomorrow: Color(hex: 0xC6DAFC)
        case .completed: Color(hex: 0xB7E1CD)
        case .blocked: Color(hex: 0xF4C7C3)
        }
    }

    var foreground: Color {
        switch self {
        case .notStarted: Color(hex: 0x3C4043)
        case .inProgress: Color(hex: 0x7A5C00)
        case .tomorrow: Color(hex: 0x0B4A6F)
        case .completed: Color(hex: 0x0D5132)
        case .blocked: Color(hex: 0x8A1C12)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

enum DayFormat {
    static let api: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    static let title: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEE d MMM")
        return f
    }()
}
