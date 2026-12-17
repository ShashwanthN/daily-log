# AGENTS.md — Instructions for AI coding agents

Daily Log is a native macOS SwiftUI menu bar app that logs work tasks to a configurable destination — a Daily Log API server, a custom webhook, or local Markdown/JSONL files — turns spoken rambling/notes into tasks with on-device Apple Intelligence (`FoundationModels`), and digests local T3 Code / Claude Code / OpenCode / Antigravity sessions into task drafts. Swift 5 language mode, macOS 26 deployment target, no third-party dependencies (tests use Apple's built-in `Testing` framework).

## Build and verify

```sh
./build.sh                              # Release build → build/Daily Log.app (exit 0 = success)
rm -rf build && ./build.sh              # force clean rebuild after moving/adding files
./build.sh --test                       # run DailyLogTests (Apple Testing framework)
./build.sh --install                    # build + replace /Applications/Daily Log.app + relaunch
./scripts/package-dmg.sh                # package release DMG + ZIP + .sha256
```

- `build.sh` exports `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` unless already set; override `DEVELOPER_DIR` if Xcode is elsewhere.
- `xcodebuild` may print `CoreSimulator` / `CoreDevice` plug-in warnings — ignore them; check exit status and the printed app path.
- **Automated tests:** `DailyLogTests` uses Apple's built-in `Testing` framework (`./build.sh --test`) and keeps zero third-party dependencies. After code changes: run tests, clean build, then walk the relevant steps in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#manual-test-checklist). Do not claim verification you didn't run.
- The app needs a configured server profile (connection setup / Settings → Connections, **Test Connection**) and Apple Intelligence to exercise most flows; if you can't run the GUI, say so and report only the build/test result.
- CI lives in `.github/workflows/ci.yml` (build + tests); releases use `.github/workflows/release.yml`.

## Layout

```
Config/
├── Shared.xcconfig             # shared build settings/defaults (bundle ID app.dailylog.mac)
└── Local.xcconfig.example      # template for local overrides (copy → Local.xcconfig, untracked)
Sources/DailyLog/
├── App/        DailyLogApp.swift (@main scenes), Intents.swift (App Intents)
├── Models/     LogModels.swift (API DTOs/TaskStatus/DayFormat), Draft.swift (Draft, ProjectContext), WorkSession.swift, ServerConfig.swift (ServerProfile, AuthMode, destination config), Destination.swift (DestinationKind, StatusMapping, CustomFieldDef, WebhookConfig, LocalFileConfig), CustomFields.swift, CapabilityGating.swift, DestinationFormLogic.swift, ProfileExchange.swift (credential-free profile export/import core), ProfileImportSummary.swift (import sheet summary lines)
├── Services/   APIClient.swift, AppStore.swift, Organizer.swift (LLM), SessionCollector.swift, SpeechRecorder.swift, HotKeyCenter.swift, Keychain.swift
│   └── Destinations/  TaskDestination.swift (protocol, capabilities, factory, StandardAPIDestination), WebhookDestination.swift, LocalFileDestination.swift, TemplateRenderer.swift, LocalLedger.swift
└── Views/      MenuContent.swift, ConnectionSetupView.swift, VoiceCapturePanel.swift, OrganizeView.swift, DigestView.swift, SettingsView.swift, Components.swift
    └── Destinations/  DestinationSupport.swift, WebhookEditor.swift, LocalFileEditor.swift, StatusMappingEditor.swift, CustomFieldsEditor.swift, ProfileFilePanels.swift, ProfileImportSheet.swift
DailyLogTests/  Swift Testing suite
docs/           ARCHITECTURE.md, PROFILE-FORMAT.md, SESSION-SOURCES.md, DECISIONS.md, DEVELOPMENT.md
Resources/
├── Info.plist
└── DailyLog.entitlements       # non-sandboxed; audio-input + apple-events under Hardened Runtime
scripts/        package-dmg.sh, install.sh
Casks/          daily-log.rb
.github/workflows/  ci.yml, release.yml
build.sh
CONTRIBUTING.md, LICENSE
```

The Xcode target uses a **synchronized root group** on `Sources/DailyLog`: new/moved `.swift` files are picked up automatically. Do not edit `DailyLog.xcodeproj/project.pbxproj` to add files.

## Invariants — do not break

- **On-device only.** All LLM and speech work uses system frameworks (`FoundationModels`, `SpeechAnalyzer`/`SpeechTranscriber`). Never add a cloud LLM provider, external API key, telemetry, or third-party package. Network traffic goes only to the profile's configured endpoints: a Daily Log API profile's `baseURL` (and optional `webURL` for linking), or a webhook profile's configured webhook URL and optional read URL. Local files profiles make no network requests. No hardcoded host.
- **Destinations and capability gating.** Every profile has a `DestinationKind` (`.standardAPI`, `.webhook`, `.localFile`), and all task operations go through `TaskDestination` (via `DestinationFactory`) with a `DestinationCapabilities` set. Do not add a destination path that bypasses the protocol. The UI must hide edit/toggle/rename/delete/pin/new-project controls the active destination cannot do (write-only webhooks are read-only task rows); `DraftSendGate` blocks Send for missing projects or unsupported new projects, and `IdentityLabel` never shows user details without `.identity`. Each destination's `capabilities` must agree with `DestinationFactory.capabilities(for:)`.
- **Review before send.** `Organizer.organize` / `Organizer.digest` only return `[Draft]`; nothing may be sent to any destination without the user pressing Send/Log. Keep `Draft`'s include checkbox, editable task, project menu, status menu, and custom-field controls. The only non-task send is the explicit **Send test payload** button on webhook profiles, which sends one clearly marked sample and never saves it to the task list.
- **Never overwrite foreign files.** `LocalFileDestination` must keep the `LocalFileOwnership` guard: refuse to write or delete an existing file unless it is recognized as Daily Log output (Markdown front matter `daily-log: true`; JSONL first-line JSON object with `"daily_log": true`, `id` and `task`). Keep file paths inside the configured folder.
- **`Draft` project rule.** `projectID == nil && newProjectName == nil` is the "needs a project" state — all review views disable Send while an included draft is in that state. `DraftSendGate` also blocks Send when included drafts propose new projects and the destination lacks `createProjects`. `Organizer`'s `NEW` sentinel maps to `newProjectName`; existing project names match case-insensitively.
- **Session stores are read-only.** `SessionCollector` must never write to T3 Code, Claude Code, OpenCode, or Antigravity files/DBs. Missing files or failed queries return `[]` and never crash the digest.
- **Secrets.** Auth credentials (Bearer token, API key, session cookie) for any profile whose auth mode requires one — including webhook profiles — live only in Keychain: service `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default), account `profile.<profileUUID>`. Never put them in UserDefaults, logs, docs, `Config/Local.xcconfig`, or commits. Auth expiration is server `401`-driven — no client-side session expiry heuristic. Webhook URLs/templates, local folders, status mappings, and custom fields are non-secret profile fields.
- **Profile sharing.** `ProfileExchange` export never contains credentials or ids (credentials live only in Keychain, sensitive custom-header values are blanked, and import assigns fresh profile UUIDs), and import never activates a profile, sends anything, or writes Keychain without the user confirming in `ProfileImportSheet`. Confirmed imports save with `credential: nil`; the first imported profile becomes active only when there were no profiles before in Settings, or when the user presses **Save & Connect** in Connection Setup. Keep the `.dailylog`/`.json` extension + `maxFileBytes` checks before reading dropped/chosen files, and don't weaken `ProfileExchange` validation or limits. Format is documented in `docs/PROFILE-FORMAT.md`.
- **State ownership.** `AppStore.shared` (`@MainActor @Observable`) owns session/projects/tasks/settings/digest state and exposes the active destination/capabilities. Views read it from the environment; mutations go through its methods. Persistent settings use the existing UserDefaults keys (see `docs/ARCHITECTURE.md`); non-secret `ServerProfile` definitions persist separately from Keychain credentials. `LocalLedger` is the per-profile JSON task/project store for write-only destinations and Local files under `Application Support/<bundle id>/ledger/`, shared per (profile, directory) via `LocalLedger.shared`; profile deletion evicts and removes it. `AppStore.capabilities` comes from `DestinationFactory.capabilities(for:)` without constructing a destination.
- **Statuses and custom fields.** Keep the five canonical `TaskStatus` values inside the app; destinations apply the profile's `StatusMapping` outbound and map labels back inbound (unknown labels pass through unchanged). Custom fields are flat, max 3, sanitized by `CustomFieldDef.sanitized`; they may feed extraction/review/webhooks/files, but `NewTask`'s `CodingKeys` must never encode `extras` or `projectName` to the Daily Log API.
- **API shapes.** Daily Log API requests/responses are `snake_case` via `APIClient`'s encoder/decoder; `Project.pinned` may arrive as `0/1` (`FlexBool`). Don't silently change field names. API requests use the active profile's `baseURL` + `apiPrefix` (default `/api`) and `AuthMode` (`.bearer`, `.apiKey(header:prefix:)`, `.cookie(name:sendOrigin:)`, `.none`), plus `customHeaders`; webhook requests reuse `APIClient.applyAuth` and refuse cross-origin redirects via the webhook session delegate.
- **Experiment & local endpoints.** `ServerProfile.environmentKind` is `.standard` or `.experiment` (badge/icon distinction; `apiPrefix`/`customHeaders` apply to API profiles and custom headers/auth apply to webhooks). Local `http://localhost:*` / LAN servers and webhooks are allowed through `NSAllowsLocalNetworking`; ATS enforces HTTPS for remote hosts by default. Tolerant `ServerProfile` decoding must keep older saved profiles loading as `.standardAPI`.
- **Scheduling.** Snapshots (watermark, sent notes lines) are recorded only after a successful send to the destination. Keep the once-per-day guards (`remindedDay`, `digestedDay`).
- **Menu bar app.** `LSUIElement = true`; no Dock icon and no main window at launch. `SettingsView` opens through the `"settings"` window id.
- **Build identity & entitlements.** Bundle ID defaults to `app.dailylog.mac` in `Config/Shared.xcconfig`; local overrides belong in untracked `Config/Local.xcconfig` (template `Config/Local.xcconfig.example`). `Resources/DailyLog.entitlements` must stay non-sandboxed with `com.apple.security.device.audio-input` and `com.apple.security.automation.apple-events` for Hardened Runtime. Don't hardcode personal team IDs or bundle IDs in Swift or `project.pbxproj`.

## Conventions

- Match the existing plain SwiftUI + `@Observable` style; no view models unless a file needs one, no external deps, no comment-heavy code.
- Keep UI strings plain and concise (English only today).
- Use `DayFormat.api` (`yyyy-MM-dd`, `en_US_POSIX`) and `DayFormat.time` (`HH:mm`) for API dates/times; `Calendar.current` for day math.
- When a model/view becomes shared across features, put it in `Models/` or `Views/Components.swift` rather than leaving it in the first feature file.
- Add deterministic tests to `DailyLogTests` using Apple's `Testing` framework (`@Test` / `#expect`) when touching testable logic; keep zero third-party dependencies.
- Don't reformat or rename unrelated code in the same change.

## Documentation policy

- If behavior, settings, permissions, endpoints, file layout, packaging, or session parsing changes, update `README.md` and the matching file in `docs/` in the same change.
- Record non-trivial design choices and known limitations in `docs/DECISIONS.md` using the next `D-0NN` entry (Status / Context / Decision / Consequences). Keep entries factual; mark unimplemented ideas as `Open`.
- **Before every `git push`**, check README and `docs/` against every commit being pushed; update what no longer matches the code and commit the docs before pushing. If nothing needed updating, say so in the push summary.
- Keep this file current when commands, layout, or invariants change.

## Current known issue

- Digest project assignment is chosen per entry inside each isolated folder LLM call, and the folder prompt nudges matching an existing project even when names differ; new folders can be mapped to an unrelated project (e.g. `~/projects/cli-tool` mapped onto `Design System Tooling`) and unassigned sessions aren't aware of new project names proposed by other calls. This is **intentionally left as-is** for now (see `docs/DECISIONS.md` D-015, which includes the proposed fix). Don't "fix" it incidentally unless asked; if asked, update the decision entry.
