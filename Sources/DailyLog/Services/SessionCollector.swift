import Foundation
import SQLite3

/// Remembers the latest session activity timestamp already sent to Daily Log per day (`yyyy-MM-dd`).
enum DigestWatermarkStore {
    private static let key = "digestSessionWatermarks"

    static func watermarks(for dayString: String) -> [String: Date] {
        guard let all = UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Double]],
              let dayMap = all[dayString] else { return [:] }
        return dayMap.mapValues { Date(timeIntervalSince1970: $0) }
    }

    static func markSent(_ sessions: [WorkSession], for dayString: String) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Double]]) ?? [:]
        var dayMap = all[dayString] ?? [:]
        for s in sessions where s.include {
            let ts = s.lastActivity.timeIntervalSince1970
            dayMap[s.id] = max(dayMap[s.id] ?? 0, ts)
        }
        all[dayString] = dayMap
        // Prune older days beyond the most recent 14 keys.
        if all.count > 14 {
            for oldKey in all.keys.sorted().dropLast(14) { all.removeValue(forKey: oldKey) }
        }
        UserDefaults.standard.set(all, forKey: key)
    }

    static func clear(for dayString: String) {
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Double]]) ?? [:]
        all.removeValue(forKey: dayString)
        UserDefaults.standard.set(all, forKey: key)
    }
}

