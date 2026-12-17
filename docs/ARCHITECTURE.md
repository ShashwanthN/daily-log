# Architecture

Daily Log is a single-process, native SwiftUI macOS app (Swift 5 language mode, deployment target macOS 26, no third-party dependencies). It is a menu bar-only app (`LSUIElement = true`). Tasks are delivered to a pluggable **destination** on the active profile: the original Daily Log REST API, a user-defined HTTP webhook, or local Markdown/JSONL files.

## Component map

| Layer | File | Responsibility |
|---|---|---|
| App | `App/DailyLogApp.swift` | `@main` scene: `MenuBarExtra` (window style) hosting `MenuContent`, plus the suppressed-at-launch `setup` (`ConnectionSetupView`) and `settings` (`SettingsView`) `Window`s. Menu bar icon reflects session state (`exclamationmark.circle`), `Experiment` profile (`flask`/`flask.fill`), or standard profile (`cup.and.saucer`/`cup.and.saucer.fill`) and whether anything is logged today. |
| App | `App/Intents.swift` | `AddTaskIntent` App Intent + `DailyLogShortcuts` phrases for Shortcuts/Spotlight. Writes through `AppStore.addTask`; resolves a project from the parameter, `lastProject`, or creates `General` only when the destination has `createProjects` (otherwise fails with "Choose a project"). |
| Models | `Models/LogModels.swift` | API DTOs (`User`, `Project`, `LogTask`, `NewTask`), `FlexBool` (accepts `0/1` or bool), `TaskStatus` with the website's color palette, `DayFormat` date formatters, `Color(hex:)`. `NewTask` has `extras` and `projectName` but its `CodingKeys` encode only the Daily Log API fields. |
| Models | `Models/Draft.swift` | `Draft` — a proposed task entry awaiting review, including `extras` for custom fields. `ProjectContext` — compact per-project summary (today's status counts + up to four recent task snippets) used in digest prompts. |
| Models | `Models/WorkSession.swift` | `SessionSource` enum and `WorkSession` — one collected coding-agent conversation; `folderKey` is `workspacePath ?? "__NO_PROJECT__"`. |
| Models | `Models/Destination.swift` | `DestinationKind` (`.standardAPI`, `.webhook`, `.localFile`), `StatusMapping`, `CustomFieldDef`, `WebhookReadConfig`, `WebhookConfig` (default JSON body template), `LocalFileFormat`, `LocalFileConfig`. |
| Models | `Models/CustomFields.swift` | `CustomFieldDef` sanitising (max 3, reserved keys, options/default limits), value normalisation, schema choice list (with `none` sentinel), prompt lines, and extraction of `extras`. |
| Models | `Models/CapabilityGating.swift` | `TaskActionAvailability` (edit/toggle/rename/delete/pin/create-project from capabilities), `DraftSendGate` (missing project / new-project blocking), `IdentityLabel` (user name only when destination has `.identity`, otherwise profile name). |
| Models | `Models/DestinationFormLogic.swift` | Pure form helpers: suggested local folder (`~/Documents/Daily Log`), tilde/filename normalisation/preview, webhook/status-mapping/custom-field normalisation, validation messages, credential checks, and test-state fingerprint. |
| Models | `Models/ProfileExchange.swift` | Portable profile sharing core: `ProfileBundle` (format `dailylog.profile`, version 1), `SharedProfile`/`SharedAuth`/`SharedHeader`, `ProfileExchange.export`/`encode`/`suggestedFileName`/`preview`, `ProfileExchangeError`, `ImportPreview`/`ImportedProfile`, header-name sensitivity heuristic, validation limits. Credential-free and side-effect-free (no Keychain/UserDefaults/network). |
| Models | `Models/ProfileImportSummary.swift` | Display-only summary of an `ImportedProfile`: destination kind, host/folder destination line (no URL query strings or user info), auth display name, header names, custom-field labels, status-mapping summary, warnings, blanked headers, and follow-up hint text. |
| Models | `Models/ServerConfig.swift` | `ServerProfile` (`name`, `baseURL`, `apiPrefix` default `/api`, optional `webURL`, `authMode`, `customHeaders`, `environmentKind` `.standard`/`.experiment`, `destinationKind`, `webhook`, `localFile`, `statusMapping`, `customFields`), `AuthMode` (`.bearer`, `.apiKey(header:prefix:)`, `.cookie(name:sendOrigin:)`, `.none`), tolerant decoding (older profiles default to `.standardAPI`), non-secret profile persistence and active-profile selection. |
| Services | `Services/APIClient.swift` | `APIClient` — URLSession calls to the Daily Log API (`baseURL` + `apiPrefix`), applies `AuthMode` and `customHeaders`, snake_case coding, `APIError` mapping. `APIClient.applyAuth` and `APIClient.httpError` are also reused by `WebhookDestination`. |
| Services | `Services/AppStore.swift` | `AppStore.shared` — `@MainActor @Observable` source of truth for profiles, active credential, session, projects, tasks, destination selection, capabilities, draft send, digest orchestration state, reminders, EOD digest, launch-at-login, settings persistence. |
| Services | `Services/Destinations/TaskDestination.swift` | `TaskDestination` protocol, `DestinationCapabilities` option set, `ConnectionInfo`, `DestinationError`, `DestinationFactory`, and `StandardAPIDestination` (the original REST API with status mapping). |
| Services | `Services/Destinations/LocalLedger.swift` | `LocalLedger` actor — per-profile JSON record of tasks and projects under `Application Support/<bundle id>/ledger/<profile UUID>.json`, shared per (profile, directory) via `LocalLedger.shared`, used by write-only webhooks and Local files; rolls back in-memory mutations when a save fails and moves undecodable files aside as `<profile UUID>.corrupt-<timestamp>.json`. |
| Services | `Services/Destinations/WebhookDestination.swift` | `WebhookDestination` — template-driven task delivery, optional read-endpoint parsing, ledger for write-only tasks/projects, config validation and explicit test payload; ephemeral `WebhookSession` with cross-origin redirect refusal. |
| Services | `Services/Destinations/TemplateRenderer.swift` | `{{token}}` scanning/expansion for webhook URLs and bodies, content-type-aware encoding (JSON string literal, form percent-encoding, raw), validation messages and sample values. |
| Services | `Services/Destinations/LocalFileDestination.swift` | `LocalFileDestination` — ledger-backed task CRUD that rewrites one Markdown/JSONL file per day; `LocalFileRenderer` (file paths, Markdown, JSONL) and `LocalFileOwnership` (owned-file markers so foreign files are never overwritten). |
| Services | `Services/Organizer.swift` | On-device LLM via `FoundationModels`. `Organizer.organize` (notes/speech → drafts) and `Organizer.digest` (sessions → drafts per folder), both with optional custom fields in the generation schema and prompt. `NotesImporter` reads an Apple Note via `NSAppleScript` and remembers already-sent lines. |
| Services | `Services/SessionCollector.swift` | Read-only collection from T3 Code, Claude Code, OpenCode, Antigravity; folder normalization, project naming, deduplication; `DigestWatermarkStore`. |
| Services | `Services/SpeechRecorder.swift` | Recording (16 kHz mono 16-bit PCM WAV in temp) and on-device transcription with `SpeechAnalyzer` + `SpeechTranscriber`; locale resolution and asset installation. |
| Services | `Services/HotKeyCenter.swift` | Global Carbon hotkey (`RegisterEventHotKey`), shortcut model/display string, recorder key label translation, persisted registration. |
| Services | `Services/Keychain.swift` | Generic-password Keychain read/save/delete for profile credentials; service = `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default), account = `profile.<profileUUID>`. |
| Views | `Views/MenuContent.swift` | Popover-sized (`400 pt`) Gallery Checklist root: single-row header with day navigation, `EXPERIMENT` label, monochrome SF Symbol toolbar; lean setup prompt or inline re-auth when `needsSession`, flat `AddBar` (inline New Project gated by `canCreateProjects`), 1-line digest notice, hairline-ruled task list with capability-gated completion/edit/delete/pin controls, footer profile switcher, completion tally, profile-name fallback for destinations without identity, and conditional `Open Web` link. |
| Views | `Views/ConnectionSetupView.swift` | Dedicated `480 pt` `setup` window content: destination picker (Daily Log API / Custom webhook / Local files), **Import profile file…**, and matching sections (Profile/Server/Auth/Advanced, Webhook editor + auth + headers, or Local file editor), then Status Mapping and Custom Fields, **Test Connection**, **Save & Connect**. Importing loads the first imported profile into the form state (credential blank) for review before **Save & Connect**. |
| Views | `Views/VoiceCapturePanel.swift` | `VoiceCaptureController` (floating `440 pt` `NSPanel`, phases `recording → transcribing → editNotes → organizing → review`) and `VoiceCaptureView` with 28-bar hairline waveform, active-mic stop to editable transcript, mic/send actions in edit mode, and `⌘↩` logging; review rows show custom-field controls and send is gated by `DraftSendGate`. |
| Views | `Views/OrganizeView.swift` | Recessed notes editor with inline `AudioMeterBar` mic recording, **Import Notes**, organize send button, then flat draft review (with custom fields and `DraftSendGate`) and send. |
| Views | `Views/DigestView.swift` | Digest workflow: loading/status, typographic source summary and `Drafts (N)` / `Sessions (N)` toggle, folder-grouped hairline session checklist, draft review with custom fields, regenerate / re-digest all / send gated by capabilities. |
| Views | `Views/SettingsView.swift` | `520×580` 4-tab Settings window (**General**, **Connections**, **Voice & AI**, **Digest**): multi-profile tabs with destination badges (`WEBHOOK`, `LOCAL`), destination picker, per-destination editors, status mapping, custom fields, auth/custom headers, **Test Connection**, **Send test payload** for webhooks, profile **Export…** / **Export All…** / **Import…**, drag-and-drop `.dailylog`/`.json` import on Connections, import confirmation sheet and follow-up hint, hairline shortcut recorder, and watermark reset. |
| Views | `Views/Destinations/DestinationSupport.swift` | Shared destination UI: segmented `DestinationKindPicker`, `DestinationKindBadge`, field/caption helpers, inline menu, and native folder chooser (`NSOpenPanel`). |
| Views | `Views/Destinations/ProfileFilePanels.swift` | Native `NSSavePanel`/`NSOpenPanel` helpers for `.dailylog`/`.json` files (`UTType(filenameExtension: "dailylog", conformingTo: .json)` plus `.json`), size-checked reading (`ProfileExchange.maxFileBytes`), atomic export writes, and `NSAlert` error reporting. |
| Views | `Views/Destinations/ProfileImportSheet.swift` | Import confirmation sheet: trust notice, per-profile cards from `ProfileImportSummary` with include checkboxes, credential and blanked-header callouts, warnings, collapsed **Skipped (N)** reasons, **Cancel** / **Import N Profiles**. |
| Views | `Views/Destinations/*` | `WebhookEditor` (URL/method/content type/template, validation messages, token buttons, project list, optional read settings, **Send test payload**), `LocalFileEditor` (folder chooser/suggested folder, format, filename template, group by project, preview), `StatusMappingEditor`, `CustomFieldsEditor`. |
| Views | `Views/Components.swift` | `GalleryTheme` Light/Dark tokens, `HairlineDivider`, `EnvironmentLabel`, `StatusMenu`, `StatusChip` (plain colored text), `ProjectMenu`, `DraftRow` (with custom-field controls), `AudioMeterBar`. |

The Xcode target compiles every Swift file under `Sources/DailyLog` via a synchronized root group, so this folder layout is the entire module structure — there are no per-file entries in `project.pbxproj`. `DailyLogTests/` is the separate test target using Apple's built-in `Testing` framework.

## Runtime overview

```
        ┌──────────────────────────────── Daily Log.app ─────────────────────────────────┐
        │                                                                               │
Menu bar│  MenuContent ──► AddBar / TaskList / TaskRow (capability-gated controls)       │
        │        │                                                                      │
        │        ├──► DigestView ───────┐                                               │
        │        ├──► OrganizeView ─────┤                                               │
        │        └──► mic / hotkey ─► VoiceCapturePanel (NSPanel)                        │
        │                               │                                               │
        │                        AppStore.shared (@MainActor @Observable)                │
        │                          │        │            │                              │
        │          DestinationFactory         │            └──► UserDefaults / Keychain  │
        │          (active ServerProfile)     │                                               │
        │                          ▼          ▼                                         │
        │                   TaskDestination   Organizer (FoundationModels, on-device)    │
        │                    ├─ StandardAPIDestination ──► APIClient ──► Daily Log API   │
        │                    ├─ WebhookDestination ──► TemplateRenderer / URLSession     │
        │                    │        └──────────────┐                                  │
        │                    └─ LocalFileDestination ─┤                                  │
        │                                             ▼                                 │
        │                  LocalLedger (Application Support ledger) + day files        │
        │                                                                               │
        │          SessionCollector (read-only SQLite/JSONL) · SpeechRecorder ·         │
        │          HotKeyCenter (Carbon hotkey)                                         │
        └───────────────────────────────────────────────────────────────────────────────┘
```

## Destinations and profiles

`Models/Destination.swift` and `Models/ServerConfig.swift` define the destination layer:

- **`DestinationKind`** — `.standardAPI` ("Daily Log API"), `.webhook` ("Custom webhook"), or `.localFile` ("Local files"). `ServerProfile` gained `destinationKind`, `webhook: WebhookConfig`, `localFile: LocalFileConfig`, `statusMapping: StatusMapping`, and `customFields: [CustomFieldDef]`. `ServerProfile.init(from:)` decodes missing fields with defaults: `destinationKind = .standardAPI`, identity status mapping, empty custom fields, default webhook/local-file configs, so profiles saved before destinations existed load unchanged as Daily Log API profiles.
- **`TaskDestination` protocol** (`Services/Destinations/TaskDestination.swift`) — the single adapter boundary for task storage:
  - `capabilities: DestinationCapabilities`
  - `verify() async throws -> ConnectionInfo` — cheap config check used by Test Connection that never creates tasks; Local files creates the folder if needed and writes/removes a probe file to check writability
  - `sendTestPayload() async throws -> String` — explicit user-triggered sample delivery (webhooks only; default throws unsupported)
  - `identify()`, `projects()`, `createProject(name:)`, `setPinned(projectID:pinned:)`, `tasks(date:)`, `createTask(_:)`, `updateTask(id:fields:)`, `deleteTask(id:)`
  - Statuses crossing the protocol boundary are always canonical `TaskStatus.rawValue` values. Each destination applies the profile's `StatusMapping` on the way out and back in. Unsupported operations throw `DestinationError.unsupported` and their capability flag is absent so the UI hides the control.
- **`DestinationCapabilities`** — option set: `listTasks`, `editTasks`, `deleteTasks`, `listProjects`, `createProjects`, `pinProjects`, `identity`; `.full` includes all seven. Actual sets:
  - `StandardAPIDestination` — `.full`.
  - `WebhookDestination` — `[.listTasks, .listProjects, .createProjects, .pinProjects]` (no `editTasks`, `deleteTasks`, `identity`).
  - `LocalFileDestination` — `[.listTasks, .editTasks, .deleteTasks, .listProjects, .createProjects, .pinProjects]` (no `identity`).
- **`DestinationFactory.make(profile:credential:)`** — chooses `APIClient`-backed `StandardAPIDestination` (with `profile.statusMapping`), `WebhookDestination(profile:credential:)` (which also applies `AuthMode`/custom headers and uses the shared `LocalLedger`), or `LocalFileDestination(profile:)` (ledger-backed, no credential). `DestinationFactory.capabilities(for:)` derives the same capability set directly from `destinationKind` and the webhook config without constructing a destination, so `AppStore.capabilities` (read from SwiftUI bodies) never touches the ledger from disk on the MainActor.
- **Capability gating** — `TaskActionAvailability` derives `canToggle`/`canRename` from `.editTasks`, `canDelete` from `.deleteTasks`, `canPin` from `.pinProjects`, `canCreateProject` from `.createProjects`; `TaskRow` renders a static completion indicator/status chip and no hover edit/delete buttons or context menu when actions are unavailable; `AddBar` hides **New Project…** and the project menu's New entry; project pin context menu is omitted without `.pinProjects`; `IdentityLabel` only shows a user when `.identity` is present, otherwise the profile name; footer **Open Web** uses `profile.resolvedWebURL` when configured. `DraftSendGate` blocks Send when any included draft has neither `projectID` nor `newProjectName`, and blocks with a message when drafts need a new project but the destination lacks `createProjects` (all three current destinations have `createProjects`). `AppStore.capabilities` is empty when the profile is not configured.
- **`LocalLedger`** — an actor holding `[LogTask]` and `[Project]` for one profile, persisted atomically as JSON at `Application Support/<bundle id>/ledger/<profile UUID>.json` (directory created lazily; `LocalLedger.deleteLedger` removes the file, evicts the shared instance, and is called from `AppStore.deleteProfile`). `LocalLedger.shared(profileID:directory:)` returns one shared instance per (profile, directory) through a lock-protected registry, so overlapping destinations (for example a webhook send in flight while a project is created, or two quick adds) all serialize through one actor and can't overwrite each other with stale snapshots. Every mutation reverts the in-memory store if saving fails. If the ledger file exists but can't be decoded, it is moved aside to `<profile UUID>.corrupt-<timestamp>.json` (never deleted) and the ledger starts empty. It powers the day list, digest deduplication and project menus for destinations that cannot be queried back: `LocalFileDestination` uses it as its task/project store, and `WebhookDestination` uses it when no read endpoint is configured (projects always come from the ledger for webhooks; with a read endpoint, tasks come from the read endpoint while created projects remain in the ledger). `LocalLedger.add` creates a `LogTask` with a generated UUID string id, resolving `projectName` from the ledger project or `NewTask.projectName`.
- **`StandardAPIDestination`** — wraps `APIClient`; `verify` calls `/whoami` or `/auth-me` via `client.me()`; `identify` returns `User`; all CRUD delegates to `APIClient`. `createTask` maps `NewTask.status` through `StatusMapping.remoteLabel(for:)`; `updateTask` maps `fields["status"]` when present; `tasks(date:)` maps returned statuses through `StatusMapping.canonicalRaw(forRemote:)`. With the default identity mapping the wire format is unchanged.
- **`WebhookDestination`** — sends each task to `profile.webhook.url` (URL tokens expanded by `TemplateRenderer.renderURL`) using `method` (default `POST`; the editor offers `POST`/`PUT`/`PATCH`; validation accepts `GET`, `POST`, `PUT`, `PATCH`, `DELETE`, `HEAD`, `OPTIONS`), `contentType` (default `application/json`), and `bodyTemplate`; validates credential presence (when required), webhook URL, method, and template (`TemplateRenderer.validate`) before every send and throws `DestinationError.invalidConfiguration` with the first problem, so a mis-quoted template never produces malformed bodies; applies `APIClient.applyAuth` (profile `AuthMode` + enabled custom headers); sets `Content-Type` when non-empty and attaches a body unless method is `GET`/`HEAD` or the rendered body is empty; checks non-2xx with `APIClient.httpError`; ignores response bodies for normal sends. `createTask` sends first and only then adds the task to the ledger; if the webhook delivery succeeds but the ledger save fails, it still returns the in-memory `LogTask` with a `deliveryWarning` (surfaced by `AppStore` as a one-line `errorMessage` without marking the send failed) so a duplicate retry isn't invited. `updateTask`/`deleteTask` throw `DestinationError.unsupported`. `verify` validates credential presence (when required), webhook URL and unknown URL tokens, method, body template (`TemplateRenderer.validate`), and read URL/method when configured; it never POSTs a task. When a read endpoint is configured, `verify` also fetches today's tasks and reports the count; otherwise it reports "Webhook is configured (write-only)." `sendTestPayload` explicitly sends one sample task (`task: "Daily Log test — safe to ignore"`, project `Daily Log`, status `Not Started`, no extras) and returns `HTTP <status>` plus up to 200 characters of response body; it is not stored in the ledger or task list. `tasks(date:)` reads from the read endpoint when configured, otherwise returns `LocalLedger.tasks(date:)`. Read flow: renders the read URL (base tokens empty except `date`, custom-field tokens empty), requires http/https, applies auth/custom headers, parses JSON, walks the dot-path `itemsPath` (empty = root; target must be an array), seeds configured project names and every project name discovered in the response into the ledger (creating them on the fly) before resolving ids, skips items without an `id`, maps `titleKey`, `statusKey` (blank → `Not Started`, otherwise canonical mapping; unknown labels pass through), and `projectKey` (string or object's `name`), and resolves a matching ledger project id case-insensitively so ids are stable and non-empty whenever a project name exists. Read requests use `WebhookSession`, an ephemeral `URLSession` (`httpShouldSetCookies = false`, no cookie storage/cache, reload ignoring cache) whose `WebhookRedirectDelegate` follows only same-origin (`http`/`https` scheme, lowercased host, effective port) redirects and refuses cross-origin redirects so `Authorization`, `Cookie`, and custom auth headers are never forwarded elsewhere. `projects()` seeds the ledger from `profile.webhook.projectNames` (deduped case-insensitively) and returns ledger projects; `createProject` adds to the ledger; `setPinned` updates the ledger.
- **`TemplateRenderer`** — scans `{{ token }}` (trimmed; tokens cannot contain braces or newlines). Built-in tokens: `task`, `project`, `project_id`, `status`, `date`, `start_time`, `end_time`, `reference`, `comments`; each custom field's normalized key adds a token. URL rendering percent-encodes each token value and leaves literal text untouched. Body rendering depends on content type: contains `json` → each token expands to a complete JSON string literal including quotes, with quotes/backslashes/control characters escaped and non-ASCII escaped as `\uXXXX`; `x-www-form-urlencoded`/`form-urlencoded` → percent-encoded (unreserved characters kept); otherwise raw. Validation reports unknown tokens, tokens inside quoted JSON strings, and a template that doesn't produce valid JSON using sample values (`sampleValues`). Values for `{{project}}` come from `NewTask.projectName` when present, else the ledger project matching `projectId`; `{{project_id}}` is the id; `{{status}}` is the mapped status label; custom-field tokens resolve through `field.normalized(task.extras[key], fallbackToDefault: false) ?? ""` (defaults are applied at extraction/quick-add, so an explicit "None" chosen in review is sent as `""`).
- **`LocalFileDestination`** — zero-server destination backed by the shared `LocalLedger`. `verify` creates the folder if needed, writes and removes a `.daily-log-write-test-<uuid>.tmp` probe, and returns "Writing to <path>". `projects`/`createProject`/`setPinned` delegate to the ledger. `createTask` checks ownership, adds to the ledger, then rewrites the day file (removing the ledger entry if the file write fails). `updateTask` (fields `status`, `end_time`, `task`) and `deleteTask` snapshot the ledger record, mutate the ledger, and rewrite the day file; any write failure restores the snapshot (including a deleted task's original position). If a rollback itself fails, an io error surfaces both messages and says local history may be out of sync. Deleting the last task of a day removes that day's file (after the ownership check). `tasks(date:)` returns ledger tasks.
- **Local file format rules** — `LocalFileDestination.folderURL` tilde-expands `folderPath` and requires a non-empty path. `LocalFileRenderer.fileURL` expands `{{date}}` in `fileNameTemplate`, strips `/` and `\`, removes `..`, flattens newlines, trims whitespace and dots, falls back to the date if empty, appends `.md` or `.jsonl`, and verifies the standardized path stays inside the folder. Markdown output starts with front matter `---`, `daily-log: true`, `date: <date>`, `tasks: <count>`, `---`; with `groupByProject`, tasks are grouped under `## <Project>` (or `## No Project`) in ledger order; each task line is `- [ ]` (or `- [x]` when canonical status is `Completed`) followed by the single-line task text, ` — _<mapped status>_`, optional ` (start–end)` when either time is non-empty, and ` · key: value` for each non-empty defined custom field. JSONL output writes one JSON object per line whose first key is `"daily_log": true` (boolean), followed by `id`, `project`, `project_id`, `date`, `task`, `status` (mapped label), `start_time`, `end_time`, then each custom field key; all other values are JSON-quoted strings, empty values are `""`; grouping does not apply. `LocalFileOwnership.isOwned` recognizes Markdown only when front matter between leading `---` lines contains `daily-log: true` (case-insensitive, trimmed) and JSONL only when the first line parses as a JSON object with `daily_log` boolean `true` plus `id` and `task`. `ensureModifiable` refuses to modify or delete any existing file that fails that check; `writeDay` creates the folder and writes atomically. Two Local files profiles pointing at the same folder share day files (known limitation; last writer wins).
- **`StatusMapping`** — `labels: [String: String]` keyed by canonical `TaskStatus.rawValue`; `remoteLabel(for:)` trims and returns the mapping or canonical value when missing/blank; `canonicalRaw(forRemote:)` matches mapped labels case-insensitively back to canonical and passes unknown labels through unchanged. `isIdentity` is true when all entries are blank; the editor has **Reset** (`mapping = .identity`). Normalisation drops blank entries. Mapping applies to all destinations (API create/update/tasks, webhook `{{status}}`/read status, rendered file status); the ledger stores canonical statuses.
- **Custom fields** — `CustomFieldDef` allows up to 3 flat fields (`maxCount = 3`) with `key` (normalized to lowercase letters/digits/underscore; blank, reserved, and duplicate keys dropped; a field's key follows label edits only while new and unedited or blank, so saved keys stay fixed), `label` (defaults to key, max 40 chars), optional `options` (up to 12, case-insensitively deduped, each capped at 80 chars; non-empty = choice field), and optional `defaultValue` (must match an option for choice fields). Reserved keys: `task`, `project`, `project_id`, `status`, `date`, `start_time`, `end_time`, `reference`, `comments`, `entries`. Values are whitespace-collapsed and capped at 80 chars; choice values resolve case-insensitively to the canonical option spelling, `none`/unknown/blank falls back to the default. `Organizer.organize` and `Organizer.digest` add one flat schema property per field (choice: `anyOf` options plus `none` sentinel; otherwise `String`), append a prompt block, and read values into `Draft.extras` (validated, defaults applied, blank omitted). Quick add and Shortcuts apply defaults for fields with a non-empty `defaultValue`; `AppStore.send` filters extras to currently defined keys and non-empty values. Custom fields appear in `DraftRow` (`CustomFieldControl`), webhook `{{key}}` tokens, and file output; `NewTask`'s `CodingKeys` do **not** include `extras` or `projectName`, so they are never sent to the Daily Log API.
- **Onboarding** — `ConnectionSetupView` is `480 pt` wide with a destination segmented picker. Standard API shows Server (profile name, environment, base URL), Authentication, Advanced & Experiment Options (API prefix, web URL, custom headers). Webhook shows Profile (name, environment), Webhook editor, Authentication, custom headers. Local files shows Profile (name only) and Local file editor, switching auth mode to `.none` and pre-filling the suggested folder; leaving Local files restores the auth mode remembered from before the switch, and fields that don't apply to the new kind are reset (`environmentKind`, `webURL`). Every destination then shows Status Mapping and Custom Fields; invalid field keys/defaults/options or webhook templates block Save/Connect, Test Connection and Send test payload and show the first reason next to the disabled buttons. **Test Connection** calls `DestinationFactory.make(...).verify()`; **Save & Connect** normalizes and saves the profile (and Keychain credential when the auth mode requires one) and refreshes. Profiles can be added, edited, switched, tested, and deleted in Settings → Connections later; deleting a profile removes its Keychain credential and local ledger file (the confirmation says so for webhook and Local files profiles, and that exported files stay in place for Local files).

### 0. Server profiles and onboarding details

`Models/ServerConfig.swift` defines:

- **`ServerProfile`** — `id`, `name`, `baseURL`, `apiPrefix` (default `/api`), optional `webURL`, `authMode`, `customHeaders`, `environmentKind` (`.standard` or `.experiment`), `destinationKind` (default `.standardAPI`), `webhook`, `localFile`, `statusMapping`, `customFields`. `resolvedWebURL` requires an http/https URL with a host; `isValidURL` checks the base URL; `isConfigured` depends on the destination (valid base URL for API, valid webhook URL for webhook, non-empty folder path for local files). Non-secret profile fields persist in `UserDefaults` per profile.
- **`AuthMode`** — `.bearer`, `.apiKey(header:prefix:)`, `.cookie(name:sendOrigin:)`, or `.none`. The corresponding secret (Bearer token, API key, or cookie value) is stored in Keychain per profile under service `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default) and account `profile.<profileUUID>`. This applies to any profile whose auth mode requires a credential, including webhook profiles; local-file profiles use `.none` and need no credential. Webhook and read requests apply the same auth mode and enabled custom headers via `APIClient.applyAuth`.
- **Local and experiment backends** — any profile can configure `apiPrefix` and `customHeaders` (API/webhook); marking a profile `.experiment` distinguishes it with a `flask` menu bar icon and `Experiment` badge (the Settings/Setup environment row and badge are hidden for Local files). Local servers/webhooks over `http://localhost:*` or LAN are permitted by `NSAllowsLocalNetworking` in `Resources/Info.plist`; remote profiles use HTTPS under App Transport Security defaults.
- **Auth expiry** — there is no client-side 30-day session lifetime heuristic. A server `401` marks the session expired and prompts re-authentication for profiles whose auth mode requires a credential; for profiles whose auth mode is `.none`, `401` leaves `sessionExpired` false and shows `The server rejected the request (401). Check the server configuration in Settings.` in `errorMessage` instead of soft-locking the profile. Error mapping is in `AppStoreErrorPolicy`.

On first launch (or when `needsSetup` is true), `MenuContent` shows a lean prompt linking to the dedicated `setup` window (`ConnectionSetupView`), which collects the profile and destination fields described above and offers **Test Connection** before saving. Expired sessions prompt inline in the popover with `Save & Reconnect` for credential-requiring profiles. Profiles can be added, edited, switched, tested, and deleted from Settings → Connections later.

### 1. Refresh, menu bar quick add, and task edits

**Refresh (`AppStore.refresh`)** — no-op while `needsSetup`. Builds the active `TaskDestination`; if `user == nil` and capabilities contain `.identity`, calls `destination.identify()`; fetches `destination.projects()` and `destination.tasks(date: dayString)` concurrently; stores projects and tasks and updates `todayLogged` when showing today.

**Quick add** — `MenuContent` → `AddBar` → `AppStore.addTask(text, projectID:)` constructs `NewTask` with the target date, default status, `start_time = now`, `end_time = now` when status is `Completed`, `extras = defaultExtras` (non-empty defaults for defined custom fields), and `projectName` from the project list, then calls `destination.createTask(new)`. On success the returned `LogTask` is appended if the shown day matches the target date; `todayLogged` flips to true for today. For the Daily Log API this is `POST <apiPrefix>/tasks`; for webhooks it sends the rendered request (POST by default) and records the task in the ledger; for Local files it updates the ledger and rewrites the day file.

**Task edits** — status change, rename, and delete update the local `tasks` array optimistically and call `destination.updateTask(id:fields:)` / `destination.deleteTask(id:)` (`status` and `end_time` when marking Completed via the status menu, `task` for rename). The UI only exposes controls the destination supports (write-only webhooks show read-only rows and a status chip). Errors surface through `AppStore.errorMessage` in the menu footer; a `401` flips `sessionExpired` for credential-requiring profiles and shows the configuration message for `.none` profiles.

### 2. Voice capture (`⌥⇧Space` or mic button)

1. `HotKeyCenter` fires `VoiceCaptureController.handleGlobalHotKey()`. If the panel is hidden it opens and starts recording; if visible and recording it triggers `stopToEdit()` to transcribe into the editable transcript; otherwise it brings the panel forward.
2. `SpeechRecorder.start()` requests microphone permission, records a 16 kHz mono 16-bit PCM WAV in `FileManager.default.temporaryDirectory`, and samples the audio meter every 50 ms.
3. On stop (active `mic.fill` button or `Return`), `SpeechRecorder.stopAndTranscribe()` stops the recorder, resolves the locale (saved `speechLocaleID` → language+region variant → current → `en_US`), installs speech assets if needed, and runs `SpeechAnalyzer(inputAudioFile:modules:finishAfterFile:)` with a `SpeechTranscriber` using the `.transcription` preset. Final result segments are joined into `editNotes` so the user can edit or append (`mic`) before sending (`arrow.up.circle.fill`) to organize. The WAV is deleted.
4. `Organizer.organize(_:projects:defaultStatus:customFields:)` sends the transcript (first 6000 characters) to a `LanguageModelSession` with a dynamic schema: `entries: [{ task, project, newProjectName, status, <custom field keys> }]`. The schema constrains `project` to existing project names or `NEW`, `status` to the five canonical statuses, and each custom field to its options (plus `none`) or a string. The prompt includes project names, status guidance, and custom-field instructions.
5. Drafts appear in `VoiceCaptureView` (`DraftRow`s with include checkbox, editable task, project menu, status menu, custom-field controls). **Back** returns to the transcript editor. **Log N Tasks** (`⌘↩`) is gated by `DraftSendGate` and calls `AppStore.send(drafts)`, which creates any needed new projects and sends each included draft through the destination, then dismisses the panel.

The panel is a floating `NSPanel` that can join all Spaces and appear over full-screen apps. Esc dismisses it (`cancelOperation`).

### 3. Organize notes

`OrganizeView` keeps a text buffer, optionally appended to by:
- the inline `SpeechRecorder` mic button (stop → transcribe → append), and
- **Import from Notes** → `NotesImporter.unsentLines(noteNamed:)`: runs `NSAppleScript` against Notes, takes the `plaintext` of the first note whose name matches, drops the title line and lines already in `sentNoteLines`, and returns the rest.

**Organize** calls `Organizer.organize` with the same schema and custom fields as voice. Draft review shows custom-field controls and blocks send with `DraftSendGate`. After a successful send through the destination, only imported lines that are still present in the text are marked sent.

### 4. Coding session digest

Triggered from the menu bar terminal button (`DigestView`), **Pull Sessions Now** in Settings, or the automatic EOD digest timer (`AppStore.tickEODDigest`).

```
AppStore.pullDigest(for:forceAll:)
  ├─ watermarks = forceAll ? [:] : DigestWatermarkStore.watermarks(for: dayKey)
  ├─ SessionCollector.collect(for: day, watermarks:)      // detached task, read-only
  ├─ if no sessions → clear pending, status "No coding sessions found…"
  ├─ existingTasks = destination.tasks(date: dayKey)       // API, webhook read, or ledger
  ├─ recentTasks = destination.tasks(...) for previous 3 days (parallel)
  ├─ Organizer.digest(found, projects, existingTasks, recentTasks, defaultStatus, customFields)
  │     ├─ group by WorkSession.folderKey (real folders first, __NO_PROJECT__ last)
  │     ├─ real folder: batch sessions to ≤4500 chars per call (header "Folder: name (path)")
  │     │    → LLM asked for 0-3 entries per batch (0 if already covered)
  │     └─ __NO_PROJECT__: one call per session → LLM asked for 0-2 entries
  └─ store pendingDigestDay / Sessions / Drafts, set lastDigestStatus
```

Digest deduplication uses the active destination's `tasks(date:)`: the Daily Log API fetches `GET /tasks?date=…`, a webhook with a read endpoint queries its read URL, and write-only webhooks/Local files read the per-profile `LocalLedger`, which only records tasks successfully created by Daily Log. Recent tasks for the previous three days also come from the destination.

`Organizer.digest` details (`Services/Organizer.swift`):

- **Project context** — `ProjectContext.build` produces one line per project: `- Name | today: 2 Completed, 1 In Progress | recent tasks: [Completed] …; …` using today's tasks plus the previous three days. Up to 20 projects are included, projects with recent activity first. This is how the model knows what each project is currently about when mapping a folder.
- **Folder prompt** — asks for 0–3 concise outcome-focused tasks, merging sessions across tools on the same codebase and returning `[]` if work is already covered; marks watermarked follow-up sessions (`isContinuation`) so only genuinely new follow-up deliverables are logged; instructs to map the folder to the best matching existing project *even if the folder name differs*, otherwise use `NEW` with `newProjectName` equal to the folder label; includes the ignore list (temp cleanup, build artifact shuffling, pure Q&A, status checks), already-logged tasks with project labels plus drafts so far across earlier batches, and status guidance; appends custom-field prompt lines when fields are defined.
- **Unassigned prompt** — one session at a time, 0–2 tasks, chooses an existing project from the status-aware summary or `NEW` with a concise name.
- **Output schema** — `entries: [{ task, project ∈ existing names ∪ {NEW}, newProjectName, status ∈ five statuses, <custom field keys> }]`; `project`/`newProjectName` are repeated on every entry; custom field properties are flat choice/String fields.
- **Post-processing** — drops empty tasks, resolves existing project names case-insensitively and keeps `newProjectName` only when the project is not an existing one, drops exact and same-project token-overlap duplicates against today's existing tasks (`existingTasks`), drafts from earlier batches (`draftsSoFar`), and earlier entries in the batch. Reads custom-field values into `Draft.extras`. A draft with neither `projectID` nor `newProjectName` blocks Send until the user picks a project in the row's accent `Project` menu; `DraftSendGate` also blocks unsuccessfully proposed new projects when the destination cannot create projects.

`DigestView` shows the pending snapshot from `AppStore` if it matches the selected day (after refreshing today's tasks and pruning cached drafts against them); otherwise it re-pulls. **Send N** calls `AppStore.send` through the active destination, then `AppStore.markDigestSent` records watermarks for the included sessions, clears the pending digest, and sets `lastDigestStatus`. **Re-fetch** calls `loadAndDigest(forceRescan: true)`, which runs `pullDigest(for:)` so all four stores (T3 Code, Claude Code, OpenCode, Antigravity) are read from disk again, skipping watermarked sessions, then redrafts. **Re-digest All** passes `forceAll: true` to ignore watermarks while still deduping against already-logged tasks. **Draft Tasks** (Sessions list) redrafts from the included sessions without rescanning.

Session sources, filters, and watermark rules are documented in [SESSION-SOURCES.md](SESSION-SOURCES.md).

### 5. Reminders and end-of-day digest

`AppStore` starts a 60-second `Timer` at init. Each tick:

- **Reminder** (if enabled, at/after the configured time, once per day via `remindedDay`): calls `destination.tasks(date: today)`; if none exist, posts a local notification "Nothing logged today". A failed count query is treated as non-empty (no notification).
- **EOD digest** (enabled by default, default 18:30, once per day via `digestedDay`): runs `pullDigest(for: .now)`; if drafts exist, posts a notification prompting review.

Both are gated on a configured profile (and a stored credential when the profile's auth mode requires one; Local files and no-auth webhooks proceed without one). Notifications use `UNUserNotificationCenter`; authorization is requested when the setting is toggled on.

### 6. Shortcuts / Spotlight

`AddTaskIntent` resolves the optional `ProjectEntity` (or `lastProject`) and calls `AppStore.addTask(..., on: .now)` after checking `needsSession`. If no project is given or remembered, it creates `General` only when `canCreateProjects` is true; otherwise it throws `IntentFailure.noProject` ("Choose a project"). The entity query refreshes `AppStore` projects if empty. `DailyLogShortcuts` registers phrases like "Add task in Daily Log".

## Profile export and import

Profiles can be shared as `.dailylog` files (JSON, format `dailylog.profile` version 1; `.json` is also accepted on import). The format, validation rules, limits, and examples are in [PROFILE-FORMAT.md](PROFILE-FORMAT.md).

```
Export (Settings → Connections → Export… / Export All…)
  saved [ServerProfile]
    → ProfileExchange.export / shared        // drops destination-irrelevant fields, blanks sensitive header values,
                                              // abbreviates home folder; no credentials or profile IDs
    → ProfileExchange.encode                 // pretty-printed, sorted-keys JSON
    → ProfileFilePanels.exportProfiles       // NSSavePanel (.dailylog / .json), atomic write, NSAlert on error

Import (Import… button, drag-and-drop on Connections, or Import profile file… in ConnectionSetupView)
  URL → ProfileFilePanels.chooseProfileFile / readProfileData   // extension + maxFileBytes checked before reading
    → ProfileExchange.preview(data:existingNames:)              // pure parse/validate, fresh UUIDs, duplicate renames,
                                                                // warnings + rejected reasons; no Keychain/network
    → ProfileImportSheet                                        // trust notice, cards via ProfileImportSummary,
                                                                // include checkboxes, collapsed Skipped reasons
    → on user confirm:
        Settings Connections: store.saveProfile(profile, credential: nil, makeActive: !hadProfiles && index == 0)
           → load first imported profile into the editor; one-line follow-up hint if credential/blank headers needed
        ConnectionSetupView: all included profiles saved inactive; first imported profile loaded into the form state
           (credential blank) for Test Connection / Save & Connect
```

- **Core (`Models/ProfileExchange.swift`)** — `export`/`encode` never include credentials, Keychain data, profile IDs, tasks/ledger, or settings; values of headers whose names match the sensitive substring heuristic are exported blank. `preview` enforces the file/profile/header/template/project limits, rejects unknown destination/auth modes, invalid URLs/folders, foreign/empty/newer files, sanitizes status mappings and custom fields, creates a fresh UUID per accepted profile, renames duplicates with ` (2)`, and reports per-profile warnings and rejected reasons. Import never touches Keychain, UserDefaults, or the network.
- **Summary (`Models/ProfileImportSummary.swift`)** — builds the sheet's display lines: destination kind, where it sends (host/port from `baseURL`; webhook host plus read host or write-only; local folder path; never URL paths, query strings, or user info), auth mode display name, header names only, custom-field labels, status-mapping summary, warnings, blanked-header names, and the follow-up hint text.
- **Panels (`Views/Destinations/ProfileFilePanels.swift`)** — save panel message "This file contains no credentials, but check it before sharing it publicly."; open panel and drag-and-drop use the same `.dailylog`/`.json` type filter and reject files over `ProfileExchange.maxFileBytes` before reading; errors surface via `NSAlert` or the view's alert using `error.localizedDescription`.
- **Confirmation sheet (`Views/Destinations/ProfileImportSheet.swift`)** — the trust boundary. Per-profile include checkbox (default on), card with summary lines, "You'll add your own credential after importing" when a credential is required, "Needs a value: …" for blanked sensitive headers, warnings, collapsed **Skipped (N)** section, **Cancel** and **Import N Profiles** (disabled when none selected).
- **Settings Connections** — **Export…** exports the selected saved profile, **Export All…** all saved profiles; **Import…** and dropping a `.dailylog`/`.json` file URL on the tab run the same preview sheet. On confirm, profiles are saved with `credential: nil` and inactive, except the first imported profile becomes active when no profiles existed before; the first imported profile is selected in the editor and a hint line appears if it needs a credential or blank header values.
- **First-run setup** — **Import profile file…** opens the same choose → preview → sheet flow. On confirm, all included profiles are saved inactive and the first is loaded into the form state (`applyProfileToForm` + reset transient credential/test state) so the user only needs to enter a credential if required and press **Test Connection** / **Save & Connect**; local-files and no-auth profiles are valid immediately.

## API surface (Standard API destination)

The endpoints below apply only to profiles whose destination is **Daily Log API** (`StandardAPIDestination`). Webhook profiles use `APIClient.applyAuth` and `APIClient.httpError` for their own requests, and Local files performs no network requests.

Base URL: active `ServerProfile.baseURL` + `apiPrefix` (default `/api`). Every Standard API request:

- adds `Content-Type: application/json`;
- adds auth headers per the profile's `AuthMode`:
  - `.bearer` — `Authorization: Bearer <token>` (sent manually; `httpShouldHandleCookies = false`),
  - `.apiKey(header:prefix:)` — `<header>: <prefix> <key>` (or `<header>: <key>` when `prefix` is empty),
  - `.cookie(name:sendOrigin:)` — `Cookie: <name>=<value>` manually, plus `Origin` from the profile's URL when `sendOrigin` is enabled,
  - `.none` — no auth header;
- merges the profile's enabled `customHeaders`;
- encodes request bodies and decodes responses with `snake_case` conversion.

| Method | Path (relative to `apiPrefix`) | Body / Query | Response |
|---|---|---|---|
| GET | `/whoami` or `/auth-me` | — | `{ "user": User }` or `User` |
| GET | `/projects` | — | `{ "projects": [Project] }` |
| POST | `/projects` | `{ "name": String }` | ignored body |
| PATCH | `/projects` | `{ "projectId": String, "pinned": Bool }` | ignored body |
| GET | `/tasks` | `?date=yyyy-MM-dd` | `{ "tasks": [LogTask] }` |
| POST | `/tasks` | `NewTask` (all string fields; see below) | `{ "task": LogTask }` |
| PATCH | `/tasks` | `{ "id": String, ...fields to change }` | ignored body |
| DELETE | `/tasks` | `?id=String` | ignored body |

`NewTask` fields encoded to this API (snake_case): `project_id`, `date`, `task`, `reference`, `comments`, `status`, `start_time`, `end_time` (empty strings for unused fields). Its `CodingKeys` deliberately omit `extras` and `projectName`, so custom fields and display-only project names never reach the Daily Log API. When the profile has a non-identity `StatusMapping`, `createTask` sends the mapped `status` label and `updateTask` maps `status` when present; returned task statuses are mapped back to canonical values.

Errors: HTTP 401 → `APIError.unauthorized` (sets `sessionExpired`); other non-2xx → `APIError.server(code, message)` using the response's `error` field if present. Missing credential for an auth mode requiring one → `APIError.noSession`. A `401` is the only auth-expiry signal; there is no client-side session lifetime heuristic.

`Project.pinned` is decoded through `FlexBool`, since the API returns `0`/`1`.

## Persistence and state

| Store | Key / location | Contents |
|---|---|---|
| Keychain | service `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default), account `profile.<profileUUID>` | Credential for that profile (Bearer token, API key, or cookie value) whenever its auth mode requires one — API or webhook profiles. Deleted when the profile is deleted or signed out. Never in UserDefaults. Local-file profiles need no credential. |
| UserDefaults | `serverProfiles` (see `Models/ServerConfig.swift`) | JSON-encoded `[ServerProfile]`: `id`, `name`, `baseURL`, `apiPrefix`, optional `webURL`, `authMode`, `customHeaders`, `environmentKind`, `destinationKind`, `webhook` (URL, method, content type, body template, project names, optional read config), `localFile` (folder path, format, file-name template, group-by-project), `statusMapping`, `customFields`. Non-secret; no credential values. |
| UserDefaults | `activeProfileID` | UUID string of the active profile. |
| Application Support | `<Application Support>/<bundle id>/ledger/<profileUUID>.json` | `LocalLedger` JSON `{ tasks: [LogTask], projects: [Project] }` for write-only webhooks and Local files. Created lazily; removed when the profile is deleted. Not in Keychain/UserDefaults. |
| Local files destination | `<configured folder>/<sanitized fileNameTemplate>.<md\|jsonl>` | Per-day Markdown or JSONL output written from the ledger; only files owned by Daily Log (Markdown front-matter `daily-log: true`, JSONL first-line object with `daily_log: true` + `id` + `task`) are modified or removed. |
| UserDefaults | `lastProjectID` | Last project used for quick add / intent default. |
| UserDefaults | `defaultStatus` | Raw status string (`Not Started` default). |
| UserDefaults | `noteName` | Apple Note name for import. |
| UserDefaults | `reminderEnabled`, `reminderTime` | Reminder toggle and time (seconds since reference date). |
| UserDefaults | `eodDigestEnabled`, `eodDigestTime` | EOD digest toggle (default on) and time (default 18:30). |
| UserDefaults | `remindedDay`, `digestedDay` | `yyyy-MM-dd` guards so each fires once per day. |
| UserDefaults | `speechLocaleID` | Preferred speech locale identifier (empty = auto). |
| UserDefaults | `voiceHotKeyEnabled`, `voiceHotKeyShortcut` | Hotkey toggle (default on) and JSON-encoded `HotKeyShortcut`, default `⌥⇧Space`. |
| UserDefaults | `sentNoteLines` | Normalized lines already imported from the configured Apple Note. |
| UserDefaults | `digestSessionWatermarks` | `[yyyy-MM-dd: [sessionID: lastActivityTimestamp]]`, last 14 days. |
| Temp dir | `dailylog-voice-<uuid>.wav` | Active recording; deleted after transcription or cancel. |

The UserDefaults domain is `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default). `AppStore` in-memory state: `profiles`, `activeProfileID`, `activeCredential`, session/auth state (`sessionExpired`, `user`), active `destination`/`capabilities`, `projects`, `tasks`, shown `date`, `todayLogged`, `isLoading`, `errorMessage`, `pendingDigestDay/Sessions/Drafts`, `isPullingDigest`, `lastDigestStatus`.

## Concurrency model

- `AppStore`, `VoiceCaptureController`, `SpeechRecorder`, `HotKeyCenter` are `@MainActor`; `AppStore` and the controllers are `@Observable` classes read through the SwiftUI environment.
- `TaskDestination` implementations are `Sendable` values/structs; the protocol is `async`. `LocalLedger` is an actor serialising ledger reads/writes per profile. `WebhookDestination` holds an ephemeral shared `URLSession` with a redirect delegate; `LocalFileDestination` performs file I/O in async methods and ledger operations through its actor.
- `SessionCollector.collect` runs in `Task.detached(priority: .userInitiated)` and returns value-type `WorkSession`s.
- LLM calls are `async`; UI progress is reported through closures (`onProgress`) that hop to `MainActor`.
- `APIClient` is a `Sendable` struct; recent-task fetches for the 3 prior days run in a task group.

## Failure handling

- **Not signed in / expired** — `AppStore.needsSetup` is true when the profile is not configured or an auth mode requiring a credential has no stored credential. `AppStore.needsSession` swaps the menu popover for the credential field (for credential-requiring profiles) and changes the menu bar icon; write actions and intent throw/return errors. Expiry is driven by a server `401` (also mapped from webhook HTTP responses by `APIClient.httpError`).
- **Server unreachable / local experiment server down** — `Test Connection` and request errors surface through `APIError` / `DestinationError`; local `http://localhost:*` / LAN endpoints are allowed by `NSAllowsLocalNetworking`, while remote endpoints require HTTPS.
- **Webhook configuration / template errors** — `WebhookDestination.verify` throws `DestinationError.invalidConfiguration` listing missing/unknown URL tokens, invalid URL(s)/method, unknown template tokens, quoted JSON tokens, or invalid JSON rendered by the template; read-response problems throw `DestinationError.io` ("Read endpoint did not return valid JSON.", missing `itemsPath`, or location "wasn't a list"). `WebhookEditor` shows template validation messages inline and test results in the footer/section. Cross-origin redirects are refused by the redirect delegate; non-2xx responses map via `APIClient.httpError`.
- **Local file errors** — `DestinationError.io` covers unwritable folders/probe failures, "Refusing to modify … the existing file was not created by Daily Log", and read/write/remove failures. A failed day-file write during `createTask` rolls back the ledger entry. `LocalFileDestination.verify` reports the folder path on success.
- **Profile file errors** — `ProfileExchangeError` (not a profile file, newer version, too large, empty, unreadable/not valid JSON, no valid profiles) is shown through `localizedDescription` in an inline alert after choosing/dropping a file; file panel read/write failures show an `NSAlert`. Invalid individual profiles are skipped with reasons in the import sheet's collapsed **Skipped (N)** section; valid profiles in the same file can still be imported.
- **Apple Intelligence unavailable** — `Organizer.isAvailable` (`SystemLanguageModel.default.isAvailable`) disables Organize, voice Organize, and Digest **Draft Tasks** / **Re-digest All** actions (**Re-fetch** still rescans and lists sessions without drafts); store sets `"Apple Intelligence is off"`.
- **Microphone / speech errors** — surfaced as `VoiceCaptureController.localError` or `AppStore.errorMessage`; recording falls back to the editable transcript view.
- **Session DBs missing or schema changed** — each collector returns `[]` on missing files or failed SQL prepares; other sources still work.
- **API errors** — shown in the footer; tap to dismiss.

## Build identity, tests, and distribution

- **Build settings** — defaults live in `Config/Shared.xcconfig`; local overrides go in untracked `Config/Local.xcconfig` copied from `Config/Local.xcconfig.example`. Default bundle identifier is `app.dailylog.mac`.
- **Entitlements & Hardened Runtime** — `Resources/DailyLog.entitlements` keeps the app non-sandboxed and grants `com.apple.security.device.audio-input` and `com.apple.security.automation.apple-events` for microphone/speech and Apple Notes automation under Hardened Runtime. Sandboxing would block reading other tools' local stores and driving Notes; Local files writes to the user-chosen folder outside a sandbox.
- **Automated tests** — `DailyLogTests` uses Apple's built-in `Testing` framework, run with `./build.sh --test`; still zero third-party dependencies. It covers destination config/form logic, template rendering, webhook requests/redirect safety, local file rendering/ownership, ledger behavior, custom fields, status mapping, and capability gating without network or credentials.
- **Packaging & CI** — `scripts/package-dmg.sh` produces `Daily-Log-<version>.dmg`, `Daily-Log-<version>-macOS.zip`, and `.sha256` checksums; `Casks/daily-log.rb` and `scripts/install.sh` support Homebrew/CLI installs. `.github/workflows/ci.yml` runs build and tests; `.github/workflows/release.yml` builds and publishes release artifacts. Releases signed and notarized with an Apple Developer ID open directly; unsigned/ad-hoc community builds need right-click → Open or clearing quarantine.
