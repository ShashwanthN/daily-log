import AppKit
import Foundation
import FoundationModels

/// Turns free-form notes or spoken rambling into log entries with the on-device Apple Intelligence model.
enum Organizer {
    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    private static let newProject = "NEW"

    /// One flat string property per custom field: a choice (plus "none") when it has options, free text otherwise.
    static func customFieldProperties(_ fields: [CustomFieldDef]) -> [DynamicGenerationSchema.Property] {
        fields.map { field in
            let schema: DynamicGenerationSchema = field.isChoice
                ? DynamicGenerationSchema(name: "Field_\(field.normalizedKey)", anyOf: field.schemaChoices)
                : .init(type: String.self)
            return .init(name: field.normalizedKey, description: field.promptLine, schema: schema)
        }
    }

    static func organize(
        _ notes: String,
        projects: [Project],
        defaultStatus: TaskStatus,
        customFields: [CustomFieldDef] = []
    ) async throws -> [Draft] {
        let fields = CustomFieldDef.sanitized(customFields)
        let names = projects.map(\.name)
        let projectSchema = DynamicGenerationSchema(name: "Project", anyOf: names + [newProject])
        let statusSchema = DynamicGenerationSchema(name: "Status", anyOf: TaskStatus.allCases.map(\.rawValue))
        let item = DynamicGenerationSchema(name: "Entry", properties: [
            .init(name: "task", description: "One piece of work, concise and actionable, in the speaker's own words without speech fillers", schema: .init(type: String.self)),
            .init(name: "project", description: "The matching project it belongs to, or \(newProject) if none fits", schema: projectSchema),
            .init(name: "newProjectName", description: "When project is \(newProject): a short name for the new project, such as the client or product name. Otherwise empty.", schema: .init(type: String.self)),
            .init(name: "status", schema: statusSchema),
        ] + customFieldProperties(fields))
        let root = DynamicGenerationSchema(name: "Log", properties: [
            .init(name: "entries", schema: .init(arrayOf: item)),
        ])
        let schema = try GenerationSchema(root: root, dependencies: [])

        let projectList = names.isEmpty ? "None yet" : names.joined(separator: ", ")
        let session = LanguageModelSession(instructions: """
            You turn rough work notes or spoken rambling into clean daily work-log entries.
            Make one entry per distinct piece of work.
            Strip spoken fillers (um, uh, like, basically, so yeah, you know) and honor self-corrections (e.g. "actually no, make that...").
            Keep the writer's phrasing, fix obvious typos/transcription slips, and never invent work.
            Ignore small talk or meta-chatter that isn't a task.
            Projects: \(projectList).
            Status: Completed for finished/shipped/wrapped-up work, In Progress for ongoing/started work, \
            Tomorrow for work planned next or tomorrow, Blocked for stuck/waiting work, Not Started for unstarted tasks. \
            If unclear, use \(defaultStatus.rawValue).
            """ + CustomFieldDef.promptBlock(fields))
        let response = try await session.respond(to: String(notes.prefix(6000)), schema: schema)
        let entries = try response.content.value([GeneratedContent].self, forProperty: "entries")

        return entries.compactMap { entry in
            guard let task = try? entry.value(String.self, forProperty: "task"),
                  !task.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let projectName = (try? entry.value(String.self, forProperty: "project")) ?? newProject
            let status = TaskStatus(raw: (try? entry.value(String.self, forProperty: "status")) ?? defaultStatus.rawValue)
            let project = projects.first { $0.name == projectName }
            var newName: String?
            if project == nil, let n = try? entry.value(String.self, forProperty: "newProjectName"),
               !n.trimmingCharacters(in: .whitespaces).isEmpty {
                newName = n.trimmingCharacters(in: .whitespaces)
            }
            var draft = Draft(task: task, projectID: project?.id, newProjectName: newName, status: status)
            draft.extras = CustomFieldDef.extras(from: { try? entry.value(String.self, forProperty: $0) }, fields: fields)
            return draft
        }
    }

