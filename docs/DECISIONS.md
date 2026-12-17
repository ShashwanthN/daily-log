# Design decisions

A running record of the choices behind Daily Log, why they were made, and what they cost. Statuses: **Accepted**, **Open**, **Superseded**.

---

## D-001 — Native SwiftUI menu bar app

**Status:** Accepted

**Context:** Daily logging has to be faster than opening a browser tab, and the app needs local-system access: other tools' session stores, microphone/speech, global hotkey, Keychain, notifications, Apple Notes.

**Decision:** Build a single-process SwiftUI app with `LSUIElement = true` and a `MenuBarExtra` (window style). The main log is a 400 pt Gallery Checklist popover; voice capture is a 440 pt floating `NSPanel`; Connection Setup (`480 pt`) and Settings (`520×580`, 4 tabs) are dedicated `Window`s with launch behavior suppressed. No Electron, no web wrapper, no third-party dependencies. See [DESIGN.md](../DESIGN.md).

**Consequences:** Decisions like these are macOS-only (macOS 26+). Local builds run ad-hoc, while release packaging produces a signed and notarized DMG when Apple Developer ID credentials are supplied (D-018). The codebase stays small (~3,800 lines) and starts instantly.

---

## D-002 — On-device Apple Intelligence only

**Status:** Accepted

**Context:** Turning rambling speech and session transcripts into tasks needs an LLM, but work logs and session content are private and a personal tool shouldn't need an API key or cloud account.

**Decision:** All LLM work goes through `FoundationModels` (`LanguageModelSession`) with dynamically built `GenerationSchema`s (`Services/Organizer.swift`). All speech transcription goes through `SpeechAnalyzer` / `SpeechTranscriber` (`Services/SpeechRecorder.swift`). `Organizer.isAvailable` checks `SystemLanguageModel.default.isAvailable`; the UI disables or reports when Apple Intelligence is off.

**Consequences:**
- Requires an Apple Intelligence-capable Mac with the feature enabled in System Settings.
- No network egress for LLM or speech work, and no cost per run. Network traffic goes only to the user's configured task destinations (Daily Log API base URL, or custom webhook/read URLs; Local files makes no network requests).
- The on-device model has limited context and reasoning, so prompts cap input (6000 chars for notes, 4500 chars per digest batch, 20 projects in the context block) and rely on schema-constrained output.
- Model availability and speech locales come from the system, not the app.

---

## D-003 — Reuse the website session cookie, stored in Keychain

