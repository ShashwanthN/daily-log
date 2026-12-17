import Foundation

/// Coding agents whose local session logs Daily Log can read.
enum SessionSource: String, CaseIterable, Identifiable, Hashable {
    case t3Code = "T3 Code"
    case claudeCode = "Claude Code"
    case openCode = "OpenCode"
    case antigravity = "Antigravity"

    var id: String { rawValue }
}

/// A single coding-agent conversation collected for the end-of-day digest.
struct WorkSession: Identifiable, Hashable {
    let id: String
    let source: SessionSource
    let title: String
    let projectName: String
    let workspacePath: String?
    let lastActivity: Date
    let prompts: [String]
    let outcomeSnippet: String?
    var alreadyDigested = false
    var include = true
    var isContinuation = false

    /// Sessions without a workspace folder share the `__NO_PROJECT__` group.
    var folderKey: String { workspacePath ?? "__NO_PROJECT__" }
    var isUnassignedFolder: Bool { workspacePath == nil }
}
