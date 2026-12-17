# Session sources

`Services/SessionCollector.swift` reads local coding-agent history for the selected day so the digest can turn it into task drafts. All sources are opened **read-only**; nothing is written to another tool's data. Missing files are skipped silently.

## Summary

| Source | Location | Format | Session ID | Prompt source | Outcome snippet |
|---|---|---|---|---|---|
| T3 Code | `~/.t3/userdata/statev2.sqlite` | SQLite | `t3:<thread_id>` | user messages (newest window, ≤8, ≤240 chars) | cleaned assistant reply (≤220 chars) |
| Claude Code | `~/.claude/history.jsonl` + `~/.claude/projects/*/*.jsonl` | JSONL | `claude:<session_id>` | user messages from history and project transcripts (≤6, ≤240 chars) | last assistant text (≤220 chars) |
| OpenCode | `~/.local/share/opencode/opencode.db` | SQLite | `opencode:<id>` | user-message `summary.title` values (≤6, ≤240 chars) | `Changed N files (+a/-d)` when file stats exist |
| Antigravity | `~/.gemini/antigravity*/conversation_summaries.db` | SQLite | `ag:<conversation_id>` | none | conversation `preview` (≤220 chars) |

Collection happens in `SessionCollector.collect(for:watermarks:)` on a detached user-initiated task. Results from all sources are merged, deduplicated, and sorted newest-activity first.

## Collection window

For a target day, `start = Calendar.current.startOfDay(for: day)` and `end = start + 1 day`.