**Status:** **Superseded** by [D-017](#d-017--multi-profile-server-config-and-pluggable-auth)

**Context:** The original single-server deployment authenticated with a browser session cookie. Building a separate login flow was unnecessary for a personal tool.

**Decision:** The user copied the cookie from browser DevTools (or pasted the whole cookie string — `saveCookie` extracted the value after the cookie name). `Keychain.swift` stored it as a generic password under the app's bundle identifier, in an account named for that single session. `APIClient` sent it as a manual `Cookie` header and set `Origin`. A `401` marked `sessionExpired` and the menu showed the cookie field again. The app assumed a 30-day lifetime from save time and warned when fewer than 3 days remained.

**Consequences:** No login UI, no password handling, and the secret was not in UserDefaults or on disk in plain text. The manual paste and fixed single server were rough edges. This entry is superseded by D-017, which replaces the single cookie with per-profile server configuration, pluggable auth modes, and server-driven expiry; the 30-day lifetime heuristic is removed.

---

## D-004 — Read-only local session collection, normalized by folder

**Status:** Accepted

**Context:** Developers here work across T3 Code, Claude Code, OpenCode, and Antigravity. Each keeps local history in its own SQLite DB or JSONL files. Asking every tool for hooks/instrumentation would be brittle and invasive.

**Decision:** `SessionCollector` opens each store read-only (`SQLITE_OPEN_READONLY`, 1 s busy timeout), extracts thread/session title, workspace path, user prompts, and an outcome/preview snippet, and never writes to those files. Sessions are keyed and grouped by normalized workspace folder path; scratch/temp/home paths are mapped to unassigned (`__NO_PROJECT__`). T3 Code is treated as the primary source for cross-source deduplication.

**Consequences:**
- No setup per tool beyond having used it; missing tools are skipped.
- The queries depend on internal, undocumented schemas of other tools and will need occasional maintenance when those tools update.
- Some sources provide less detail (Antigravity has no prompt text; OpenCode uses user-message summary titles).
- The collector reads only the selected day's sessions (with per-session caps like `LIMIT 40`).

Details: [SESSION-SOURCES.md](SESSION-SOURCES.md).

---

## D-005 — Every AI output is a reviewable draft; nothing is auto-posted

**Status:** Accepted

**Context:** The on-device model is small and can mishear, over-summarize, or pick the wrong project. Logging wrong work items is worse than asking for one click.

**Decision:** `Organizer.organize` and `Organizer.digest` return `[Draft]`. All three entry points (voice panel, organize notes, session digest) show `DraftRow` lists where each row has an include checkbox, editable task text, a project menu (existing, suggested `New: <name>`, or another project), and a status menu. **Send** / **Log N** stays disabled while any included draft has neither a project nor a new project name. `AppStore.send` creates missing projects lazily and posts tasks; only after success does the digest record watermarks, and only after success does organize-notes mark imported lines as sent.

**Consequences:** Slower than full automation by one click, but wrong projects/tasks can be fixed before they reach the log. New projects created during send are immediately available to future LLM calls through `ProjectContext`.

---

## D-006 — Per-day watermarks plus normalized-text dedupe

**Status:** Accepted

**Context:** The digest runs on demand and again automatically at end of day. Without state, repeated pulls would re-draft everything or re-log the same tasks.

**Decision:**
- `DigestWatermarkStore` keeps `lastActivity` per session ID per day in `UserDefaults` (`digestSessionWatermarks`, last 14 days). Sessions at or before their watermark are marked `alreadyDigested` and excluded by default; incremental collectors start their message window at the watermark so updated sessions only supply new messages.
- `Organizer.digest` drops candidate tasks whose normalized alphanumeric text matches any of today's existing tasks or a draft produced earlier in the same run.
- **Re-fetch** (draft review, session list and empty state) calls `loadAndDigest(forceRescan: true, forceAll: false)`: it re-reads all four session stores from disk, respects watermarks, and redrafts, so new activity since the last pull shows up. **Re-digest All** (`forceAll: true`) additionally ignores watermarks. **Draft Tasks** in the Sessions list re-runs the LLM on just the currently included sessions without rescanning.

**Consequences:** Repeated pulls are cheap and non-duplicating. Watermark state is device-local, so a fresh Mac or wiped `UserDefaults` re-drafts the day. Duplicate detection is exact-after-normalization, so a reworded duplicate can still slip through. `DigestWatermarkStore.clear(for:)` is exposed via **Reset Today's Watermarks** in Settings → Digest.

---

## D-007 — Digest batches by workspace folder, capped per call

**Status:** Accepted

**Context:** A day of coding sessions can easily exceed the on-device model's usable context, and the output has to stay structured and reviewable.

**Decision:** `Organizer.digest` groups sessions by `folderKey`. Real folders run first (most recent activity first), unassigned sessions last. Each folder's sessions are split into batches of at most 4500 characters including the `Folder: <name> (<path>)` header; each batch gets one `LanguageModelSession` call asking for 1–3 tasks and merging work across tools on the same codebase. Unassigned sessions get one call each, asking for 0–2 tasks and choosing an existing project from the status summary or `NEW`.

**Consequences:** Bounded context per call and parallelizable in principle (currently sequential for progress reporting). A very active folder may produce several independent calls, each seen in isolation by the model.

---

## D-008 — Status-aware project context in digest prompts

**Status:** Accepted

**Context:** Project names alone (e.g. `Mobile App`, `Design System Tooling`) don't tell the model what the project is currently about, so mapping folder → project was guesswork.

**Decision:** `ProjectContext.build` summarizes every Daily Log project with today's status counts (e.g. `2 Completed, 1 In Progress`) and up to four distinct recent task snippets drawn from today plus the previous three days (`fetchRecentTasks(before:)`). Projects with recent activity are placed first; at most 20 projects are included. The summary block is injected into both the folder prompts and the unassigned prompts.

**Consequences:** Better project matching, especially for existing projects. Adds one API fetch per prior day (3 parallel requests) and some prompt length. Stale projects without recent tasks still appear, just later.

---

## D-009 — Voice capture: record fully, transcribe on stop, then organize

**Status:** Accepted

**Context:** The goal is to let the user ramble without watching a screen or dealing with partial results. Self-corrections ("actually no, make that…") need the full utterance to be handled properly by the LLM.

**Decision:** `SpeechRecorder` records a 16 kHz mono 16-bit PCM WAV to a temp file with `AVAudioRecorder` (with live metering), then transcribes the finished file with `SpeechAnalyzer` + `SpeechTranscriber` using the `.transcription` preset. Locale preference order: saved `speechLocaleID` → `language_region` regional variant → `Locale.current` → `en_US`; speech assets are installed on demand. The transcript goes to `Organizer.organize`, whose prompt strips fillers and honors self-corrections while keeping the speaker's phrasing. Two escape hatches exist: **Edit Text** stops and transcribes into an editable transcript without organizing, and **Back** returns to the transcript from the review list. The temp WAV is always deleted after transcription or cancel.

**Consequences:** No partial/streaming UI, but no pressure while speaking and the transcript can be fixed before extraction. Speech locale support depends on installed system locales listed in Settings.

---

## D-010 — Global hotkey through Carbon `RegisterEventHotKey`

**Status:** Accepted

**Context:** Voice capture must work while another app is focused. Media-key style or event-tap approaches need Accessibility permission.

**Decision:** Register a system-wide hotkey with Carbon's `RegisterEventHotKey` (default `⌥⇧Space`), which needs no Accessibility permission. The shortcut is recorded in Settings via a local `NSEvent` key monitor and stored as JSON in `UserDefaults` (`voiceHotKeyShortcut`). When the panel is already open: recording → stop & organize; other phases → bring the panel to front.

**Consequences:** Hotkey works in the background with minimal permissions. Recording UI requires at least one of Control/Option/Command (Shift-only shortcuts are rejected). Users with the default shortcut bound elsewhere will need to pick another.

---

## D-011 — Apple Notes import via AppleScript with a sent-line memory

**Status:** Accepted

**Context:** Some notes are already written in Apple Notes. Re-sending the whole note every day would duplicate lines.

**Decision:** `NotesImporter.unsentLines(noteNamed:)` runs `NSAppleScript` against Notes, finds the first note whose name matches the configured `noteName`, takes its `plaintext`, drops the title line, and filters out lines already present in `sentNoteLines` (normalized: trimmed, leading bullet characters stripped, lowercased). After a successful send, only imported lines still present in the note text are marked sent.

**Consequences:** Requires the Automation → Notes permission. Only the first matching note is read; checklists become plain lines. Removing a line from the note and adding it back won't re-import it because the normalized line stays in `sentNoteLines`. Clearing that `UserDefaults` key resets the memory.

---

## D-012 — Ad-hoc signed, non-sandboxed local build

**Status:** **Superseded** by [D-018](#d-018--build-time-xcconfig-identity-hardened-runtime-entitlements-and-dmghomebrew-packaging)

**Context:** The app reads other apps' session databases and drives Notes with AppleScript. Sandboxing would block that, and the initial build was a personal/team tool rather than an App Store product.

**Decision:** The original project used `CODE_SIGN_IDENTITY = "-"`, manual signing, `ENABLE_HARDENED_RUNTIME = NO`, no entitlements/sandbox, a custom `Resources/Info.plist` with `LSUIElement` and the Mic/Speech/AppleEvents usage strings, and a `build.sh` that built Release into `build/` with `DEVELOPER_DIR` defaulting to `/Applications/Xcode.app/Contents/Developer`, then copied `Daily Log.app` and optionally installed to `/Applications`.

**Consequences:** Local development was simple, but there was no Gatekeeper/notarization or install path for users without Xcode. D-018 keeps the app non-sandboxed while adding configurable build identity, Hardened Runtime entitlements, and DMG/Homebrew packaging.

---

## D-013 — Settings and small state in UserDefaults, secrets in Keychain

**Status:** Accepted

**Context:** The app needs to remember preferences, watermarks, and sent lines across launches with no database or migration layer.

**Decision:** Non-secret state lives in `UserDefaults.standard` under the app's bundle domain (`Bundle.main.bundleIdentifier`, `app.dailylog.mac` by default) with explicit keys listed in [ARCHITECTURE.md](ARCHITECTURE.md). Only auth credentials live in Keychain, stored per server profile (service = `Bundle.main.bundleIdentifier`, account = `profile.<profileUUID>`; see D-017). `AppStore` initializes settings with sensible defaults (`eodDigestEnabled = true`, 18:30 digest, 18:00 reminder time, hotkey on with `⌥⇧Space`).

**Consequences:** No schema/migration mechanism — renaming a key resets that setting. All state is per-user and local; resetting the domain clears watermarks and sent lines as well as settings (stored Keychain credentials are separate). Server profile definitions are non-secret and live in the same UserDefaults domain; changing the bundle identifier starts a fresh preferences domain and Keychain service.

---

## D-014 — Hardcoded API base URL

**Status:** **Superseded** by [D-017](#d-017--multi-profile-server-config-and-pluggable-auth)

**Context:** There was exactly one deployment of the task log site initially.

**Decision:** `APIClient.site` was the constant base URL for that single deployment; the menu footer "Open site" linked to `<site>/log`.

**Consequences:** Changing deployments or pointing at a staging server required a code change and rebuild. Acceptable while there was a single backend; replaced by per-profile server URLs, API prefixes, and optional `webURL` in D-017.

---

## D-015 — Digest project assignment is per entry, per folder call

**Status:** Open — known limitation, fix proposed but not implemented

**Context:** The digest runs each workspace folder's LLM call in isolation. In the current schema, every `Entry` repeats `project` (one of the existing project names, or `NEW`) and `newProjectName`. The folder prompt also tells the model to map the folder to the best matching existing project *"even if the folder name differs, e.g. repo folder vs product name"*.

Observed behavior: a new folder with no existing Daily Log project (e.g. a CLI project under `~/projects/cli-tool`) was mapped onto an unrelated existing project (`Design System Tooling`) because its sessions shared generic words like "config", "tokens", or "dashboard". Meanwhile an unassigned thread about the same CLI work ran in its own `__NO_PROJECT__` call and correctly proposed `NEW: acme-cli`. Because `__NO_PROJECT__` runs last and each call only sees projects already saved, the two could not converge on one new project. Tasks within one folder could also drift if the model chose different projects per entry.

**Current decision:** Leave as-is for now. Once the user fixes the dropdown in the review list (creates/selects the right project) and sends, the new project exists in `ProjectContext` on subsequent pulls and later folders can match it. This is a one-time correction per new project.

**Proposed fix (when this becomes annoying enough):**
1. **One project decision per folder.** Change the schema root for a folder to `{ project, newProjectName, entries: [{ task, status }] }` (or parse the folder-level choice once) so every draft from that folder shares one project.
2. **Stop forcing a match.** Soften or remove *"even if the folder name differs"*; instruct the model to pick `NEW` with the folder name unless an existing project's summary genuinely matches the work.
3. **Share proposed new projects across calls.** Accumulate new project names proposed by earlier folder calls and include them in later calls' schema/prompt so `~/projects/cli-tool` and an unassigned CLI thread can land under the same `New: …` project.
4. **Consolidate at the end.** Optional post-pass that merges drafts proposing equivalent new project names before review.

---

## D-016 — Repository layout by layer inside one synchronized target

**Status:** Accepted

**Context:** The initial code was 15 flat Swift files in `Sources/DailyLog`. Several models and shared views lived inside whichever file first needed them (`Draft`/`ProjectContext` in `Organizer.swift`, `WorkSession` in `SessionCollector.swift`, `DraftRow` in `OrganizeView.swift`, shared menus in `MenuContent.swift`).

**Decision:** Files are grouped under `App/`, `Models/`, `Services/`, and `Views/` within `Sources/DailyLog`. Models and reusable views were moved into their own files. The Xcode target uses `PBXFileSystemSynchronizedRootGroup`, so moving/adding files under `Sources/DailyLog` requires no `project.pbxproj` changes. Docs live in `docs/`, with `README.md` as the entry point and `AGENTS.md` for AI agents.

**Consequences:** Clearer ownership and easier navigation; any new `.swift` file in the folder is compiled automatically. The synchronized group means the folder structure *is* the Xcode group structure — don't expect per-file entries in the project file.

---

## D-017 — Multi-profile server config and pluggable auth

**Status:** Accepted

**Context:** The app originally targeted a single hardcoded deployment with one browser-cookie auth path and a 30-day client-side expiry assumption (D-003, D-014). Users need to point it at other self-hosted or hosted Daily Log servers, authenticate with bearer tokens, API key headers, session cookies, or no auth, and target other backends — including local or LAN servers — without rebuilding.

**Decision:**
- `Models/ServerConfig.swift` defines `ServerProfile` with `name`, `baseURL`, `apiPrefix` (default `/api`), optional `webURL`, `authMode`, and `customHeaders`.
- `AuthMode` is one of `.bearer`, `.apiKey(header:prefix:)`, `.cookie(name:sendOrigin:)`, or `.none`. For Daily Log API profiles, `APIClient` applies the active profile's base URL, API prefix, auth mode, and custom headers to every request; webhook profiles reuse `APIClient.applyAuth` for their auth mode and custom headers. Optional `webURL` drives the footer "Open Web" link when present.
- **Updated by D-020:** `ServerProfile` also carries `destinationKind`, `webhook`, `localFile`, `statusMapping`, and `customFields`. The server URL/API prefix/`webURL` fields apply only to profiles whose destination is Daily Log API; webhook profiles use configured webhook/read URLs, and Local files profiles use a local folder and no server or credential. Old profiles decode as Daily Log API profiles.
- Non-secret profile definitions persist in `UserDefaults`. Credentials live in Keychain under service `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default) and account `profile.<profileUUID>`.
- Auth expiration is server-driven: a `401` marks the session expired and prompts re-authentication. There is no client-side 30-day session lifetime heuristic.
- Local servers over `http://localhost:*` / LAN are permitted by `NSAllowsLocalNetworking` in `Resources/Info.plist`; remote servers remain HTTPS.
- Dedicated setup window (`ConnectionSetupView`) collects profile name, environment, Server URL, Auth Mode, optional API prefix / custom headers, and offers **Test Connection**; profiles can be managed and switched later in Settings → Connections or the popover footer.

**Consequences:** Users can add, test, and switch server profiles and work against any compatible backend. Existing single-cookie users configure the cookie auth mode once. Server configuration is now user-provided state instead of a constant, and `APIClient` builds headers per profile instead of hardcoding one cookie/origin. Other backends may differ in API prefix/headers and can run locally over HTTP during development. Supersedes D-003 and D-014.

---

## D-018 — Build-time xcconfig identity, Hardened Runtime entitlements, and DMG/Homebrew packaging

**Status:** Accepted

**Context:** The original build was ad-hoc signed with a hardcoded bundle identifier and no release packaging (D-012). That is convenient for local development but gives users without Xcode no install path and prevents distributing signed/notarized releases. The app still needs non-sandboxed access to other tools' session stores, Notes via AppleScript, and microphone/speech.

**Decision:**
- Build identity defaults live in `Config/Shared.xcconfig`, with a template `Config/Local.xcconfig.example` for local overrides (`Config/Local.xcconfig` is untracked). The default bundle identifier is `app.dailylog.mac`; signing identity/team settings can be overridden locally.
- `Resources/DailyLog.entitlements` keeps the app non-sandboxed and enables Hardened Runtime-compatible entitlements for `com.apple.security.device.audio-input` and `com.apple.security.automation.apple-events`.
- Distribution produces `Daily-Log-<version>.dmg`, `Daily-Log-<version>-macOS.zip`, and `.sha256` checksums via `scripts/package-dmg.sh` and publishes them on GitHub Releases. Users drag `Daily Log.app` to `/Applications`, or install via the Homebrew Cask in `Casks/daily-log.rb` / `scripts/install.sh`.
- Releases signed and notarized with an Apple Developer ID open directly. Unsigned/ad-hoc community builds require right-click → **Open** or clearing quarantine.
- GitHub Actions runs build/test in `.github/workflows/ci.yml` and builds/publishes release artifacts in `.github/workflows/release.yml`.

**Consequences:** Contributors get a zero-config local build with sensible defaults and can override identity via `Config/Local.xcconfig`; end users do not need Xcode. Signing and notarization require Apple Developer credentials in the release environment; without them builds remain unsigned/ad-hoc and hit Gatekeeper prompts. Non-sandboxed entitlements mean App Store distribution is not supported. Supersedes D-012.

---

## D-019 — Native Swift Testing suite with zero third-party dependencies

**Status:** Accepted

**Context:** The project had no automated test target; verification relied on a clean build and a manual GUI checklist, which is slow and easy to skip for configuration, formatting, parsing, and session-normalization logic. Adding an external test dependency is unnecessary because Apple's built-in `Testing` framework ships with Xcode.

**Decision:** Add a `DailyLogTests` target using Apple's built-in `Testing` framework (`@Test`, `#expect`), keeping zero third-party dependencies. `./build.sh --test` runs the suite, and `.github/workflows/ci.yml` runs build and tests in CI. The suite covers deterministic non-GUI logic without network, credentials, or Apple Intelligence; GUI, network, and on-device flows stay on the manual checklist in [DEVELOPMENT.md](DEVELOPMENT.md#manual-test-checklist).

**Consequences:** Contributors can run automated tests locally and in CI before manual checks. Automated coverage cannot replace the manual checklist for permissions, Apple Intelligence, server auth, and session collection against real local databases. The test target stays dependency-free and lightweight.

---

## D-020 — TaskDestination abstraction: canonical flat model with destination adapters

**Status:** Accepted

**Context:** The app originally assumed one backend (D-003, D-014) and then multiple Daily Log server profiles with pluggable auth (D-017), but every task operation still went straight through `APIClient`. Users want to log to destinations that are not the Daily Log REST API — arbitrary webhooks with their own payload shape, or local files with no server at all. A user-defined arbitrary schema sounds flexible, but the app depends on a stable task shape: the small on-device model extracts into a constrained `GenerationSchema`, the review UI edits task text/project/status, and day listing, completion toggles, project pinning, editing, deleting, and digest deduplication require two-way CRUD semantics.

**Decision:**
- Add `DestinationKind` (`.standardAPI`, `.webhook`, `.localFile`) to `ServerProfile`, along with destination configs, `statusMapping`, and `customFields`. Older saved profiles tolerate missing keys and decode as `.standardAPI` with empty fields (same account/UUID, so existing Keychain credentials keep working).
- Put a `TaskDestination` protocol between `AppStore` and storage. The protocol covers `verify`, explicit `sendTestPayload`, `identify`, projects CRUD/pin, and tasks list/create/update/delete, and exposes a `DestinationCapabilities` option set (`listTasks`, `editTasks`, `deleteTasks`, `listProjects`, `createProjects`, `pinProjects`, `identity`). `DestinationFactory` returns `StandardAPIDestination`, `WebhookDestination`, or `LocalFileDestination`.
- Keep one canonical flat model across the boundary: `Draft`/`NewTask`/`LogTask` carry task text, project id/name, one of five statuses, times, reference/comments, and flat `extras`. Destinations translate to their own wire/file shape and apply the profile's `StatusMapping`; unsupported operations throw `DestinationError.unsupported` and their capability is absent.
- `StandardAPIDestination` wraps the existing `APIClient` and preserves the Daily Log API wire format (with identity status mapping). `WebhookDestination` renders a user template and is write-only for task editing unless a read endpoint is configured. `LocalFileDestination` is ledger-backed and retains per-day Markdown/JSONL files; it refuses to modify or delete existing files it didn't create (Markdown needs front matter `daily-log: true`, JSONL needs a first-line JSON object with `"daily_log": true`, `id` and `task`).
- Gate the UI from capabilities: `TaskActionAvailability` hides toggle/rename/delete/pin/new-project controls, `DraftSendGate` blocks Send when included drafts lack a project or propose a new project the destination cannot create, and `IdentityLabel` shows the profile name instead of user details when `.identity` is absent. Sign-in/credential prompts depend on the profile's auth mode.
- **Why not an arbitrary user-defined schema:** the on-device model is small and has limited context; a dynamic nested schema for every destination would make extraction unreliable and prompt size unbounded. A generic two-way adapter would need per-destination schema introspection, type mapping, and a generic field editor across review/quick-add/edit/ledger, while project/status semantics drive every screen. A fixed canonical task plus capability flags and a small set of flat custom fields (D-022) covers the useful flexibility at a fraction of the surface.

**Consequences:** New destinations implement `TaskDestination`, add a `DestinationKind` case/factory arm and editor, and get capability-driven UI for free. Write-only destinations need the local ledger for listing/dedupe/projects (D-023). Webhooks cannot edit or delete tasks; Local files and the Daily Log API can. The Daily Log API request body is unchanged when status mapping is identity, and `NewTask` never serializes `extras`/`projectName`. Capability gating and destination behavior are covered by `DailyLogTests`.

**Open:** Additional destination kinds are not implemented. Arbitrary-schema adapters/plugins, importing a ledger from existing files (D-023), and webhook edit/delete templates (D-024) remain unimplemented ideas.

---

## D-021 — Status mapping instead of user-defined status sets

**Status:** Accepted

**Context:** Destinations may use their own status labels (for example `Done` or `Doing`), while the app's colors, completion semantics, digest prompts, default status, filters, and review menus are built around the five canonical `TaskStatus` values. Letting users define arbitrary status sets would ripple through the UI palette, the model schema, extraction prompts, project context summaries, and ledger semantics.

**Decision:** Keep the five canonical statuses (`Not Started`, `In Progress`, `Tomorrow`, `Completed`, `Blocked`) inside the app. Add `StatusMapping` on every profile: a dictionary keyed by canonical raw value mapping to an optional destination label. Missing/blank entries use the canonical label (the editor shows this as `isIdentity` with a **Reset** action). Outgoing values are mapped at every destination boundary (Daily Log API `POST`/`PATCH`, webhook `{{status}}`, Markdown/JSONL status text); incoming Daily Log API and webhook-read labels are matched case-insensitively back to canonical values, with unknown labels passed through unchanged. `LocalLedger` always stores canonical statuses, so completion toggles and file checkboxes remain canonical while the rendered label is mapped.

**Consequences:** Servers and endpoints using custom status words can be integrated without changing app logic, and the mapping is per profile. A destination cannot define new statuses with their own colors or completion behavior; anything outside the five canonical values maps back as an unknown label and `TaskStatus(raw:)` treats it as `Not Started` in the UI until mapped. Mapping edits affect future sends and renderings; existing ledger values stay canonical.

**Open:** User-defined status sets with custom colors/semantics are not implemented.

---

## D-022 — Custom fields: flat, max 3, not sent to the Daily Log API

**Status:** Accepted

**Context:** Users may want a little extra detail on each task (for example a category or tags) that the fixed Daily Log schema doesn't carry. A full user-defined schema would stress the small on-device extraction model, expand the review UI, and require arbitrary type handling. The Daily Log API's `NewTask` shape must also stay backward compatible for existing servers.

**Decision:** Add `CustomFieldDef` to profiles, capped at **3 flat fields**. Each field has a normalized key (lowercase letters, digits, underscore; blank/reserved/duplicate keys dropped), a label (defaults to the key), optional options (comma-separated, up to 12 unique options makes it a choice field; an explicit `none` sentinel is offered to the model), and an optional default. Reserved keys (`task`, `project`, `project_id`, `status`, `date`, `start_time`, `end_time`, `reference`, `comments`, `entries`) are rejected. Values are whitespace-collapsed and capped at 80 characters; choices resolve case-insensitively to the canonical option spelling, with missing/blank/`none`/unrecognized values falling back to the default when one exists.

Custom fields flow through the on-device extraction schema and prompt in `Organizer.organize` and `Organizer.digest`, into `Draft.extras`, in `DraftRow` review controls, into webhook `{{key}}` tokens, and into Markdown/JSONL file output. Quick add and Shortcuts fill non-empty defaults. `AppStore.send` drops values for fields the profile no longer defines and blank entries. `NewTask`'s `CodingKeys` intentionally omit `extras` (and `projectName`), so they are **never** serialized to the Daily Log API.

**Consequences:** Users get structured extra detail without changing API compatibility or adding arbitrary schemas. Custom-field values are only visible in Daily Log, webhooks, and local files — a Daily Log API backend never receives them. Each field adds schema properties and prompt lines, so the cap of 3 keeps on-device extraction reliable. Removing or renaming a field drops stale values at profile normalization/send time.

**Open:** More than 3 fields, nested/typed fields, and sending custom fields to the Daily Log API are not implemented.

---

## D-023 — Local ledger for write-only destinations and local files

**Status:** Accepted

**Context:** A webhook without a read endpoint and the Local files destination cannot be queried back as a task database, yet the app still needs a source of truth for the day list, project menus, target selection, completion/editing (Local files), digest deduplication, and reminders. Adding a database dependency would conflict with the zero-dependency, simple-state approach (D-013, D-019).

**Decision:** Add `LocalLedger`, an actor per profile that stores `[LogTask]` and `[Project]` as JSON at `Application Support/<bundle id>/ledger/<profile UUID>.json`, written atomically and created lazily. Instances are shared per (profile, directory) through `LocalLedger.shared` via a lock-protected registry so overlapping destinations serialize through one actor instead of saving stale snapshots; each mutation rolls back in memory if its save fails, and an undecodable ledger file is moved aside to `<profile UUID>.corrupt-<timestamp>.json` (never deleted) before starting empty. `LocalFileDestination` uses the ledger as its task/project store and mirrors each day into one Markdown or JSONL file on every create/update/delete (removing the day file when the last task is deleted); create/update/delete snapshot the affected ledger record and restore it if the file write fails, surfacing an io error mentioning local history may be out of sync if the rollback itself fails. `WebhookDestination` uses the ledger for projects and, when no read config is present, for `tasks(date:)`; tasks are added to the ledger only after the webhook send succeeds. With a read endpoint, `tasks(date:)` seeds configured and discovered project names into the ledger before resolving project ids, and a delivered webhook task whose ledger save fails still returns the in-memory task with a warning instead of failing the send. A webhook with a read endpoint lists tasks from the read endpoint while still keeping created projects in the ledger. Deleting a profile deletes its Keychain credential and ledger file and evicts the shared instance.

**Consequences:**
- Write-only destinations get a working day list, project menus/creation/pinning, reminders, and digest dedupe against tasks Daily Log itself created.
- **Known limitation:** tasks created or edited outside Daily Log are not seen — another client writing to the same webhook, a webhook endpoint that changes remotely, or edits made directly to a Local files day file are outside the ledger. Local files rewrites the day file from the ledger on the next change, so external file edits are overwritten (and Daily Log still refuses files it never created). A fresh Mac starts with an empty ledger, and deleting the ledger re-lists nothing from the destination. Digest dedupe against write-only webhooks only knows what this Mac logged.
- **Known limitation:** two Local files profiles pointing at the same folder are not isolated — they share and overwrite the same day files (last writer wins). This is not fixed; use a separate folder per profile.
- The ledger lives outside UserDefaults, so `defaults delete <bundle id>` does not clear it; delete the profile (or the ledger file) to reset it. After deleting the ledger on a write-only destination, previously created tasks are no longer listed because the destination cannot return them.

**Open:** Importing a ledger from existing Markdown/JSONL/remote data, merging read-endpoint tasks with local ledger entries, per-profile subfolders for shared Local files folders, and syncing ledgers across Macs are not implemented.

---

## D-024 — Webhook template tokens, JSON-literal expansion, and cross-origin redirect refusal

**Status:** Accepted

**Context:** Webhook endpoints accept different payload shapes. Substituting task text directly into JSON can break the document or allow quotes/newlines to inject structure, while following arbitrary redirects could leak `Authorization`, `Cookie`, API keys, or custom headers to another host. The app needs a template language simple enough to validate in the editor and safe enough to send blindly to a user-configured URL.

**Decision:**
- `WebhookConfig` stores URL (tokens allowed), method (default `POST`), content type (default `application/json`), body template (default JSON object with task/project/status/date/start_time/end_time), optional project names offered in review UI, and an optional `WebhookReadConfig` (read URL, method default `GET`, dot-path `itemsPath`, and keys for `id`/`title`/`status`/`project`). No read config means write-only.
- `TemplateRenderer` supports `{{task}}`, `{{project}}`, `{{project_id}}`, `{{status}}`, `{{date}}`, `{{start_time}}`, `{{end_time}}`, `{{reference}}`, `{{comments}}`, plus `{{<normalized key>}}` for each custom field. URL token values are percent-encoded; literal URL text is untouched.
- Body rendering depends on content type: JSON content types expand every token to a **complete JSON string literal** (surrounding quotes included, with quotes/backslashes/control characters and non-ASCII escaped), form-urlencoded content types percent-encode values, and other content types insert raw values. Validation reports unknown tokens, tokens placed inside quoted JSON strings, and templates whose sample render is not valid JSON. `{{status}}` uses the profile's status mapping; `{{project}}` falls back to the ledger project name when `projectName` is empty.
- `WebhookDestination` uses an ephemeral `URLSession` (no cookie storage, no cache) with a redirect delegate that only follows same-origin redirects (matching scheme, host, and effective port) and refuses cross-origin redirects by cancelling the redirect. Auth headers are applied with `APIClient.applyAuth`, so webhook auth credentials live in Keychain exactly like API profiles. Every send validates the credential, webhook URL, method and body template first (throwing `DestinationError.invalidConfiguration` with the first problem), and custom-field tokens are rendered without re-applying defaults so an explicit "None" chosen in review stays empty. **Test Connection** validates configuration (and the read endpoint when configured) without sending a task; **Send test payload** is an explicit button that sends one clearly marked sample (`Daily Log test — safe to ignore`) and does not save it to the task list.

**Consequences:** Users can target JSON, form, or plain-text endpoints without code changes, and JSON values can't break out of their string context. JSON templates must write tokens unquoted (`{{task}}`) and only produce string-typed token values; validation surfaces mistakes before sending. Webhook requests never forward credentials across origins, and same-origin redirects still work. Write-only webhooks remain unable to edit/delete tasks even though auth/read support exists.

**Open:** Webhook update/delete templates, non-string/nested JSON token expansion, and GraphQL-style body generation are not implemented.

---

## D-025 — Credential-free profile file export/import with a confirmation sheet

**Status:** Accepted

**Context:** Teams want to share connection setups (server URL, auth mode and header names, webhook template, status mapping, custom fields) instead of retyping them on every Mac. A shared configuration file must not leak secrets, and importing it must not silently activate a profile or send tasks to an address the recipient hasn't reviewed.

**Decision:**
- Export/import a JSON `.dailylog` file (format `dailylog.profile`, version 1: envelope `format`, `version`, `exportedAt`, `profiles[]`) implemented as a pure core in `Models/ProfileExchange.swift`, documented in [PROFILE-FORMAT.md](PROFILE-FORMAT.md). Exports are pretty-printed sorted-keys JSON.
- **Credential-free export:** Keychain credentials, profile IDs, ledger/tasks, settings, and destination-irrelevant fields are never exported. Local-file home paths are abbreviated to `~`. Custom header values whose names contain `authorization`, `cookie`, `token`, `secret`, `key`, `password`, `auth`, `session`, or `credential` are exported blank (`ProfileExchange.isSensitiveHeader`), while name and enabled flag are kept.
- **Import validation:** `ProfileExchange.preview` parses and validates without touching Keychain, UserDefaults, or the network; enforces limits (`maxFileBytes` 1,000,000; `maxProfiles` 50; `maxHeaders` 20; `maxNameLength` 80; `maxTemplateLength` 20,000; `maxProjectNames` 50; custom fields max 3), rejects foreign/empty/newer files and unknown destination/auth modes, requires valid `http(s)` URLs for API/webhook and an absolute (or `~/`) folder for local files, sanitizes status mappings and custom fields, skips invalid headers with warnings, assigns fresh UUIDs to accepted profiles, and renames duplicate names with ` (2)`, ` (3)`.
- **Confirmation sheet as trust boundary:** `Views/Destinations/ProfileImportSheet.swift` shows the notice "Only import files from people you trust. These profiles will send your tasks to the addresses shown.", one card per accepted profile from `Models/ProfileImportSummary.swift` (destination kind, host/folder without URL query strings or user info, auth display name, header names only, custom-field labels, status mapping, warnings, blanked-header "Needs a value: …", credential reminder), an include checkbox per profile (default on), a collapsed **Skipped (N)** section with rejection reasons, and Cancel / **Import N Profiles**. Nothing is saved until the user confirms.
- **UI entry points:** Settings → Connections adds **Export…** (selected saved profile), **Export All…**, **Import…**, and accepts dropped `.dailylog`/`.json` file URLs (`ProfileFilePanels` handles save/open panels, extension checks, `maxFileBytes` pre-read size check, atomic writes, and error alerts). On confirm, included profiles are saved with `store.saveProfile(profile, credential: nil, makeActive: false)`, except the first imported profile becomes active when there were no profiles before; the first imported profile is selected in the editor with a one-line hint if it needs a credential or blank header values. Connection Setup adds **Import profile file…**: all included profiles are saved inactive and the first is loaded into form state (credential blank) so the user can paste a credential (if needed) and press **Test Connection** / **Save & Connect**; local-files (and no-auth) profiles need no credential and are valid immediately. `ProfileExchangeError` messages use `localizedDescription`.

**Consequences:**
- Recipients get the setup without secrets, must enter their own credential, and must review where each profile sends before confirming. Imported profiles keep their own Keychain accounts because profile IDs are fresh; duplicate names are suffixed.
- The sensitive-header heuristic is name-substring based: it can blank harmless headers (for example names containing `key` or `auth`) and cannot detect secrets in non-matching header names, URLs/query strings, webhook templates, project names, or folder paths. Exporters must inspect files before sharing (the save panel message says so), and importers fill in any blanked values.
- Importing cannot activate, send, or write Keychain without confirmation; no auto-connect happens, and no network request is made during preview/import.

**Open:** Registering the `.dailylog` document type in `Info.plist` for double-click/Open With; a `dailylog://` import link; managed/MDM default profiles; signed profile files.

---

## D-026 — Remove the Experiment environment marker

**Status:** Accepted

**Context:** `ServerProfile.environmentKind` (`.standard` / `.experiment`) marked a profile as an experimental backend with a flask menu bar icon, an `EXPERIMENT` label, an Environment picker, and a `+ Experiment` preset. It added UI and file-format surface without changing behavior: `apiPrefix`, `customHeaders` and auth modes already cover any backend, and the marker was specific to one deployment's workflow.

**Decision:** Remove `EnvironmentKind`, the `environmentKind` profile field, the `EnvironmentLabel` view, the Environment pickers in Setup and Settings, the `+ Experiment` preset and the flask icon. Profiles are identified by name and destination kind only. The `environment` key is no longer written to `.dailylog` files.

**Consequences:**
- Older saved profiles that contain `environmentKind`, and older `.dailylog` files that contain `environment`, still load: the unknown key is ignored (covered by tests) and the value is dropped on the next save.
- The menu bar icon no longer varies by profile; it only reflects whether setup is needed and whether today has tasks.
- Profile names are the only way to distinguish a production profile from a test one.