    /// Summarizes coding sessions folder-by-folder across all agents into reviewable task drafts.
    static func digest(
        _ sessions: [WorkSession],
        projects: [Project],
        existingTasks: [LogTask],
        recentTasks: [LogTask] = [],
        defaultStatus: TaskStatus,
        customFields: [CustomFieldDef] = [],
        onProgress: (@MainActor (String) -> Void)? = nil
    ) async throws -> [Draft] {
        let fields = CustomFieldDef.sanitized(customFields)
        let fieldBlock = CustomFieldDef.promptBlock(fields)
        let active = sessions.filter(\.include)
        guard !active.isEmpty else { return [] }

        let projectContexts = ProjectContext.build(projects: projects, todayTasks: existingTasks, recentTasks: recentTasks)
        let projectSummaryBlock = projectContexts.isEmpty
            ? "None yet"
            : projectContexts
                .sorted { ($0.recentTasks.isEmpty ? 1 : 0) < ($1.recentTasks.isEmpty ? 1 : 0) }
                .prefix(20)
                .map(\.promptLine)
                .joined(separator: "\n")

        let byFolder = Dictionary(grouping: active, by: \.folderKey)
        let folderKeys = byFolder.keys.sorted { a, b in
            if a == "__NO_PROJECT__" { return false }
            if b == "__NO_PROJECT__" { return true }
            let aMax = byFolder[a]?.map(\.lastActivity).max() ?? .distantPast
            let bMax = byFolder[b]?.map(\.lastActivity).max() ?? .distantPast
            return aMax > bMax
        }

        let names = projects.map(\.name)
        let projectSchema = DynamicGenerationSchema(name: "Project", anyOf: names + [newProject])
        let statusSchema = DynamicGenerationSchema(name: "Status", anyOf: TaskStatus.allCases.map(\.rawValue))
        let item = DynamicGenerationSchema(name: "Entry", properties: [
            .init(name: "task", description: "Concise work-log task summarizing what was built, fixed, or investigated", schema: .init(type: String.self)),
            .init(name: "project", description: "The matching project from Existing Projects based on their summary/status, or \(newProject) if none fits", schema: projectSchema),
            .init(name: "newProjectName", description: "When project is \(newProject): short repo or product name. Otherwise empty.", schema: .init(type: String.self)),
            .init(name: "status", schema: statusSchema),
        ] + customFieldProperties(fields))
        let root = DynamicGenerationSchema(name: "Log", properties: [
            .init(name: "entries", schema: .init(arrayOf: item)),
        ])
        let schema = try GenerationSchema(root: root, dependencies: [])

        let projectNamesByID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0.name) })
        var allDrafts: [Draft] = []
        let totalGroups = folderKeys.count

        for (index, key) in folderKeys.enumerated() {
            let groupSessions = byFolder[key] ?? []
            let isUnassigned = (key == "__NO_PROJECT__")
            let folderLabel = isUnassigned ? "Unassigned Sessions" : (groupSessions.first?.projectName ?? "Project")
            await MainActor.run {
                onProgress?("Summarizing \(folderLabel) (\(index + 1)/\(totalGroups))…")
            }

            if isUnassigned {
                // Process each no-project session separately so the LLM maps it using existing project summaries & status.
                for s in groupSessions {
                    let promptBody = formatSession(s, maxPrompts: 6)
                    let existingText = alreadyLoggedBlock(
                        existingTasks: existingTasks,
                        draftsSoFar: allDrafts,
                        projectNamesByID: projectNamesByID
                    )
                    let instructions = """
                        You convert an AI coding session (with NO project folder attached) into 0-2 work-log tasks.
                        Use the Existing Projects summary and current status below to decide which project this work belongs to.
                        Only use \(newProject) with a concise newProjectName if none of the existing projects fits what the session is about.
                        Write plain concise task descriptions without markdown links or full file paths (ideally under 15 words).
                        IGNORE and do NOT log: deleting temporary worktrees/branches/files, zipping/moving build artifacts, \
                        pure Q&A explanations, status checks, or trivial cleanup commands.
                        Sessions marked (follow-up after earlier digest) were already logged earlier today — only log distinct new follow-up work shown in their new prompts/outcome, not the original topic if already logged.
                        Already logged or drafted today:
                        \(existingText)
                        Do NOT repeat or reword any task already listed above. Return an empty entries list if nothing distinct and new needs logging.
                        Existing Projects (summary & current status):
                        \(projectSummaryBlock)
                        Status: Completed if finished/built/verified, In Progress if still ongoing/exploratory, \
                        Blocked if stuck. If unclear, use \(defaultStatus.rawValue).
                        """ + fieldBlock
                    let drafts = try await runDigestBatch(
                        promptBody: promptBody,
                        instructions: instructions,
                        schema: schema,
                        projects: projects,
                        existingTasks: existingTasks,
                        draftsSoFar: allDrafts,
                        defaultStatus: defaultStatus,
                        customFields: fields
                    )
                    allDrafts.append(contentsOf: drafts)
                }
            } else {
                let folderPath = groupSessions.first?.workspacePath ?? ""
                let batches = batchSessions(groupSessions, header: "Folder: \(folderLabel) (\(folderPath))\n", maxChars: 4500)
                for batch in batches {
                    let existingText = alreadyLoggedBlock(
                        existingTasks: existingTasks,
                        draftsSoFar: allDrafts,
                        projectNamesByID: projectNamesByID
                    )
                    let instructions = """
                        You compile a developer's AI coding sessions from ONE project folder ("\(folderLabel)") into 0-3 clean daily work-log tasks.
                        Sessions may come from different tools (T3 Code, Claude Code, OpenCode, Antigravity) on the same codebase — merge related work into concise, outcome-focused tasks.
                        Use the Existing Projects summary and current status below to map "\(folderLabel)" to the best matching existing project (even if the folder name differs, e.g. repo folder vs product name). Only use \(newProject) with newProjectName "\(folderLabel)" if none fits.
                        Write plain concise task descriptions without markdown links or full file paths (ideally under 15 words).
                        IGNORE and do NOT log: deleting temporary worktrees/branches/files, zipping/moving build artifacts, \
                        pure Q&A explanations ("how does X work"), status checks, or trivial one-off cleanup commands.
                        Sessions marked (follow-up after earlier digest) were already logged earlier today — only log distinct new follow-up work shown in their new prompts/outcome, not the original topic if already logged.
                        Already logged or drafted today:
                        \(existingText)
                        Do NOT repeat or reword any task already listed above. Return an empty entries list if all work in these sessions is already covered above.
                        Existing Projects (summary & current status):
                        \(projectSummaryBlock)
                        Status: Completed if finished/built/verified, In Progress if still ongoing/exploratory, \
                        Blocked if stuck. If unclear, use \(defaultStatus.rawValue).
                        """ + fieldBlock
                    let drafts = try await runDigestBatch(
                        promptBody: batch,
                        instructions: instructions,
                        schema: schema,
                        projects: projects,
                        existingTasks: existingTasks,
                        draftsSoFar: allDrafts,
                        defaultStatus: defaultStatus,
                        customFields: fields
                    )
                    allDrafts.append(contentsOf: drafts)
                }
            }
        }
        return allDrafts
    }

    private static func alreadyLoggedBlock(
        existingTasks: [LogTask],
        draftsSoFar: [Draft],
        projectNamesByID: [String: String]
    ) -> String {
        var lines: [String] = []
        for task in existingTasks {
            let projectLabel = task.projectName?.trimmingCharacters(in: .whitespacesAndNewlines)
                .nilIfEmpty ?? projectNamesByID[task.projectId]
            if let projectLabel {
                lines.append("- [\(projectLabel) | \(task.status)] \(task.task)")
            } else {
                lines.append("- [\(task.status)] \(task.task)")
            }
        }
        for draft in draftsSoFar {
            let projectLabel = draft.projectID.flatMap { projectNamesByID[$0] } ?? draft.newProjectName
            if let projectLabel {
                lines.append("- [\(projectLabel) | Draft] \(draft.task)")
            } else {
                lines.append("- [Draft] \(draft.task)")
            }
        }
        guard !lines.isEmpty else { return "- None yet" }
        return lines.prefix(40).joined(separator: "\n")
    }

    private static func formatSession(_ s: WorkSession, maxPrompts: Int) -> String {
        let marker = s.isContinuation ? " (follow-up after earlier digest)" : ""
        var line = "- [\(s.source.rawValue)]\(marker) \(s.title)"
        if !s.prompts.isEmpty {
            let label = s.isContinuation ? "New prompts" : "User asked"
            line += " | \(label): \(s.prompts.prefix(maxPrompts).joined(separator: "; "))"
        }
        if let outcome = s.outcomeSnippet, !outcome.isEmpty {
            let label = s.isContinuation ? "Latest outcome" : "Outcome"
            line += " | \(label): \(outcome)"
        }
        return line
    }

    private static func batchSessions(_ sessions: [WorkSession], header: String, maxChars: Int) -> [String] {
        var batches: [String] = []
        var current = header
        for s in sessions {
            let line = formatSession(s, maxPrompts: 6) + "\n"
            if current.count > header.count, current.count + line.count > maxChars {
                batches.append(current)
                current = header + line
            } else {
                current += line
            }
        }
        if current.count > header.count { batches.append(current) }
        return batches
    }

    private static func runDigestBatch(
        promptBody: String,
        instructions: String,
        schema: GenerationSchema,
        projects: [Project],
        existingTasks: [LogTask],
        draftsSoFar: [Draft],
        defaultStatus: TaskStatus,
        customFields: [CustomFieldDef]
    ) async throws -> [Draft] {
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: promptBody, schema: schema)
        let entries = try response.content.value([GeneratedContent].self, forProperty: "entries")
        var accepted: [Draft] = []
        for entry in entries {
            guard let task = try? entry.value(String.self, forProperty: "task"),
                  !task.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let trimmedTask = task.trimmingCharacters(in: .whitespacesAndNewlines)
            let projectName = (try? entry.value(String.self, forProperty: "project")) ?? newProject
            let status = TaskStatus(raw: (try? entry.value(String.self, forProperty: "status")) ?? defaultStatus.rawValue)
            let project = projects.first { $0.name.caseInsensitiveCompare(projectName) == .orderedSame }
            var newName: String?
            if project == nil, let n = try? entry.value(String.self, forProperty: "newProjectName"),
               !n.trimmingCharacters(in: .whitespaces).isEmpty {
                newName = n.trimmingCharacters(in: .whitespaces)
            }
            if isDuplicateTask(
                trimmedTask,
                projectID: project?.id,
                newProjectName: newName,
                projects: projects,
                existingTasks: existingTasks,
                draftsSoFar: draftsSoFar + accepted
            ) {
                continue
            }
            var draft = Draft(task: trimmedTask, projectID: project?.id, newProjectName: newName, status: status)
            draft.extras = CustomFieldDef.extras(from: { try? entry.value(String.self, forProperty: $0) }, fields: customFields)
            accepted.append(draft)
        }
        return accepted
    }

    static func filterDuplicates(
        _ drafts: [Draft],
        existingTasks: [LogTask],
        projects: [Project] = []
    ) -> [Draft] {
        var accepted: [Draft] = []
        for draft in drafts {
            if isDuplicateTask(
                draft.task,
                projectID: draft.projectID,
                newProjectName: draft.newProjectName,
                projects: projects,
                existingTasks: existingTasks,
                draftsSoFar: accepted
            ) {
                continue
            }
            accepted.append(draft)
        }
        return accepted
    }

    static func isDuplicateTask(
        _ candidate: String,
        projectID: String? = nil,
        newProjectName: String? = nil,
        projects: [Project] = [],
        existingTasks: [LogTask],
        draftsSoFar: [Draft]
    ) -> Bool {
        let norm = normalizeTask(candidate)
        guard !norm.isEmpty else { return true }

        let candidateTokens = meaningfulTokens(for: norm)
        let candidateProjectName = projectID.flatMap { id in projects.first { $0.id == id }?.name } ?? newProjectName

        for existing in existingTasks {
            let existingNorm = normalizeTask(existing.task)
            if existingNorm == norm { return true }
            let existingProjectName = existing.projectName ?? projects.first { $0.id == existing.projectId }?.name
            let sameOrUnknownProject = projectsMatch(
                lhsID: projectID,
                lhsName: candidateProjectName,
                rhsID: existing.projectId,
                rhsName: existingProjectName
            )
            if sameOrUnknownProject && areTasksSimilar(candidateTokens, meaningfulTokens(for: existingNorm)) {
                return true
            }
        }

        for draft in draftsSoFar {
            let draftNorm = normalizeTask(draft.task)
            if draftNorm == norm { return true }
            let draftProjectName = draft.projectID.flatMap { id in projects.first { $0.id == id }?.name } ?? draft.newProjectName
            let sameOrUnknownProject = projectsMatch(
                lhsID: projectID,
                lhsName: candidateProjectName,
                rhsID: draft.projectID,
                rhsName: draftProjectName
            )
            if sameOrUnknownProject && areTasksSimilar(candidateTokens, meaningfulTokens(for: draftNorm)) {
                return true
            }
        }

        return false
    }

    private static func projectsMatch(
        lhsID: String?,
        lhsName: String?,
        rhsID: String?,
        rhsName: String?
    ) -> Bool {
        if let l = lhsID, let r = rhsID { return l == r }
        if let l = lhsName?.trimmingCharacters(in: .whitespacesAndNewlines), !l.isEmpty,
           let r = rhsName?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty {
            return l.caseInsensitiveCompare(r) == .orderedSame
        }
        return lhsID == nil || rhsID == nil
    }

    private static func areTasksSimilar(_ a: Set<String>, _ b: Set<String>) -> Bool {
        let minCount = min(a.count, b.count)
        guard minCount >= 2 else { return false }
        if a == b { return true }
        guard minCount >= 3 else { return false }

        let intersection = a.intersection(b).count
        guard intersection > 0 else { return false }
        let union = a.union(b).count
        let jaccard = Double(intersection) / Double(union)
        let containment = Double(intersection) / Double(minCount)
        return jaccard >= 0.6 || (containment >= 0.85 && jaccard >= 0.45)
    }

    private static let stopWords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "by", "for", "from",
        "in", "into", "is", "it", "of", "on", "or", "that", "the", "this",
        "to", "was", "were", "with"
    ]

    private static func meaningfulTokens(for normalizedText: String) -> Set<String> {
        let raw = normalizedText.split(separator: " ").map(String.init)
        let filtered = raw.compactMap { word -> String? in
            guard !stopWords.contains(word) else { return nil }
            return normalizeToken(word)
        }
        return Set(filtered)
    }

    private static func normalizeToken(_ token: String) -> String {
        if token.count > 5, token.hasSuffix("ing") {
            return String(token.dropLast(3))
        }
        if token.count > 4, token.hasSuffix("ied") {
            return String(token.dropLast(3)) + "y"
        }
        if token.count > 4, token.hasSuffix("ed") {
            return String(token.dropLast(2))
        }
        if token.count > 4, token.hasSuffix("es") {
            return String(token.dropLast(2))
        }
        if token.count > 3, token.hasSuffix("s"), !token.hasSuffix("ss") {
            return String(token.dropLast(1))
        }
        return token
    }

    private static func normalizeTask(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Reads the task note from Apple Notes and remembers which lines were already sent.
enum NotesImporter {
    struct Result {
        var text: String
        var lines: [String]
    }

    enum Failure: LocalizedError {
        case noName, notFound, script(String)
        var errorDescription: String? {
            switch self {
            case .noName: "Set the note name in Settings"
            case .notFound: "Note not found"
            case .script(let m): m
            }
        }
    }

    private static let sentKey = "sentNoteLines"

    /// Returns the note's lines that haven't been sent before.
    @MainActor
    static func unsentLines(noteNamed name: String) throws -> Result {
        guard !name.isEmpty else { throw Failure.noName }
        let escaped = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
            tell application "Notes"
                set matches to notes whose name is "\(escaped)"
                if (count of matches) is 0 then return "__NOT_FOUND__"
                return plaintext of item 1 of matches
            end tell
            """
        var error: NSDictionary?
        guard let output = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue else {
            throw Failure.script((error?[NSAppleScript.errorMessage] as? String) ?? "Couldn't read Notes")
        }
        if output == "__NOT_FOUND__" { throw Failure.notFound }

        let sent = Set(UserDefaults.standard.stringArray(forKey: sentKey) ?? [])
        var lines = output.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if let first = lines.first, first == name { lines.removeFirst() } // plaintext starts with the title
        lines = lines.filter { !sent.contains(normalize($0)) }
        return Result(text: lines.joined(separator: "\n"), lines: lines)
    }

    static func markSent(_ lines: [String]) {
        var sent = UserDefaults.standard.stringArray(forKey: sentKey) ?? []
        sent.append(contentsOf: lines.map(normalize))
        UserDefaults.standard.set(Array(Set(sent)), forKey: sentKey)
    }

    private static func normalize(_ line: String) -> String {
        line.trimmingCharacters(in: CharacterSet(charactersIn: "-•*◦▪☐☑✓✔ \t"))
            .lowercased()
    }
}