A session is picked up when it was created **or** last updated inside that window (each collector implements this slightly differently, noted below). When pull-time watermarks are supplied (see [Watermarks](#watermarks)), per-session message/activity queries start at `max(start, watermark)` so only new activity is sent to the LLM.

## T3 Code

**Database:** `~/.t3/userdata/statev2.sqlite`

Threads query:

```sql
SELECT t.thread_id, t.title, COALESCE(p.title, ''), COALESCE(p.workspace_root, ''), t.updated_at
FROM orchestration_v2_projection_threads t
LEFT JOIN projection_projects p ON p.project_id = t.project_id
WHERE t.deleted_at IS NULL
  AND COALESCE(json_extract(t.payload_json, '$.lineage.relationshipToParent'), '') != 'subagent'
  AND ((t.updated_at >= ? AND t.updated_at < ?) OR (t.created_at >= ? AND t.created_at < ?))
ORDER BY t.updated_at DESC
LIMIT 40;
```

- Timestamps are ISO-8601 with fractional seconds (a no-fraction formatter is tried as fallback).
- **Prompts** come from `orchestration_v2_projection_messages`: `role = 'user'`, `streaming = 0`, `COALESCE(json_extract(payload_json, '$.createdBy'), 'user') = 'user'`, `created_at` in the message window, ascending, `LIMIT 8`; each is cleaned by `cleanUserText` and truncated to 240 characters. The digest prompt includes at most the first 6 prompts of any session.
- **Outcome** is the most useful assistant reply: `role = 'assistant'`, `streaming = 0`, within the window, newest first, `LIMIT 6`. Markdown links are reduced to their label, backticks removed, whitespace collapsed, result capped at 220 characters. Cleanup-style replies (`removed all`, `deleted worktree`, `deleted branch`, `cleaned up`, `removed temporary`) are skipped in favor of a substantive reply.
- Sessions with neither a prompt nor an outcome are dropped.
- `workspace_root` is normalized (see below); project name prefers `p.title` unless empty or `No project`, otherwise the folder's last path component, otherwise `No Project`.
- Title falls back to the first prompt or `T3 Code session`.

Standalone Antigravity CLI/IDE sessions are collected by the Antigravity collector; Antigravity ACP threads that run inside T3 Code are covered here.

## Claude Code

**History file:** `~/.claude/history.jsonl`

- Each JSON line with a `timestamp` (seconds or milliseconds, detected by magnitude) inside the day contributes `sessionId`, `project`, and `display` (prompt text).
- Empty prompts and trivial slash commands (`/new`, `/resume`, `/clear`, `/compact`, `/exit`, `/quit`, `/help`, `/status`) are ignored.
- Prompts are added only if after the session watermark, capped at 6 per session (deduplicated, ≤240 chars).

**Transcripts:** `~/.claude/projects/*/*.jsonl`

- Scans files modified on or after `start`.
- From each line: `cwd`, `customTitle`, `type`, `timestamp` (ISO-8601), and `message.content` (string or array of `{type: "text", text}` blocks).
- Skips lines with `isSidechain: true` or `isMeta: true` and timestamps outside the day.
- `type == "user"` prompts feed the prompt list (fallback list of 2 kept even if already watermarked, so a session that is still in progress keeps a title). `type == "assistant"` text becomes the outcome.
- Session ID is the file's base name; both sources merge under `claude:<sessionID>`.
- Title prefers `customTitle`, then the first prompt, then `Claude Code session`; display title is capped at 80 characters.
- Sessions with no prompts are dropped unless they are unchanged since the watermark (so they still show up as already digested).

## OpenCode

**Database:** `~/.local/share/opencode/opencode.db`

```sql
SELECT id, title, directory, time_updated,
       COALESCE(summary_files, 0), COALESCE(summary_additions, 0), COALESCE(summary_deletions, 0)
FROM session
WHERE parent_id IS NULL
  AND time_archived IS NULL
  AND ((time_updated >= ? AND time_updated < ?) OR (time_created >= ? AND time_created < ?))
ORDER BY time_updated DESC
LIMIT 40;
```

- Epoch-millisecond bounds; timestamps stored as milliseconds.
- **Prompts:** from the `message` table (`session_id`, `time_created` in window, ascending `LIMIT 20`), parsing the `data` JSON and keeping `role == "user"` rows; it collects `summary.title` when present, up to 6 (≤240 chars).
- **Outcome:** `Changed N files (+a/-d)` when `summary_files > 0`.
- ID `opencode:<id>`; title falls back to the first prompt or `OpenCode session`; folder comes from `session.directory`.

## Antigravity (standalone)

**Databases** (first existing are all scanned):

- `~/.gemini/antigravity-cli/conversation_summaries.db`
- `~/.gemini/antigravity/conversation_summaries.db`
- `~/.gemini/antigravity-ide/conversation_summaries.db`

```sql
SELECT conversation_id, title, preview, workspace_uris, last_modified_time
FROM conversation_summaries
WHERE COALESCE(parent_conversation_id, '') = ''
  AND last_modified_time >= ? AND last_modified_time < ?
ORDER BY last_modified_time DESC
LIMIT 40;
```

- ISO-8601 window bounds; rows with timestamps starting `0001-` are skipped.
- `workspace_uris` is parsed as a JSON string array; the first URL's path becomes the workspace.
- No prompt text is collected; the `preview` is used as the outcome snippet (≤220 chars).
- ID `ag:<conversation_id>`.

## Normalization and grouping

- **`normalizeFolderPath`** — trims, expands `~/`, standardizes the URL path. Returns `nil` (unassigned) for `/`, the home directory, `/tmp`, `/private/tmp`, and anything under `~/.t3/scratch` or `~/.t3/userdata/scratch`.
- **`resolveProjectName`** — uses the tool's explicit project title unless empty or `No project`, otherwise the last path component of the workspace folder, otherwise `No Project`.
- **`WorkSession.folderKey`** — `workspacePath ?? "__NO_PROJECT__"`. The digest groups sessions by this key, so all sessions from the same folder are processed together, and unassigned sessions are handled one at a time at the end.
- **Deduplication across sources** — T3 Code is primary. A session from Claude Code, OpenCode, or Antigravity is dropped if it has the same case-insensitive trimmed title as an existing session, or the same normalized workspace path and identical first prompt.

## Cleaning user prompts

`cleanUserText` strips wrapper markup before truncation:

- content between `<user_request>` and `</user_request>`, or after `User message:\n`
- all `<system-reminder>…</system-reminder>` blocks
- `[Request interrupted by user…]` markers
- lines starting with `<command-name>` or `<local-command`
- collapses whitespace runs to single spaces

## Watermarks

`DigestWatermarkStore` stores `[yyyy-MM-dd: [sessionID: lastActivityUnixTimestamp]]` under the UserDefaults key `digestSessionWatermarks` (preferences domain `Bundle.main.bundleIdentifier`, `app.dailylog.mac` by default), pruning to the 14 most recent day keys.

- `watermarks(for:)` returns the map for the day; `pullDigest(forceAll: true)` passes `[:]` instead (used by **Re-digest All**).
- A collected session is marked `alreadyDigested = true` and `include = false` when its `lastActivity` is at or before the watermark (+1 s tolerance).
- Collectors that can query incrementally (T3 Code, Claude Code transcripts, OpenCode) start their message window at the watermark; when new prompts appear after the watermark, sessions are marked `isContinuation = true` so the digest focuses on follow-up work. T3 Code, Claude Code, and OpenCode sessions with no new user prompts after their watermark stay marked `alreadyDigested = true` / `include = false`.
- After a successful send, `AppStore.markDigestSent` records the `max` watermark for included sessions and clears the pending digest.
- `DigestWatermarkStore.clear(for:)` removes a day's watermarks; in the UI, use **Reset Today's Watermarks** in Settings → Digest (or clear `defaults delete app.dailylog.mac digestSessionWatermarks` / use **Re-digest All**).

Watermarks do not replace task-level deduplication: `Organizer.digest` and `Organizer.filterDuplicates` compare candidate tasks against today's existing tasks (`existingTasks`) and earlier drafts (`draftsSoFar`), dropping exact normalized matches as well as same-project meaningful-token paraphrases.

## Adding a new source

1. Add a case to `SessionSource` in `Models/WorkSession.swift` (raw value is the display name).
2. Write `collect<Name>(start:end:watermarks:) -> [WorkSession]` in `Services/SessionCollector.swift`. Use `openReadOnly`, `prepare`, `bindText`, `colText`; reuse `normalizeFolderPath` and `resolveProjectName`; set `lastActivity`, `prompts`, `outcomeSnippet`, and the watermark / `isContinuation` fields consistently.
3. Call it from `collect` and pass it in the secondary list to `deduplicate` (or as primary if it should win over T3 Code).
4. Update the summary table here and the feature list in the README.
5. Build and verify against a real local database (`./build.sh`, run the app, open the digest view with **Sessions** toggled).
