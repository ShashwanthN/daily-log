<div align="center">

# Daily Log

**Log your workday from the menu bar — by typing, talking, or letting your coding sessions write the draft.**

A native macOS app that turns quick notes, voice rambles and local AI coding sessions into reviewable task entries with on-device Apple Intelligence, then delivers them to **a Daily Log API, any webhook, or plain Markdown/JSONL files**.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Swift 5](https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white)
![Dependencies: none](https://img.shields.io/badge/dependencies-none-2ea44f)
![On-device AI](https://img.shields.io/badge/AI-on--device%20only-blueviolet)
![License: MIT](https://img.shields.io/badge/license-MIT-blue)

</div>

- **Nothing leaves your Mac unless you send it.** All language and speech work runs on-device (`FoundationModels`, `SpeechAnalyzer`). Every AI result is a draft you review first.
- **Bring your own backend, or none.** Post to a Daily Log API, fire a JSON webhook into Linear/Notion/n8n/your own service, or just write `2026-01-15.md` files into an Obsidian vault.
- **Zero third-party dependencies.** SwiftUI, Apple frameworks and Apple's `Testing` framework only.

**Contents:** [Quick start](#quick-start) · [Architecture at a glance](#architecture-at-a-glance) · [Features](#features) · [Requirements](#requirements) · [Install](#install-on-mac-no-xcode-required) · [Build](#build-from-source-contributors) · [Destinations](#destinations) · [Share a setup with your team](#share-a-setup-with-your-team) · [Using it](#using-it) · [Project layout](#project-layout) · [Privacy](#data-and-privacy) · [Docs](#documentation)

## Quick start

1. **Get the app** — build and install it with `./build.sh --install` (needs Xcode with the macOS 26 SDK), or download the DMG from GitHub Releases once one is published.
2. **Pick where tasks go** — on first launch choose **Local files** for a zero-server start (it suggests `~/Documents/Daily Log`), or choose **Daily Log API** / **Custom webhook** and fill in the URL and credential. Press **Test Connection**, then **Save & Connect**.
3. **Log something** — click the cup icon and type a task, or press `⌥⇧Space` and talk. Review the drafts, press **Log**.

## Architecture at a glance

```mermaid
flowchart LR
    subgraph capture [Capture]
        Q[Quick add]
        V[Voice]
        N[Notes]
        S[Coding sessions<br/>T3 Code · Claude Code · OpenCode · Antigravity]
    end
    V --> O
    N --> O
    S --> O
    O[Organizer<br/>on-device Apple Intelligence] --> R[Review drafts<br/>edit · re-project · re-status]
    R -- you press Send --> D{{TaskDestination}}
    Q --> D
    D --> A[Daily Log API]
    D --> W[Custom webhook<br/>JSON template]
    D --> L[Local files<br/>Markdown / JSONL]
    W -.-> G[(Local ledger)]
    L -.-> G
```

**Design in four rules** (the full list is the invariants section of [AGENTS.md](AGENTS.md)):

| Rule | What it means in the code |
|---|---|
| **Review before send** | `Organizer` only returns `[Draft]`. Only the user's Send/Log action reaches a destination. |
| **One boundary for every backend** | All task I/O goes through the `TaskDestination` protocol and a `DestinationCapabilities` set; the UI hides controls a destination can't perform. |
| **On-device and read-only** | No cloud LLM, no telemetry. Other tools' session stores are opened read-only; the only network traffic is the endpoints you configure. |
| **Secrets only in Keychain** | Tokens, API keys and cookies never touch UserDefaults, the ledger, logs or docs. |

| Layer | Responsibility | Where |
|---|---|---|
| Views | Menu bar popover, setup window, voice panel, review lists, settings | `Sources/DailyLog/Views/` |
| State | `AppStore` — one `@MainActor @Observable` owner of session, projects, tasks, digest | `Services/AppStore.swift` |
| Intelligence | Notes/voice/sessions → `[Draft]` with schema-constrained on-device generation | `Services/Organizer.swift`, `SessionCollector.swift`, `SpeechRecorder.swift` |
| Destinations | Protocol, factory, Daily Log API / webhook / local-file implementations, template renderer, ledger | `Services/Destinations/` |
| Models | Profiles, destination config, status mapping, custom fields, capability gating | `Sources/DailyLog/Models/` |

More depth: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (components and data flows) · [docs/DECISIONS.md](docs/DECISIONS.md) (why it's built this way) · [DESIGN.md](DESIGN.md) (visual system).

## Features

- **Pluggable destinations** — every profile targets one of three destinations: **Daily Log API** (the full read/edit/delete REST API), **Custom webhook** (sends each task with a `{{token}}` body template, write-only unless you configure a read endpoint), or **Local files** (zero-server, one Markdown or JSONL file per day). The UI hides controls the active destination cannot do.
- **Status mapping & custom fields** — map the five Daily Log statuses to a destination's own labels, and define up to 3 flat custom fields that feed on-device extraction, review rows, webhook tokens, and file output (never the Daily Log API body).
- **Quick add** — type a task in the menu bar, pick a project (or create one inline via **New Project…**), done. Where the destination supports editing, check off completion, double-click or click the edit button to rename, click the status label to change status, delete via hover or right-click, or right-click a project heading to pin/unpin.
- **Voice to tasks** — press the global shortcut (default `⌥⇧Space`), ramble, stop. The app transcribes on-device, strips filler words, and turns the speech into editable task drafts. You can also edit the transcript before organizing.
- **Organize notes** — paste or type rough notes (or import new lines from an Apple Note) and turn them into task drafts.
- **Coding session digest** — collects today's sessions from **T3 Code**, **Claude Code**, **OpenCode**, and **Antigravity** (read-only), groups them by workspace folder, and drafts tasks per folder using your existing projects' current status as context. Runs on demand, or automatically at the end of the day.
- **Review before send** — nothing is posted or written to a destination until you press **Log** / **Send**. Every draft can be edited, re-assigned to a project, re-statused, given custom-field values, or unchecked.
- **Profiles** — each profile stores a name, destination kind, destination settings, optional status mapping and custom fields, and (for server/webhook destinations) auth mode, custom headers, and an environment marker (**standard** or **experiment**, shown with a flask icon and `Experiment` badge). Local servers over `http://localhost:*` / LAN are supported.
- **Share a setup with your team** — export the selected profile or all profiles to a credential-free `.dailylog` file and import it on another Mac from Settings → Connections or the first-run setup window. A confirmation sheet shows where each profile sends and what needs a value before anything is saved. See [docs/PROFILE-FORMAT.md](docs/PROFILE-FORMAT.md).
- **First-run setup** — dedicated setup window (`ConnectionSetupView`) picks the destination kind and prompts for the matching fields (server URL/auth, webhook URL/template, or local folder/format), allows **Import profile file…**, **Test Connection**, and saves into a profile.
- **Reminders** — optional daily reminder if nothing is logged, and an end-of-day digest notification.
- **Shortcuts / Spotlight** — an "Add Task" App Intent (`Add task in Daily Log`); it needs an existing project unless the destination allows creating one.
- **Native fit** — menu bar only (no Dock icon), global hotkey, launch at login, Keychain-stored credentials, notifications.

## Requirements

- macOS 26 or later (deployment target is `26.0`).
- **Apple Intelligence enabled** in System Settings → Apple Intelligence & Siri for voice transcription, note extraction, and session digests. Those features rely on on-device system models (`SpeechAnalyzer` / `SpeechTranscriber` and `FoundationModels`); quick add, editing, and local files work without them.
- A destination to log to:
  - a compatible Daily Log API server and credentials for the auth mode you select (Bearer token, API key header, session cookie, or none), or
  - a custom webhook endpoint (and optional read endpoint), or
  - **no server at all** — use the **Local files** destination and choose a folder.
- To build from source: Xcode with the macOS 26+ SDK. `build.sh` uses `/Applications/Xcode.app` by default; override with `DEVELOPER_DIR` if Xcode is elsewhere.
- Optional: the four coding tools installed locally for session digest (each is detected independently; missing ones are simply skipped).

## Install on Mac (no Xcode required)

1. Download `Daily-Log-<version>.dmg` from GitHub Releases and drag `Daily Log.app` to `/Applications`. You can also install via the Homebrew Cask in [`Casks/daily-log.rb`](Casks/daily-log.rb) or run [`scripts/install.sh`](scripts/install.sh).
2. Launch Daily Log. First-run onboarding prompts for a destination and its details:
   - **Daily Log API** — profile name, environment, **Server URL** (required), **Auth Mode** (Bearer token, API key header, session cookie, or none) with the matching token/key/cookie field, optional **API prefix** (defaults to `/api`) and **custom headers**,
   - **Custom webhook** — profile name, environment, webhook URL, method, content type, body template, optional projects/read endpoint, and optional auth mode/headers,
   - **Local files** — profile name, folder (defaults to `~/Documents/Daily Log`), format (Markdown or JSONL), file-name template, group-by-project toggle. No server or credentials needed.
   - Every destination also lets you set **Status Mapping** and **Custom Fields**.
   - **Test Connection** checks the configuration before saving (identity for the API, validation and optional read endpoint for a webhook, folder writability for local files).
3. **Gatekeeper:** releases signed and notarized with an Apple Developer ID open directly. Unsigned or ad-hoc community builds require right-click → **Open** on first launch, or clearing the quarantine attribute:

   ```sh
   xattr -dr com.apple.quarantine "/Applications/Daily Log.app"
   ```

## Build from source (contributors)

```sh
./build.sh                 # Release build → build/Daily Log.app
./build.sh --install       # build, copy to /Applications, relaunch
./build.sh --test          # run the DailyLogTests suite
./scripts/package-dmg.sh   # build and package Daily-Log-<version>.dmg + -macOS.zip + .sha256
```

Build identity defaults live in [`Config/Shared.xcconfig`](Config/Shared.xcconfig) (bundle identifier `app.dailylog.mac` unless overridden). For local overrides, copy [`Config/Local.xcconfig.example`](Config/Local.xcconfig.example) to `Config/Local.xcconfig` and adjust signing/identity values there; keep the local file untracked.

Open in Xcode: `open DailyLog.xcodeproj`, scheme **DailyLog**, Run. The app is a menu bar app (`LSUIElement`), so it has no Dock icon or main window at launch — look for the cup icon in the menu bar.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the contributor workflow and [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for build details, packaging, permissions, debugging, and the manual test checklist.

## Destinations

A profile's destination is the `DestinationKind` in `Sources/DailyLog/Models/Destination.swift`.

| Destination | What it does | Edits/deletes | Projects | Identity | Network |
|---|---|---|---|---|---|
| **Daily Log API** | Full REST read/edit/delete against a Daily Log server, unchanged `snake_case` wire format | Yes (edit, toggle, rename, delete) | List, create, pin | Yes (`/whoami` / `/auth-me`) | Profile base URL (optional `webURL` is only a link) |
| **Custom webhook** | Sends each task with your body template; lists tasks from an optional read endpoint, otherwise from the local ledger | No — read-only rows (status chip, no completion toggle/rename/delete); New Project still works in the ledger | From profile project names + ledger; create, pin | No (footer shows profile name) | Webhook URL + optional read URL |
| **Local files** | Zero-server: tasks/projects live in the local ledger and each day is rewritten to one Markdown or JSONL file | Yes (edit, toggle, rename, delete rewrite the day file) | From ledger; create, pin | No (footer shows profile name) | None |

### Custom webhook

- **Webhook URL** (tokens are expanded, e.g. `{{date}}`), **method** (editor offers `POST`, `PUT`, `PATCH`), **content type** (`application/json`, `application/x-www-form-urlencoded`, `text/plain`), and a **body template**.
- **Projects** entered in the profile are offered in review/add menus; newly created projects are stored in the local ledger.
- **Read existing tasks** is optional and off by default (write-only). When enabled, configure a read URL (`{{date}}` supported), method (`GET`/`POST`), dot-path `itemsPath` to the item array (empty = response root), and the keys for `id`, `title`, `status`, and `project`. Projects can be a string or an object with `name`; configured project names and names discovered in read responses are seeded into the ledger so listed tasks always resolve a stable project id. A successful read response must be JSON; each item needs an `id`. Read tasks are deduplicated against today's tasks and shown in the day list; without a read endpoint, the ledger powers the day list and digest dedupe.
- **Test Connection** validates the URL/template/read settings (and fetches today's read tasks if configured) without sending a task. **Send test payload** is an explicit button that sends one clearly marked sample (`task: "Daily Log test — safe to ignore"`, project `Daily Log`); it is not saved to your task list.
- **Tokens:** `{{task}}`, `{{project}}`, `{{project_id}}`, `{{status}}`, `{{date}}`, `{{start_time}}`, `{{end_time}}`, `{{reference}}`, `{{comments}}`, plus `{{<key>}}` for each custom field. `{{status}}` uses the profile's status mapping. Custom-field defaults are applied at extraction and quick add; an explicit **None** chosen in review is sent as `""`, not replaced with the default. If the webhook accepts a task but the local ledger can't record it, the send still succeeds and a one-line warning appears instead of inviting a duplicate retry. URL tokens are percent-encoded.
- **JSON templates:** tokens expand to a complete, escaped JSON string literal (including the surrounding quotes), so write `{{task}}`, not `"{{task}}"`. The configured template is validated for unknown tokens, tokens inside quoted strings, and invalid rendered JSON before every send (and by **Test Connection**), so a mis-quoted template never produces a malformed body; the first problem is shown as an error. For form-urlencoded content types values are percent-encoded; otherwise they are inserted raw.
- **Redirects:** webhook requests use an ephemeral session (no cookies or cache) and refuse redirects to a different origin (scheme, host, and effective port) so auth and custom headers are never forwarded to another host.

Minimal template (this is also the default):

```json
{
  "task": {{task}},
  "project": {{project}},
  "status": {{status}},
  "date": {{date}},
  "start_time": {{start_time}},
  "end_time": {{end_time}}
}
```

### Local files

- **Folder** is tilde-expanded, created on first write, and **Format** is `Markdown (.md)` or `JSON Lines (.jsonl)`. **File Name Template** defaults to `{{date}}` (expands to `yyyy-MM-dd`); path separators, `..`, newlines, and leading/trailing dots are stripped/cleaned before writing, and the file always stays inside the configured folder. **Group by project** applies to Markdown only.
- **Markdown file rules:**
  - Starts with front matter:
    ```markdown
    ---
    daily-log: true
    date: 2026-01-15
    tasks: 2
    ---
    ```
  - With **Group by project** on: a `## <Project>` heading per group (tasks with no project use `## No Project`) followed by task lines.
  - Each task line looks like `- [ ] Task text — _In Progress_ (09:00–10:00) · category: Internal`; `[x]` is used when the canonical status is Completed; times appear when either start or end is set; custom fields appear as `· key: value` when non-empty. Newlines in text are flattened to spaces.
  - Because Daily Log keeps canonical statuses in its ledger, changing the **Status Mapping** rewrites the visible label on the next day-file write.
- **JSONL file rules:** one JSON object per line whose first key is `"daily_log": true` (boolean), followed by `id`, `project`, `project_id`, `date`, `task`, `status` (mapped label), `start_time`, `end_time`, then each custom field key. Every value except `daily_log` is a JSON string; empty fields are `""`. Grouping is not applied.
- **Ownership:** Daily Log refuses to overwrite or delete an existing file it didn't create. A Markdown file is recognized as owned when its front matter contains `daily-log: true`; a JSONL file is recognized when its first line is a JSON object with `"daily_log": true`, `id` and `task`. When all tasks for a day are deleted, the day file is removed. External edits to these files are not imported back into the ledger; the next Daily Log write rebuilds the file from the ledger.
- **Local history:** tasks and projects are stored in the per-profile local ledger at `~/Library/Application Support/<bundle id>/ledger/<profile UUID>.json` (created on demand; removed when the profile is deleted). The ledger is the source of truth for the day list, editing, completion toggles, project menus, and digest deduplication. An undecodable ledger file is moved aside to `<profile UUID>.corrupt-<timestamp>.json` instead of being overwritten.
- **Shared folders (known limitation):** two **Local files** profiles pointed at the same folder are not isolated — they write the same day files, so the last writer wins. Use a separate folder per profile.

### Status mapping

Every profile can map the five canonical statuses (`Not Started`, `In Progress`, `Tomorrow`, `Completed`, `Blocked`) to destination labels. A blank row uses the canonical label. Outgoing values (Daily Log API `POST`/`PATCH` status, webhook `{{status}}`, file status text) use the mapped label; incoming statuses from a Daily Log API response or webhook read endpoint are mapped back case-insensitively to the canonical status, and unrecognized labels pass through unchanged. The editor has a **Reset** action to restore canonical labels.

### Custom fields

Up to **3** flat custom fields per profile. Each has a label, a key (lowercase letters, digits, underscore; auto-derived from the label for new fields until edited, while existing saved keys stay fixed; reserved keys like `task`, `project`, `status`, `date`, `entries` are rejected), optional comma-separated options (makes it a choice field, up to 12 options), and an optional default. Values are whitespace-collapsed and capped at 80 characters. Custom fields are injected into the on-device extraction schema and prompts, editable in `DraftRow` review rows, available as `{{key}}` webhook tokens, and written to Markdown/JSONL output. They are **never** sent in the Daily Log API request body. Quick add and Shortcuts fill defined defaults automatically.

Invalid or duplicate field keys, mismatched defaults, extra options over the cap, and invalid webhook templates block Save/Connect, Test Connection and Send test payload; the first reason appears next to the disabled buttons.

## First-run setup

1. Launch the app (menu bar icon appears: `cup.and.saucer` / `cup.and.saucer.fill` for standard profiles, `flask` / `flask.fill` for experiment profiles, `exclamationmark.circle` when setup is incomplete or a session expired).
2. Complete connection setup: choose the **Destination** (Daily Log API, Custom webhook, or Local files). Fill the matching fields:
   - **Daily Log API:** profile name, environment, server base URL, auth mode (Bearer token, API key header, session cookie, or none), optional API prefix / web URL / custom headers under **Advanced & Experiment Options**.
   - **Custom webhook:** profile name, environment, Webhook URL/method/content type/template, optional projects and read endpoint, auth mode/credential, custom headers.
   - **Local files (zero-server):** profile name, folder (or **Choose…** / **Use Suggested Folder**), format, file-name template, group-by-project toggle. No auth is required.
   - Optionally define **Status Mapping** and **Custom Fields** for any destination, or click **Import profile file…** to load profiles from a `.dailylog`/`.json` file into the form (confirm in the sheet, enter your credential, then **Test Connection** and **Save & Connect**). You can add or switch profiles later in Settings or the popover footer.
3. Grant permissions when prompted:
   - **Microphone** and **Speech Recognition** on first voice capture.
   - **Automation → Notes** the first time you use *Import from Notes*.
4. Make sure Apple Intelligence is on, otherwise voice/organize/digest actions are disabled or report `Apple Intelligence is off`.

## Share a setup with your team

Profiles can be shared as `.dailylog` files (JSON; `.json` is also accepted on import):

- **Export** — in **Settings → Connections**, **Export…** exports the selected saved profile and **Export All…** exports every profile. The save panel writes a file whose name is derived from the profile name(s), with the reminder "This file contains no credentials, but check it before sharing it publicly."
- **Import** — use **Import…** in Settings → Connections, drag a `.dailylog` or `.json` file onto the Connections tab, or use **Import profile file…** in the first-run setup window. A confirmation sheet lists each profile (destination kind and host/folder, auth mode, custom header names, custom fields, status mapping, warnings) with an include checkbox, a collapsed **Skipped (N)** section for rejected entries, and the notice "Only import files from people you trust. These profiles will send your tasks to the addresses shown." Nothing is saved until you press **Import N Profiles**.
- **No credentials are exported.** Keychain credentials (Bearer tokens, API keys, cookies) and profile IDs never leave the Mac. Custom header values whose names contain fragments such as `authorization`, `token`, `secret`, `key`, or `cookie` are blanked on export and reported as "Needs a value: …" on import; check the file before sharing it, since the heuristic is name-based only.
- **After import**, profiles get fresh IDs and duplicate names get a numeric suffix. Credentials are not imported — enter your own and press **Test Connection**. Importing never sends tasks or writes the Keychain.

The full format, validation rules, limits, and examples are in [docs/PROFILE-FORMAT.md](docs/PROFILE-FORMAT.md).

## Using it

| Where | What |
|---|---|
| Menu bar header | `‹` / `Today` / `›` day navigation · `EXPERIMENT` label (when active) · monochrome mic · terminal · sparkles · gear |
| Add bar | Type a task, press Return. The project menu remembers the last used project; **New Project…** appears only when the destination supports creating projects (all built-in destinations do; the project is stored in the ledger for webhooks/local files). |
| Task list | Hairline-ruled by project. Where supported by the destination: check completion circle, double-click or click edit to rename, click colored status text to change status, delete via hover or right-click; right-click a project heading to pin/unpin. A write-only webhook shows read-only rows with a status chip and no edit/delete/toggle controls. |
| Voice panel | `⌥⇧Space` opens a 440 pt floating recorder with a 28-bar hairline waveform. Click the active mic icon (`Return`) to stop and transcribe directly into the editable transcript; from there, click `mic` to record more or the send icon (`Return`) to organize into drafts; `⌘↩` logs drafts (`Log 1 Task` / `Log N Tasks`); Esc dismisses. |
| Digest view | Scans sessions for the selected day. Source summary + **Drafts (N)** / **Sessions (N)** toggle; **Send N** logs them and records watermarks; **Re-fetch** searches T3 Code, Claude Code, OpenCode and Antigravity again for new activity and redrafts (already-sent sessions stay skipped); **Re-digest All** appears when no drafts remain and ignores what was already sent; **Draft Tasks** (in the Sessions list) drafts from just the sessions you've included. Existing tasks used for deduplication come from the destination (API/read endpoint/ledger). |
| Settings | `520×580` 4-tab window (**General**, **Connections**, **Voice & AI**, **Digest**): multi-profile connections with destination picker and badges (`WEBHOOK`, `LOCAL`), destination editors, status mapping, custom fields, **Test Connection**, **Send test payload** (webhooks), profile **Export…** / **Export All…** / **Import…** and drag-and-drop `.dailylog`/`.json` import, default status, Notes note name, reminder, speech language, global shortcut (`Reset to ⌥⇧Space`), EOD digest schedule/pull/watermark reset, open at login. |

The default status (`Not Started` unless changed) is used by quick-add, voice, and as the fallback when the model is unsure. The statuses are `Not Started`, `In Progress`, `Tomorrow`, `Completed`, `Blocked`.

## Project layout

```
.
├── build.sh                       # xcodebuild wrapper → build/Daily Log.app [--install|--test]
├── Config/
│   ├── Shared.xcconfig            # shared build settings and defaults (bundle ID app.dailylog.mac, etc.)
│   └── Local.xcconfig.example     # template for local overrides (copy → Local.xcconfig, untracked)
├── DailyLog.xcodeproj/            # synchronized-folder Xcode project, app + DailyLogTests
├── DailyLogTests/                 # automated tests (Apple's Testing framework)
├── Resources/
│   ├── Info.plist                 # LSUIElement, usage descriptions, NSAllowsLocalNetworking
│   └── DailyLog.entitlements      # non-sandboxed; audio-input + apple-events under Hardened Runtime
├── Sources/DailyLog/
│   ├── App/                       # entry point, menu bar scene, Shortcuts intent
│   ├── Models/                    # API DTOs, task status, Draft, ProjectContext, WorkSession, ServerConfig, Destination, custom fields, capability gating, destination form logic, profile export/import (ProfileExchange, ProfileImportSummary)
│   ├── Services/                  # API client, AppStore, Organizer (LLM), SessionCollector, SpeechRecorder, HotKeyCenter, Keychain
│   │   └── Destinations/          # TaskDestination protocol/factory, StandardAPIDestination, WebhookDestination, LocalFileDestination, TemplateRenderer, LocalLedger
│   └── Views/                     # menu content, connection setup, voice panel, organize, digest, settings, shared components
│       └── Destinations/          # destination picker/support, WebhookEditor, LocalFileEditor, StatusMappingEditor, CustomFieldsEditor, ProfileFilePanels, ProfileImportSheet
├── scripts/
│   ├── package-dmg.sh             # build and package Daily-Log-<version>.dmg
│   └── install.sh                 # install Daily Log.app to /Applications
├── Casks/daily-log.rb             # Homebrew Cask
├── .github/workflows/
│   ├── ci.yml                     # build + tests
│   └── release.yml                # release build, DMG, GitHub Release
├── docs/
│   ├── ARCHITECTURE.md            # components, data flows, destinations, persistence
│   ├── PROFILE-FORMAT.md          # .dailylog profile exchange format, validation, security notes
│   ├── SESSION-SOURCES.md         # where sessions are read from and how they are normalized
│   ├── DECISIONS.md               # design decision log and open issues
│   └── DEVELOPMENT.md             # build, packaging, permissions, debugging, test checklist
├── AGENTS.md                      # instructions for AI coding agents
├── CONTRIBUTING.md                # contributor guide
├── LICENSE                        # MIT License
└── build/                         # generated (git-ignored)
```

The Xcode target uses `PBXFileSystemSynchronizedRootGroup` on `Sources/DailyLog`, so any `.swift` file added under that folder is compiled automatically — no `.pbxproj` edits needed.

## How it works (short version)

- **UI** — SwiftUI `MenuBarExtra` (`400 pt` Gallery Checklist popover) plus a `480 pt` dedicated setup window (`ConnectionSetupView`), a `440 pt` floating `NSPanel` for voice capture, and a `520×580` 4-tab window for Settings. `AppStore` (`@MainActor @Observable`) owns session state and talks to the active `TaskDestination`. See [DESIGN.md](DESIGN.md) for the visual system.
- **Profiles & destinations** — `Models/ServerConfig.swift` defines `ServerProfile` (`name`, `baseURL`, `apiPrefix` default `/api`, optional `webURL`, `authMode`, `customHeaders`, `environmentKind` `.standard` / `.experiment`, `destinationKind`, `webhook`, `localFile`, `statusMapping`, `customFields`). Older saved profiles decode as **Daily Log API**. `DestinationFactory` returns a `StandardAPIDestination`, `WebhookDestination`, or `LocalFileDestination`; each exposes `DestinationCapabilities` (`listTasks`, `editTasks`, `deleteTasks`, `listProjects`, `createProjects`, `pinProjects`, `identity`) that gate the UI. Credentials for any auth mode (API or webhook) live in the macOS Keychain under service `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default), account `profile.<profileUUID>`. Auth expiration is server `401`-driven — there is no client-side session lifetime heuristic.
- **Organizer** — `Organizer.swift` builds dynamic generation schemas for `FoundationModels.LanguageModelSession`, including one flat property per defined custom field, and turns notes or session summaries into `[Draft]`. It never invents work and never sends anything itself.
- **Session digest** — `SessionCollector` opens each tool's local store read-only (SQLite / JSONL), normalizes folder paths, deduplicates, and filters by per-day watermarks. `Organizer.digest` runs one or more LLM calls per workspace folder and dedupes against tasks fetched from the active destination.
- **Voice** — `SpeechRecorder` records a 16 kHz mono WAV, transcribes it after stopping with `SpeechAnalyzer` + `SpeechTranscriber`, and hands the transcript to the Organizer.

Full detail: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/SESSION-SOURCES.md](docs/SESSION-SOURCES.md).

## Data and privacy

- All LLM inference and speech transcription run **on-device**.
- Network traffic goes only to the endpoints you configure on the active profile: the Daily Log API base URL (and optional `webURL`), or the custom webhook URL and optional read URL. **Local files** makes no network requests. Local/experiment servers and webhooks on `http://localhost:*` / LAN are supported via `NSAllowsLocalNetworking`; remote hosts use HTTPS under App Transport Security defaults. The webhook destination refuses cross-origin redirects.
- Other tools' session stores are opened **read-only**; Daily Log never writes to them.
- Auth credentials (Bearer token, API key, or session cookie — including webhook profiles using an auth mode) live only in the macOS Keychain: service `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default), account `profile.<profileUUID>`. Non-secret settings, profile definitions (URLs, templates, folder paths, status mapping, custom fields), watermarks, and "already sent" note lines live in `UserDefaults` for the app's bundle domain. Local ledger history lives in `Application Support/<bundle id>/ledger/`; Local files writes day files only to the folder you choose.
- Recordings are temporary WAV files in the system temp directory, deleted after transcription or cancel.

## Known limitations

- **Write-only destinations keep local history.** A webhook without a read endpoint and a Local files profile rely on the per-profile local ledger. Tasks created or changed outside Daily Log (for example by another webhook client) are not seen until you use the Daily Log API or configure a webhook read endpoint; edits made directly to a Local files day file are overwritten on the next app write.
- **Digest project mapping can mis-assign new folders.** Project and `newProjectName` are chosen per entry inside each folder's isolated LLM call, and the folder prompt encourages mapping a folder to the best existing project even when its name differs. A brand-new folder with no matching Daily Log project can therefore be mapped to an unrelated existing project (and an unassigned session about the same work can propose a `New: …` project separately). Fixing the dropdown in the review list once is enough for future pulls, because the new project then exists for the model to match. A cleaner fix is proposed in [docs/DECISIONS.md](docs/DECISIONS.md#d-015--digest-project-assignment-is-per-entry-per-folder-call).
- Session collection depends on other tools' local schemas (SQLite tables, JSONL fields) that are not public APIs and may change when those tools update.
- Automated tests cover deterministic logic through `DailyLogTests`, but GUI, network, and on-device flows still need the manual checklist in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
- Release builds are signed and notarized only when Apple Developer ID credentials are supplied. Community/ad-hoc builds are unsigned and hit Gatekeeper prompts until opened manually or cleared of quarantine.
- The app is non-sandboxed and not available on the Mac App Store.

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — components, destinations, data flows, persistence, API surface.
- [docs/PROFILE-FORMAT.md](docs/PROFILE-FORMAT.md) — `.dailylog` profile file format, validation rules, limits, examples, security notes.
- [docs/SESSION-SOURCES.md](docs/SESSION-SOURCES.md) — per-tool session sources, queries, filters, watermarks.
- [docs/DECISIONS.md](docs/DECISIONS.md) — why things are built this way, plus open issues.
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) — local development, packaging, debugging, checklists.
- [CONTRIBUTING.md](CONTRIBUTING.md) — how to contribute, test, and submit changes.
- [AGENTS.md](AGENTS.md) — rules for AI agents editing this repo.
- [SECURITY.md](SECURITY.md) — how to report a vulnerability.

## License

MIT — see [LICENSE](LICENSE).