/// Reads read-only daily coding session logs from T3 Code, Claude Code, OpenCode, and Antigravity.
enum SessionCollector {
    static func collect(for day: Date, watermarks: [String: Date] = [:]) async -> [WorkSession] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start)!

        return await Task.detached(priority: .userInitiated) {
            let t3 = collectT3Code(start: start, end: end, watermarks: watermarks)
            let claude = collectClaudeCode(start: start, end: end, watermarks: watermarks)
            let opencode = collectOpenCode(start: start, end: end, watermarks: watermarks)
            let antigravity = collectAntigravity(start: start, end: end, watermarks: watermarks)

            let combined = deduplicate(primary: t3, secondary: claude + opencode + antigravity)
            return combined.sorted { $0.lastActivity > $1.lastActivity }
        }.value
    }

    // MARK: - T3 Code

    private static func collectT3Code(start: Date, end: Date, watermarks: [String: Date]) -> [WorkSession] {
        let path = NSHomeDirectory() + "/.t3/userdata/statev2.sqlite"
        guard let db = openReadOnly(path) else { return [] }
        defer { sqlite3_close(db) }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFrac = ISO8601DateFormatter()
        isoNoFrac.formatOptions = [.withInternetDateTime]

        let startISO = iso.string(from: start)
        let endISO = iso.string(from: end)

        let sql = """
            SELECT t.thread_id, t.title, COALESCE(p.title, ''), COALESCE(p.workspace_root, ''), t.updated_at
            FROM orchestration_v2_projection_threads t
            LEFT JOIN projection_projects p ON p.project_id = t.project_id
            WHERE t.deleted_at IS NULL
              AND COALESCE(json_extract(t.payload_json, '$.lineage.relationshipToParent'), '') != 'subagent'
              AND ((t.updated_at >= ? AND t.updated_at < ?) OR (t.created_at >= ? AND t.created_at < ?))
            ORDER BY t.updated_at DESC
            LIMIT 40;
            """

        guard let stmt = prepare(db, sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, startISO)
        bindText(stmt, 2, endISO)
        bindText(stmt, 3, startISO)
        bindText(stmt, 4, endISO)

        var sessions: [WorkSession] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let threadID = colText(stmt, 0)
            let sessionID = "t3:\(threadID)"
            let title = colText(stmt, 1)
            let projTitle = colText(stmt, 2)
            let rawWorkspace = colText(stmt, 3)
            let updatedStr = colText(stmt, 4)

            let updated = iso.date(from: updatedStr) ?? isoNoFrac.date(from: updatedStr) ?? start
            let watermark = watermarks[sessionID]
            let unchanged = watermark.map { updated.timeIntervalSince($0) <= 1.0 } ?? false
            let msgStartISO = watermark.map { iso.string(from: max(start, $0)) } ?? startISO

            let (prompts, outcome) = t3Messages(db: db, threadID: threadID, startISO: msgStartISO, endISO: endISO)
            guard !prompts.isEmpty || outcome != nil else { continue }
            let effectivelyDigested = unchanged || (watermark != nil && prompts.isEmpty)

            let workspace = normalizeFolderPath(rawWorkspace)
            let projectName = resolveProjectName(explicit: projTitle, normalizedPath: workspace)
            sessions.append(WorkSession(
                id: sessionID,
                source: .t3Code,
                title: title.isEmpty ? (prompts.first ?? "T3 Code session") : title,
                projectName: projectName,
                workspacePath: workspace,
                lastActivity: updated,
                prompts: prompts,
                outcomeSnippet: outcome,
                alreadyDigested: effectivelyDigested,
                include: !effectivelyDigested,
                isContinuation: watermark != nil && !effectivelyDigested
            ))
        }
        return sessions
    }

    private static func t3Messages(db: OpaquePointer, threadID: String, startISO: String, endISO: String) -> ([String], String?) {
        let userSQL = """
            SELECT COALESCE(json_extract(payload_json, '$.text'), '')
            FROM orchestration_v2_projection_messages
            WHERE thread_id = ?
              AND role = 'user'
              AND streaming = 0
              AND COALESCE(json_extract(payload_json, '$.createdBy'), 'user') = 'user'
              AND created_at >= ? AND created_at < ?
            ORDER BY created_at ASC
            LIMIT 8;
            """
        var prompts: [String] = []
        if let stmt = prepare(db, userSQL) {
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, threadID)
            bindText(stmt, 2, startISO)
            bindText(stmt, 3, endISO)
            while sqlite3_step(stmt) == SQLITE_ROW {
                let cleaned = cleanUserText(colText(stmt, 0))
                if !cleaned.isEmpty { prompts.append(String(cleaned.prefix(240))) }
            }
        }

        let assistantSQL = """
            SELECT COALESCE(json_extract(payload_json, '$.text'), '')
            FROM orchestration_v2_projection_messages
            WHERE thread_id = ?
              AND role = 'assistant'
              AND streaming = 0
              AND created_at >= ? AND created_at < ?
            ORDER BY created_at DESC
            LIMIT 6;
            """
        var outcome: String?
        if let stmt = prepare(db, assistantSQL) {
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, threadID)
            bindText(stmt, 2, startISO)
            bindText(stmt, 3, endISO)
            while sqlite3_step(stmt) == SQLITE_ROW {
                let text = colText(stmt, 0).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let snippet = cleanOutcomeSnippet(text)
                guard !snippet.isEmpty else { continue }
                if outcome == nil || (!isCleanupReply(snippet) && isCleanupReply(outcome ?? "")) {
                    outcome = snippet
                    if !isCleanupReply(snippet) { break }
                }
            }
        }
        return (prompts, outcome)
    }

    private static func isCleanupReply(_ text: String) -> Bool {
        let lower = text.lowercased()
        let cleanupPrefixes = ["removed all", "deleted worktree", "deleted branch", "cleaned up", "removed temporary"]
        return cleanupPrefixes.contains { lower.hasPrefix($0) }
    }

    private static func cleanOutcomeSnippet(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^)]+\\)", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count > 220 else { return s }
        let prefix = s.prefix(220)
        if let lastSpace = prefix.lastIndex(of: " ") {
            s = String(prefix[..<lastSpace])
        } else {
            s = String(prefix)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Claude Code

    private static func collectClaudeCode(start: Date, end: Date, watermarks: [String: Date]) -> [WorkSession] {
        var bySession: [String: (project: String, prompts: [String], outcome: String?, last: Date, title: String?)] = [:]

        let startMs = start.timeIntervalSince1970 * 1000
        let endMs = end.timeIntervalSince1970 * 1000

        // 1. Read ~/.claude/history.jsonl
        let historyPath = NSHomeDirectory() + "/.claude/history.jsonl"
        if let data = FileManager.default.contents(atPath: historyPath),
           let content = String(data: data, encoding: .utf8) {
            for line in content.split(separator: "\n", omittingEmptySubsequences: true) {
                guard let lineData = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                      let rawTS = obj["timestamp"] as? Double else { continue }
                let tsMs = rawTS > 1e12 ? rawTS : rawTS * 1000
                guard tsMs >= startMs, tsMs < endMs else { continue }

                let sessionID = (obj["sessionId"] as? String) ?? UUID().uuidString
                let project = (obj["project"] as? String) ?? ""
                let prompt = cleanUserText((obj["display"] as? String) ?? "")
                guard !prompt.isEmpty, !isTrivialSlashCommand(prompt) else { continue }

                let date = Date(timeIntervalSince1970: tsMs / 1000)
                var entry = bySession[sessionID] ?? (project: project, prompts: [], outcome: nil, last: date, title: nil)
                if entry.project.isEmpty && !project.isEmpty { entry.project = project }
                let watermark = watermarks["claude:\(sessionID)"]
                let isAfterWatermark = watermark.map { date.timeIntervalSince($0) > 1.0 } ?? true
                if isAfterWatermark, entry.prompts.count < 6, !entry.prompts.contains(prompt) {
                    entry.prompts.append(String(prompt.prefix(240)))
                }
                if date > entry.last { entry.last = date }
                bySession[sessionID] = entry
            }
        }

        // 2. Also scan ~/.claude/projects/*/*.jsonl modified on or after `start` (captures non-REPL / IDE sessions)
        let projectsRoot = URL(fileURLWithPath: NSHomeDirectory() + "/.claude/projects", isDirectory: true)
        let fm = FileManager.default
        if let projectDirs = try? fm.contentsOfDirectory(at: projectsRoot, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoNoFrac = ISO8601DateFormatter()
            isoNoFrac.formatOptions = [.withInternetDateTime]

            for dir in projectDirs {
                guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles) else { continue }
                for file in files where file.pathExtension == "jsonl" {
                    let vals = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                    if let mtime = vals?.contentModificationDate, mtime < start { continue }

                    guard let data = try? Data(contentsOf: file),
                          let text = String(data: data, encoding: .utf8) else { continue }

                    let sessionID = file.deletingPathExtension().lastPathComponent
                    let watermark = watermarks["claude:\(sessionID)"]
                    var cwd = ""
                    var customTitle: String?
                    var prompts: [String] = []
                    var fallbackPrompts: [String] = []
                    var outcome: String?
                    var lastDate: Date?

                    for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
                        guard let ld = line.data(using: .utf8),
                              let obj = try? JSONSerialization.jsonObject(with: ld) as? [String: Any] else { continue }

                        if let c = obj["cwd"] as? String, !c.isEmpty { cwd = c }
                        if let t = obj["customTitle"] as? String, !t.isEmpty { customTitle = t }

                        guard (obj["isSidechain"] as? Bool) != true,
                              (obj["isMeta"] as? Bool) != true,
                              let tsStr = obj["timestamp"] as? String,
                              let ts = iso.date(from: tsStr) ?? isoNoFrac.date(from: tsStr),
                              ts >= start, ts < end else { continue }

                        lastDate = max(lastDate ?? ts, ts)
                        let isAfterWatermark = watermark.map { ts.timeIntervalSince($0) > 1.0 } ?? true
                        let type = obj["type"] as? String
                        let message = obj["message"] as? [String: Any]
                        let contentText = extractClaudeText(message?["content"])

                        if type == "user" {
                            let cleaned = cleanUserText(contentText)
                            if !cleaned.isEmpty, !isTrivialSlashCommand(cleaned) {
                                if fallbackPrompts.count < 2 { fallbackPrompts.append(String(cleaned.prefix(240))) }
                                if isAfterWatermark, prompts.count < 6 {
                                    prompts.append(String(cleaned.prefix(240)))
                                }
                            }
                        } else if type == "assistant", !contentText.isEmpty, isAfterWatermark {
                            outcome = String(contentText.prefix(220))
                        }
                    }

                    guard let last = lastDate, (!prompts.isEmpty || !fallbackPrompts.isEmpty) else { continue }
                    var entry = bySession[sessionID] ?? (project: cwd, prompts: [], outcome: nil, last: last, title: customTitle)
                    if entry.project.isEmpty && !cwd.isEmpty { entry.project = cwd }
                    if entry.title == nil { entry.title = customTitle ?? fallbackPrompts.first }
                    if entry.outcome == nil { entry.outcome = outcome }
                    for p in prompts where entry.prompts.count < 6 && !entry.prompts.contains(p) {
                        entry.prompts.append(p)
                    }
                    if last > entry.last { entry.last = last }
                    bySession[sessionID] = entry
                }
            }
        }

        return bySession.compactMap { sessionID, info in
            let fullID = "claude:\(sessionID)"
            let watermark = watermarks[fullID]
            let unchanged = watermark.map { info.last.timeIntervalSince($0) <= 1.0 } ?? false
            let effectivelyDigested = unchanged || (watermark != nil && info.prompts.isEmpty)
            guard !info.prompts.isEmpty || unchanged else { return nil }
            let workspace = normalizeFolderPath(info.project)
            let projectName = resolveProjectName(explicit: "", normalizedPath: workspace)
            let title = info.title ?? info.prompts.first ?? "Claude Code session"
            return WorkSession(
                id: fullID,
                source: .claudeCode,
                title: String(title.prefix(80)),
                projectName: projectName,
                workspacePath: workspace,
                lastActivity: info.last,
                prompts: info.prompts,
                outcomeSnippet: info.outcome,
                alreadyDigested: effectivelyDigested,
                include: !effectivelyDigested,
                isContinuation: watermark != nil && !effectivelyDigested
            )
        }
    }

    private static func extractClaudeText(_ raw: Any?) -> String {
        if let s = raw as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let arr = raw as? [[String: Any]] {
            let texts = arr.compactMap { item -> String? in
                guard (item["type"] as? String) == "text" else { return nil }
                return item["text"] as? String
            }
            return texts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    // MARK: - OpenCode

    private static func collectOpenCode(start: Date, end: Date, watermarks: [String: Date]) -> [WorkSession] {
        let path = NSHomeDirectory() + "/.local/share/opencode/opencode.db"
        guard let db = openReadOnly(path) else { return [] }
        defer { sqlite3_close(db) }

        let startMs = Int64(start.timeIntervalSince1970 * 1000)
        let endMs = Int64(end.timeIntervalSince1970 * 1000)

        let sql = """
            SELECT id, title, directory, time_updated,
                   COALESCE(summary_files, 0), COALESCE(summary_additions, 0), COALESCE(summary_deletions, 0)
            FROM session
            WHERE parent_id IS NULL
              AND time_archived IS NULL
              AND ((time_updated >= ? AND time_updated < ?) OR (time_created >= ? AND time_created < ?))
            ORDER BY time_updated DESC
            LIMIT 40;
            """
        guard let stmt = prepare(db, sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, startMs)
        sqlite3_bind_int64(stmt, 2, endMs)
        sqlite3_bind_int64(stmt, 3, startMs)
        sqlite3_bind_int64(stmt, 4, endMs)

        var sessions: [WorkSession] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = colText(stmt, 0)
            let fullID = "opencode:\(id)"
            let title = colText(stmt, 1)
            let directory = colText(stmt, 2)
            let updatedMs = sqlite3_column_int64(stmt, 3)
            let files = sqlite3_column_int(stmt, 4)
            let adds = sqlite3_column_int(stmt, 5)
            let dels = sqlite3_column_int(stmt, 6)

            let last = Date(timeIntervalSince1970: Double(updatedMs) / 1000)
            let watermark = watermarks[fullID]
            let unchanged = watermark.map { last.timeIntervalSince($0) <= 1.0 } ?? false
            let msgStartMs = watermark.map { max(startMs, Int64($0.timeIntervalSince1970 * 1000)) } ?? startMs

            let prompts = openCodePrompts(db: db, sessionID: id, startMs: msgStartMs, endMs: endMs)
            let effectivelyDigested = unchanged || (watermark != nil && prompts.isEmpty)
            let outcome = files > 0 ? "Changed \(files) files (+\(adds)/-\(dels))" : nil
            let workspace = normalizeFolderPath(directory)
            let projectName = resolveProjectName(explicit: "", normalizedPath: workspace)

            sessions.append(WorkSession(
                id: fullID,
                source: .openCode,
                title: title.isEmpty ? (prompts.first ?? "OpenCode session") : title,
                projectName: projectName,
                workspacePath: workspace,
                lastActivity: last,
                prompts: prompts,
                outcomeSnippet: outcome,
                alreadyDigested: effectivelyDigested,
                include: !effectivelyDigested,
                isContinuation: watermark != nil && !effectivelyDigested
            ))
        }
        return sessions
    }

    private static func openCodePrompts(db: OpaquePointer, sessionID: String, startMs: Int64, endMs: Int64) -> [String] {
        let sql = """
            SELECT data FROM message
            WHERE session_id = ? AND time_created >= ? AND time_created < ?
            ORDER BY time_created ASC
            LIMIT 20;
            """
        guard let stmt = prepare(db, sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, sessionID)
        sqlite3_bind_int64(stmt, 2, startMs)
        sqlite3_bind_int64(stmt, 3, endMs)

        var prompts: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let raw = colText(stmt, 0)
            guard let data = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (obj["role"] as? String) == "user" else { continue }
            if let summary = (obj["summary"] as? [String: Any])?["title"] as? String, !summary.isEmpty {
                prompts.append(String(summary.prefix(240)))
            }
            if prompts.count >= 6 { break }
        }
        return prompts
    }

    // MARK: - Antigravity (standalone CLI / IDE — ACP threads are already collected via T3 Code)

    private static func collectAntigravity(start: Date, end: Date, watermarks: [String: Date]) -> [WorkSession] {
        let dbPaths = [
            NSHomeDirectory() + "/.gemini/antigravity-cli/conversation_summaries.db",
            NSHomeDirectory() + "/.gemini/antigravity/conversation_summaries.db",
            NSHomeDirectory() + "/.gemini/antigravity-ide/conversation_summaries.db",
        ]

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoNoFrac = ISO8601DateFormatter()
        isoNoFrac.formatOptions = [.withInternetDateTime]

        let startUTC = iso.string(from: start)
        let endUTC = iso.string(from: end)

        var sessions: [WorkSession] = []
        for path in dbPaths where FileManager.default.fileExists(atPath: path) {
            guard let db = openReadOnly(path) else { continue }
            defer { sqlite3_close(db) }

            let sql = """
                SELECT conversation_id, title, preview, workspace_uris, last_modified_time
                FROM conversation_summaries
                WHERE COALESCE(parent_conversation_id, '') = ''
                  AND last_modified_time >= ? AND last_modified_time < ?
                ORDER BY last_modified_time DESC
                LIMIT 40;
                """
            guard let stmt = prepare(db, sql) else { continue }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, startUTC)
            bindText(stmt, 2, endUTC)

            while sqlite3_step(stmt) == SQLITE_ROW {
                let id = colText(stmt, 0)
                let fullID = "ag:\(id)"
                let title = colText(stmt, 1)
                let preview = colText(stmt, 2)
                let workspacesRaw = colText(stmt, 3)
                let modifiedStr = colText(stmt, 4)
                guard !modifiedStr.hasPrefix("0001-") else { continue }

                let modified = iso.date(from: modifiedStr) ?? isoNoFrac.date(from: modifiedStr) ?? start
                let watermark = watermarks[fullID]
                let unchanged = watermark.map { modified.timeIntervalSince($0) <= 1.0 } ?? false
                let workspace = normalizeFolderPath(firstWorkspacePath(from: workspacesRaw))
                let projectName = resolveProjectName(explicit: "", normalizedPath: workspace)

                sessions.append(WorkSession(
                    id: fullID,
                    source: .antigravity,
                    title: title.isEmpty ? "Antigravity session" : title,
                    projectName: projectName,
                    workspacePath: workspace,
                    lastActivity: modified,
                    prompts: [],
                    outcomeSnippet: preview.isEmpty ? nil : String(preview.prefix(220)),
                    alreadyDigested: unchanged,
                    include: !unchanged,
                    isContinuation: watermark != nil && !unchanged
                ))
            }
        }
        return sessions
    }

    // MARK: - Helpers

    private static func deduplicate(primary: [WorkSession], secondary: [WorkSession]) -> [WorkSession] {
        var result = primary
        for item in secondary {
            let normTitle = item.title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            let isDup = result.contains { existing in
                let existingTitle = existing.title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                if !normTitle.isEmpty && normTitle == existingTitle { return true }
                if let wp = item.workspacePath, let ewp = existing.workspacePath, wp == ewp,
                   let p1 = item.prompts.first, let p2 = existing.prompts.first, p1 == p2 {
                    return true
                }
                return false
            }
            if !isDup { result.append(item) }
        }
        return result
    }

    private static func normalizeFolderPath(_ raw: String?) -> String? {
        guard var p = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else { return nil }
        if p.hasPrefix("~/") { p = NSHomeDirectory() + String(p.dropFirst()) }
        let standardized = URL(fileURLWithPath: p).standardizedFileURL.path
        let home = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path
        let scratchA = home + "/.t3/scratch"
        let scratchB = home + "/.t3/userdata/scratch"
        if standardized == "/" || standardized == home || standardized == "/tmp" || standardized == "/private/tmp"
            || standardized.hasPrefix(scratchA) || standardized.hasPrefix(scratchB) {
            return nil
        }
        return standardized
    }

    private static func resolveProjectName(explicit: String, normalizedPath: String?) -> String {
        let trimmed = explicit.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed.caseInsensitiveCompare("No project") != .orderedSame {
            return trimmed
        }
        if let normalizedPath {
            let name = URL(fileURLWithPath: normalizedPath).lastPathComponent
            if !name.isEmpty, name != "/" { return name }
        }
        return "No Project"
    }

    private static func firstWorkspacePath(from rawJSON: String) -> String? {
        guard let data = rawJSON.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String],
              let first = arr.first else { return nil }
        return URL(string: first)?.path ?? first
    }

    private static func cleanUserText(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = text.range(of: "<user_request>"), let end = text.range(of: "</user_request>") {
            text = String(text[start.upperBound..<end.lowerBound])
        }
        if let start = text.range(of: "User message:\n") {
            text = String(text[start.upperBound...])
        }
        text = text.replacingOccurrences(
            of: "<system-reminder>[\\s\\S]*?</system-reminder>",
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(of: "[Request interrupted by user for tool use]", with: "")
        text = text.replacingOccurrences(of: "[Request interrupted by user]", with: "")
        if text.hasPrefix("<command-name>") || text.hasPrefix("<local-command") {
            return ""
        }
        return text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isTrivialSlashCommand(_ prompt: String) -> Bool {
        let lower = prompt.lowercased()
        return ["/new", "/resume", "/clear", "/compact", "/exit", "/quit", "/help", "/status"].contains(lower)
    }

    // MARK: - SQLite helpers

    private static func openReadOnly(_ path: String) -> OpaquePointer? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        guard rc == SQLITE_OK else {
            if let db { sqlite3_close(db) }
            return nil
        }
        sqlite3_busy_timeout(db, 1000)
        return db
    }

    private static func prepare(_ db: OpaquePointer, _ sql: String) -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        return stmt
    }

    private static func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String) {
        let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
    }

    private static func colText(_ stmt: OpaquePointer, _ col: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, col) else { return "" }
        return String(cString: c)
    }
}
