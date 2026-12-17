# Development

## Prerequisites

- macOS 26 or later.
- Xcode with the macOS 26+ SDK (built with Xcode 27.3 in this repo's environment).
- Apple Intelligence enabled on the Mac for any LLM/speech feature.
- A destination to exercise send flows: a compatible Daily Log API server with credentials matching the auth mode you choose (Bearer token, API key header, session cookie, or none), a custom webhook endpoint (a local Python/`nc` listener works for testing), or the zero-server **Local files** destination. Local servers/webhooks on `http://localhost:*` / LAN are supported.

No packages, pods, or external tools are needed. `sqlite3`, `Security`, `Carbon`, `Speech`, `AVFoundation`, `AppIntents`, `FoundationModels`, and Apple's built-in `Testing` framework are system frameworks.

## Commands

```sh
./build.sh                 # Release build → build/Daily Log.app
./build.sh --test          # run the DailyLogTests suite (Testing framework)
./build.sh --install       # same build, then quit the running copy, replace /Applications/Daily Log.app, open it
./scripts/package-dmg.sh   # build release app and package DMG, ZIP, and .sha256
open DailyLog.xcodeproj    # inspect/edit in Xcode (scheme: DailyLog)
```

What `build.sh` does:

1. `cd` to the repo root and `export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"` so the build works even when `xcode-select` points at Command Line Tools.
2. Runs `xcodebuild` against `DailyLog.xcodeproj` (target `DailyLog`, configuration Release) with `SYMROOT=build/xcode OBJROOT=build/xcode/obj`. `--test` runs the `DailyLogTests` test target instead of only building the app.
3. Replaces `build/Daily Log.app` with `build/xcode/Release/Daily Log.app`.

`xcodebuild` may print unrelated warnings about `CoreSimulator` / `CoreDevice` plug-ins on some Xcode installs; they don't affect this macOS-only target. Judge success by exit code 0 and the printed app path.

To force a full recompile, remove the build folder first: `rm -rf build && ./build.sh`.

## Local configuration

Shared build settings and defaults live in `Config/Shared.xcconfig` (including the default bundle identifier `app.dailylog.mac`). For local overrides, copy the template:

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Adjust signing/identity values in `Config/Local.xcconfig` as needed. Keep that file untracked — never commit personal team IDs, signing identities, or secrets.

## Xcode project settings

| Setting | Value |
|---|---|
| Target / product | `DailyLog` → `Daily Log.app` |
| Bundle identifier | `app.dailylog.mac` by default (from `Config/Shared.xcconfig`; overridable via `Config/Local.xcconfig`) |
| Deployment target | macOS 26.0 |
| Swift language version | 5.0 |
| Info.plist | `Resources/Info.plist` (generated plist off; includes `LSUIElement`, usage descriptions, `NSAllowsLocalNetworking`) |
| Code signing | Developer ID + notarization when credentials are available; local/community builds fall back to ad-hoc (`-`), manual; Hardened Runtime on |
| Entitlements | `Resources/DailyLog.entitlements` — non-sandboxed; `com.apple.security.device.audio-input`, `com.apple.security.automation.apple-events` |
| Sandbox | off (the app reads other tools' local stores and drives Notes via AppleScript) |
| Source group | `PBXFileSystemSynchronizedRootGroup` on `Sources/DailyLog` |
| Tests | `DailyLogTests` target using Apple's `Testing` framework |

Because the source group is synchronized, **do not hand-edit `project.pbxproj` to add files** — drop `.swift` files anywhere under `Sources/DailyLog/` and they compile (and add test files under `DailyLogTests/`). `Resources/Info.plist` is referenced by build setting, not by the group.

## Destinations, profiles, and secrets

- Profiles are defined by `ServerProfile` in `Models/ServerConfig.swift`: `name`, `baseURL`, `apiPrefix` (default `/api`), optional `webURL`, `authMode`, `customHeaders`, `environmentKind` (`.standard` or `.experiment`), plus `destinationKind` (`.standardAPI`, `.webhook`, `.localFile`), `webhook`, `localFile`, `statusMapping`, and `customFields`. Profiles saved before destinations decode as `.standardAPI`.
- `DestinationKind` and the destination configs live in `Models/Destination.swift`; `TaskDestination`/`DestinationCapabilities`/`DestinationFactory`/`StandardAPIDestination` in `Services/Destinations/TaskDestination.swift`, `WebhookDestination` and the template renderer in `Services/Destinations/WebhookDestination.swift` / `TemplateRenderer.swift`, `LocalFileDestination` in `Services/Destinations/LocalFileDestination.swift`, and `LocalLedger` in `Services/Destinations/LocalLedger.swift`. Destination UI helpers/editors are in `Views/Destinations/`. See [ARCHITECTURE.md](ARCHITECTURE.md#destinations-and-profiles) for capabilities, formats, and data flows.
- `AuthMode` is `.bearer`, `.apiKey(header:prefix:)`, `.cookie(name:sendOrigin:)`, or `.none`. Any Daily Log API profile supports optional `apiPrefix` and `customHeaders`; webhook profiles use the same auth/header fields for their webhook and read requests. Local files uses `.none` and no credential. Any profile can define up to 3 custom fields and a status mapping. `.experiment` profiles display a `flask` icon and `Experiment` badge and can point at local `http://localhost:*` / LAN servers/webhooks via `NSAllowsLocalNetworking`, while remote endpoints use HTTPS under ATS.
- Credentials (for API or webhook profiles whose auth mode requires one) are stored in Keychain with service `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default) and account `profile.<profileUUID>`. Auth expiration is server `401`-driven; there is no client-side 30-day expiry heuristic.
- Tasks/projects for write-only webhooks and Local files are stored in the per-profile local ledger at `~/Library/Application Support/<bundle id>/ledger/<profileUUID>.json`; ledger actors are shared per (profile, directory) via `LocalLedger.shared`, a mutation rolls back if saving fails, and an undecodable ledger file is moved aside to `<profileUUID>.corrupt-<timestamp>.json` instead of being overwritten. Local files also writes `<folder>/<filename>.<md|jsonl>` day files into the chosen folder and refuses to modify files without its ownership marker (Markdown front matter `daily-log: true`; JSONL first-line object with `"daily_log": true`, `id` and `task`). Two Local files profiles configured with the same folder share day files (documented limitation; use separate folders).
- On first launch, the popover links to the dedicated `setup` window (`ConnectionSetupView`), which prompts for the destination kind and matching fields (profile/server/auth/advanced for Daily Log API; webhook URL/template/read/auth for Custom webhook; folder/format/template for Local files), status mapping, custom fields, and **Test Connection** before saving. For webhooks, **Test Connection** validates configuration (and fetches today's read tasks if configured) without sending a task; **Send test payload** is the explicit button that sends one marked sample and does not save it.
- Profile sharing uses `.dailylog` JSON files (format v1, also accepts `.json` on import): `Models/ProfileExchange.swift` (pure, credential-free export/import core), `Models/ProfileImportSummary.swift` (sheet display lines), and `Views/Destinations/ProfileFilePanels.swift` / `ProfileImportSheet.swift` (panels and confirmation sheet). Entry points: **Settings → Connections** (`Export…`, `Export All…`, `Import…`, drag-and-drop `.dailylog`/`.json` on the tab) and **Connection Setup** (`Import profile file…`). Format, validation, limits, and examples: [PROFILE-FORMAT.md](PROFILE-FORMAT.md).

## Permissions

The bundle identifier defaults to `app.dailylog.mac`; substitute your `Config/Local.xcconfig` override in the reset commands if you changed it.

| Permission | Prompted when | Reset |
|---|---|---|
| Microphone | First `SpeechRecorder.start()` | `tccutil reset Microphone app.dailylog.mac` |
| Speech Recognition | First on-device transcription | `tccutil reset SpeechRecognition app.dailylog.mac` |
| Automation (Notes) | First **Import from Notes** | `tccutil reset AppleEvents app.dailylog.mac` |
| Notifications | Toggling reminder/EOD digest on, or EOD tick | System Settings → Notifications → Daily Log |

## Local state and resets

The app's preferences domain is `Bundle.main.bundleIdentifier`, which defaults to `app.dailylog.mac`.

```sh
# Inspect
defaults read app.dailylog.mac

# Forget digest watermarks (next pull treats every session as new)
defaults delete app.dailylog.mac digestSessionWatermarks

# Forget lines already imported from the Apple Note
defaults delete app.dailylog.mac sentNoteLines

# Reset all settings, server profiles, and watermarks (credentials stay in Keychain)
defaults delete app.dailylog.mac

# Inspect a stored profile credential (service = bundle ID, account = profile.<UUID>)
security find-generic-password -s app.dailylog.mac -a "profile.<profileUUID>"

# Remove one stored profile credential
security delete-generic-password -s app.dailylog.mac -a "profile.<profileUUID>"

# Inspect local destination ledger history (default bundle id)
ls "$HOME/Library/Application Support/app.dailylog.mac/ledger"
cat "$HOME/Library/Application Support/app.dailylog.mac/ledger/<profileUUID>.json"

# Reset one profile's local ledger (deleting the profile also removes it)
rm "$HOME/Library/Application Support/app.dailylog.mac/ledger/<profileUUID>.json"
```

Key definitions are in [ARCHITECTURE.md](ARCHITECTURE.md#persistence-and-state). Note that `defaults delete app.dailylog.mac` does not remove local ledger files or Local files day files.

## Packaging and releases

- `scripts/package-dmg.sh` builds the release app and packages `Daily-Log-<version>.dmg`, `Daily-Log-<version>-macOS.zip`, and `.sha256` checksums.
- Users install by dragging `Daily Log.app` from the DMG to `/Applications`, via Homebrew Cask (`Casks/daily-log.rb`), or by running `scripts/install.sh`.
- `.github/workflows/ci.yml` builds the app and runs `DailyLogTests`; `.github/workflows/release.yml` builds and publishes the release DMG.
- Releases signed and notarized with an Apple Developer ID open directly. Unsigned/ad-hoc community builds require right-click → **Open** or `xattr -dr com.apple.quarantine "/Applications/Daily Log.app"`.
- `Resources/DailyLog.entitlements` keeps the app non-sandboxed with `com.apple.security.device.audio-input` and `com.apple.security.automation.apple-events` under Hardened Runtime. App Store sandboxing is not supported because the app reads other tools' session stores and drives Notes via AppleScript.

## Troubleshooting

| Symptom | Check |
|---|---|
| `xcodebuild: error: tool 'xcodebuild' requires Xcode…` | Active developer dir is Command Line Tools. `build.sh` overrides it; if Xcode lives elsewhere run `DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer ./build.sh`. |
| "Apple Intelligence is off" / Organize, voice Send, and digest actions disabled | System Settings → Apple Intelligence & Siri; device language/region must be supported. `Organizer.isAvailable` reads `SystemLanguageModel.default.isAvailable`. |
| Menu icon is `exclamationmark.circle` or popover shows "Session expired" | The server returned `401`. Re-enter the credential via **Save & Reconnect** (or open Settings → Connections to edit and run **Test Connection**). |
| **Test Connection** fails | Check the profile's destination and fields. Daily Log API: Server URL, API prefix (default `/api`), auth mode and matching token/key/cookie value, custom headers; confirm a local server is reachable on `http://localhost:*` / LAN, remote servers use HTTPS. Webhook: fix the reported URL/method/template/read errors (unknown tokens, quoted JSON tokens, invalid JSON, bad read response). Local files: choose a writable folder and check folder permissions. |
| Webhook template shows validation messages | A token is unknown (check the Tokens list/custom field keys), a token is inside quotes in a JSON template (tokens already include quotes; write `{{task}}`), or the rendered template isn't valid JSON. Template problems also fail **Test Connection**. |
| **Test Connection** reports "Webhook is configured (write-only)" and the listener saw no request | Expected: Test Connection validates config and does not POST a task to the webhook URL. Press **Send test payload** to send the marked sample (`Daily Log test — safe to ignore`); it is not added to your task list. |
| Webhook tasks appear empty or digest re-drafts sent tasks | A write-only webhook lists tasks from the local ledger (`Application Support/<bundle id>/ledger/<profileUUID>.json`). Confirm sends returned 2xx in **Send test payload**, or configure the optional **Read existing tasks** URL/`itemsPath`/keys so lists and dedupe come from the read endpoint. |
| Webhook request fails after a redirect | Cross-origin redirects are refused so auth/custom headers are not forwarded. Point the webhook/read URL at the final endpoint or use a same-origin redirect. |
| Local files reports "Refusing to modify … the existing file was not created by Daily Log" | The target file exists without the ownership marker (Markdown front matter `daily-log: true`; JSONL first-line JSON object with `"daily_log": true`, `id` and `task`). Choose another folder or file-name template, or move the existing file; Daily Log intentionally won't overwrite or delete foreign files. |
| Warning like "Sent to the webhook, but couldn't save to local history" | The webhook accepted the task, so the send is not failed and retrying would duplicate it. The local ledger couldn't save (`Application Support/<bundle id>/ledger`); check folder permissions/disk space. The task shows until the next refresh. |
| Ledger directory contains `<profileUUID>.corrupt-<timestamp>.json` | Daily Log found the ledger file couldn't be decoded and moved it aside instead of overwriting it, then started an empty ledger. The backup is preserved for inspection/recovery. |
| Edits made directly to a Local files day file disappear | The ledger is the source of truth; Daily Log rewrites the day file from the ledger on the next create/edit/delete. Make changes in the app. |
| Edit/delete/completion toggle or status menu missing; footer shows profile name instead of the user | Capability gating. Write-only webhooks lack `editTasks`/`deleteTasks` and show read-only rows (static status chip); Local files edits its ledger/file; only the Daily Log API has `.identity`. **New Project**/pin are available on all three built-in destinations. |
| Read endpoint status label shows as Not Started in the app | Map the remote label back to a canonical status in **Status Mapping** (matching is case-insensitive); unknown labels pass through unchanged and are treated as Not Started by `TaskStatus(raw:)`. |
| Custom field missing from API/history or rejected | Custom fields are capped at 3, keys must be unique lowercase letters/digits/underscores, and reserved keys are rejected (see `CustomFieldDef`). They are never sent to the Daily Log API; removed fields drop stale values at send. For webhooks ensure the template uses the field's `{{key}}`; for Local files Markdown omits empty values. |
| Digest says no coding sessions found | Confirm the tool has sessions today and the file paths in [SESSION-SOURCES.md](SESSION-SOURCES.md) exist. Scratch paths and subagent threads are intentionally ignored. |
| Digest says "all sessions already digested" / no drafts | Watermarks or duplicates against today's tasks. Use **Re-fetch** to search the coding tools again, or **Re-digest All** in the digest view to ignore what was already sent, or **Reset Today's Watermarks** in Settings → Digest. |
| Voice panel says on-device speech isn't available | Speech asset for the selected locale isn't installed/available. Pick another language in Settings → Voice & AI, or check Speech Recognition permission. |
| Import from Notes says note not found / script error | Note name in Settings must match exactly; grant Automation → Notes. |
| `Pull Sessions Now` does nothing | Button is disabled while pulling or signed out; check `lastDigestStatus` under the button. |
| Wrong project assigned to a folder in digest drafts | Known limitation, see [DECISIONS.md D-015](DECISIONS.md#d-015--digest-project-assignment-is-per-entry-per-folder-call). Fix the dropdown in the review row before sending. |
| A `.dailylog` file won't open on double-click | v1 does not register the `.dailylog` document type. Use **Import…** in Settings → Connections, drag it onto the Connections tab, or use **Import profile file…** in Connection Setup. |
| Profile import error message | `ProfileExchangeError` messages (not a profile file, newer version, too large > 1 MB, empty, invalid JSON, no valid profiles) come from the format's validation rules; per-profile skips appear in the sheet's **Skipped (N)** section. See [PROFILE-FORMAT.md](PROFILE-FORMAT.md). After import, fill in your own credential and any blanked sensitive header values before pressing **Test Connection**. |
| App won't open after downloading a community build | Unsigned/ad-hoc build triggers Gatekeeper. Right-click → **Open**, or clear quarantine with `xattr -dr com.apple.quarantine "/Applications/Daily Log.app"`. Releases signed and notarized with a Developer ID open directly. |

Debug with Xcode (Run the `DailyLog` scheme) or Console.app filtered to the `Daily Log` process.

## Local test listener

For the webhook checklist steps, run this in a second terminal (no packages required). It logs POST paths, auth/header lines, and bodies, and answers GET with a small JSON task list under `data.tasks`:

```sh
python3 - <<'PY'
import json
from http.server import BaseHTTPRequestHandler, HTTPServer


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length).decode()
        print("POST", self.path)
        for name in ("Content-Type", "Authorization", "Cookie", "X-API-Key", "Origin"):
            if self.headers.get(name):
                print(f"  {name}: {self.headers[name]}")
        print(body)
        self.reply(b"{}")

    def do_GET(self):
        print("GET", self.path)
        self.reply(json.dumps({"data": {"tasks": [
            {"id": "t1", "title": "Existing task", "status": "In Progress", "project": "Demo"}
        ]}}).encode())

    def reply(self, body):
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


HTTPServer(("localhost", 8765), Handler).serve_forever()
PY
```

## Manual test checklist

`DailyLogTests` covers deterministic logic via `./build.sh --test`; it does not replace the GUI/on-device/network checklist. After changing code, run the tests, do a clean build, and walk the affected paths:

1. `rm -rf build && ./build.sh` exits 0 and prints the app path; `./build.sh --test` passes.
2. `./build.sh --install` launches a menu bar cup icon with no Dock icon and no window opening at launch.
3. Connection setup (fresh profile): click **Open Connection Setup…** in the popover, pick a destination; for Daily Log API enter profile name, environment, Server URL, choose Auth Mode, optionally expand **Advanced & Experiment Options**; for Custom webhook fill the webhook fields; for Local files choose/confirm a folder and format. Set status mapping/custom fields as needed, confirm **Test Connection** works for that destination, save → setup window closes and projects/today's tasks load; date chevrons and "Today" load other days.
4. Quick add a task on a destination with full task editing (Daily Log API or Local files) → appears under the chosen project (or create via inline **New Project…**); check completion circle, double-click or click edit to rename, colored status label changes status, hover trash/context menu deletes, project pin toggles.
5. Press `⌥⇧Space` → 440 pt floating panel records with a 28-bar hairline waveform; click the active mic icon (`Return`) to transcribe into the editable transcript; edit text, optionally click `mic` to record more, then click the send icon (`Return`) to extract drafts; **Log N Tasks** (`⌘↩`) creates tasks and closes the panel; Esc dismisses.
6. Organize Notes (sparkles button): typed notes, **Import Notes**, and `mic`/`mic.fill` recording work; send icon (`Return`) extracts drafts; **Send N** logs and marks lines sent.
7. Digest (terminal button): typographic source summary and **Drafts (N)** / **Sessions (N)** toggle work; **Sessions (N)** shows include checkboxes, folder toggles, and `Digested` labels; **Drafts (N)** allows per-row edit/project/status (and custom-field values); **Send N** logs tasks and closes; reopening shows no pending drafts for the day; **Re-fetch** is available in the draft review, session list and empty state: after using one of the coding tools, press it and confirm the new activity appears; **Re-digest All** appears when no drafts remain; **Draft Tasks** in the Sessions list drafts from the included sessions only.
8. Settings (`520×580`, 4 tabs — **General**, **Connections**, **Voice & AI**, **Digest**): profiles can be added (`+ New`, `+ Experiment`), assigned a destination, edited, switched, tested, and deleted; profile tabs show destination badges (`WEBHOOK`, `LOCAL`); default status applies to quick add; speech language persists; shortcut recorder captures a new hotkey and **Reset to ⌥⇧Space** restores default; EOD toggle/time, **Pull Sessions Now**, **Review…**, **Reset Today's Watermarks** (all in Digest), reminder, and "Open at login" behave.
9. Signed-out state (Daily Log API or credential-using webhook profile): delete the active profile's credential via the Keychain command above and relaunch → inline `Session expired` prompt replaces the list, icon shows `exclamationmark.circle`; re-enter the credential and recover without restarting.
10. Shortcuts app: the "Add Task" action for Daily Log appears and logs to today's list (optional).
11. Packaging: `./scripts/package-dmg.sh` produces `Daily-Log-<version>.dmg`; mounting it shows `Daily Log.app` (optional, when checking releases).
12. **Local files round trip:** create a **Local files** profile (folder e.g. `/tmp/daily-log-test-files` via **Choose…** or suggested `~/Documents/Daily Log`), Markdown format, template `{{date}}`, **Group by project** on. **Test Connection** reports `Writing to …` and leaves no probe file. Save & Connect loads without a credential prompt. Add a task, create a project inline, rename the task, toggle Completed, change status, and delete; verify `<folder>/<yyyy-MM-dd>.md` starts with `---` / `daily-log: true` / `date:` / `tasks: N` / `---`, has a `## <Project>` heading, `- [ ]` or `- [x]` lines with `— _<status>_`, `(HH:mm–HH:mm)` times when present, and removes the day file when the last task is deleted. Switch format to **JSON Lines (.jsonl)** and save; add/edit/delete and confirm `<yyyy-MM-dd>.jsonl` has one JSON object per line starting with `"daily_log": true` followed by `id`, `project`, `project_id`, `date`, `task`, `status`, `start_time`, `end_time` (plus custom fields later). Ownership: put a plain file `foreign.md` in the folder, change the profile's file-name template to `foreign`, save, and add a task → error "Refusing to modify … not created by Daily Log" and `foreign.md` is unchanged; a JSONL file with `id`/`task` but no `"daily_log": true` marker is likewise refused.
13. **Custom webhook against the local listener:** start the Python listener above (`localhost:8765`). Create a **Custom webhook** profile with URL `http://localhost:8765/hook`, default JSON template, auth **No Auth**. **Test Connection** reports "Webhook is configured (write-only)." and the listener logs no POST. Click **Send test payload** → listener logs a POST body with `"task": "Daily Log test — safe to ignore"`, `"project": "Daily Log"`, `"status": "Not Started"`; the UI shows HTTP 200, and the task is not added to the day list/ledger. Break the template (`"task": "{{task}}"`, then `{{unknown}}`, then missing brace) → validation messages appear and **Test Connection** fails. Restore the template, save, add a project (e.g. `Demo`), quick-add a task and send voice/notes/digest drafts → listener logs one POST per task with proper JSON-escaped values; day list shows the sent tasks from the ledger, footer shows the profile name (not a user), and rows have no completion toggle, edit/delete buttons, context menu, or status menu (status chip only). Project pin and **New Project…** still work. Add a webhook read config: Read URL `http://localhost:8765/tasks?date={{date}}`, method `GET`, Items Path `data.tasks`, keys `id`/`title`/`status`/`project`; **Test Connection** reports the read endpoint returned 1 task for today, the day list shows `Existing task`, and digest deduplication will see it.
14. **Status mapping:** on a webhook or Local files profile set e.g. `Completed → Done` and `In Progress → Doing` (leave the others blank) and save. New sends/rewrites use `Done`/`Doing` in `{{status}}` bodies and Markdown/JSONL status text while the app UI still shows `Completed`/`In Progress`. On the webhook read endpoint, return `"status": "Doing"`: before mapping, the unknown label passes through and the UI shows `Not Started`; after mapping it maps back and displays `In Progress`. Click **Reset** in Status Mapping and save → labels return to canonical. To check auth on webhook requests, set Auth Mode Bearer with a dummy token (e.g. `test-token`): the listener logs `Authorization: Bearer test-token` on both webhook and read requests and never forwards it across origins.
15. **Custom fields:** edit a profile and add fields (e.g. choice field `Category` with options `Client, Internal` and default `Internal`, free-text `Tags`, then a third field); confirm the 4th **Add Field** is disabled. Try blank/uppercase/space keys, reserved key `status`, duplicate keys, a default not in options, and over 12 options → validation messages show; saved fields are normalized. Quick-add a task → default `Internal` is applied. In voice/notes/digest drafts, `DraftRow` shows the custom-field controls (menu for choice, text field for free text). On a webhook add `{{category}}`/`{{tags}}` to the JSON template → listener body includes them as JSON strings; on Local files Markdown adds `· category: …` for non-empty values and JSONL adds `"category": …` keys. Remove a field and send again → its stale value is dropped; verify a Daily Log API profile's `POST /tasks` body does not contain custom-field keys.
16. **Capability gating:** switch between profiles. A Custom webhook profile has read-only task rows (static status chip, no completion toggle, no hover edit/delete, no row/context menu), footer shows the profile name, and no credential is required with No Auth; Local files and Daily Log API profiles expose completion toggle, edit, delete, status menu, pin, and New Project, while Local files footer shows the profile name and Daily Log API shows the signed-in user. Confirm Settings/Setup hide the environment selector for Local files and the `Open Web` footer link appears only when a `webURL` is configured. `CapabilityGatingTests` in `DailyLogTests` covers the send gate and action availability rules.
17. **Profile export:** in Settings → Connections create (or use) an API profile with an auth mode, an `Authorization` or `X-API-Key` header with a value, a non-sensitive header such as `X-Org` with a value, a status mapping and a custom field. Press **Test Connection** / save, then **Export…** → save panel message reads "This file contains no credentials, but check it before sharing it publicly." and the default name is `<profile>.dailylog`; save and open the JSON file → envelope has `format: "dailylog.profile"`, `version: 1`, `exportedAt`, `profiles[]`; the profile ID and any Keychain credential are absent; the sensitive header's `value` is `""`, `X-Org` keeps its value. **Export All…** proposes `Daily Log profiles.dailylog`. Try exporting to a read-only location → alert with the filesystem error.
18. **Import via button and hint:** use **Import…** in Settings → Connections and choose the exported file → the confirmation sheet shows the trust notice, a card with name/kind/destination host/auth/header names (no header values), custom fields, status mapping, "You'll add your own credential after importing" and "Needs a value: <sensitive header>" as applicable, and a collapsed **Skipped (N)** section when some profiles were invalid. Unchecking a profile excludes it; **Cancel** saves nothing. Confirm **Import 1 Profile** / **Import N Profiles** → profiles are saved with new IDs, duplicate names get `(2)`, the first imported profile is selected in the editor, its credential field is empty, and the one-line hint tells you to fill in the credential/blank header values then press **Test Connection**. Open the file's duplicate-import case to see both profiles. With an existing profile present, none of the imported profiles becomes active; after deleting all profiles (or on a fresh defaults domain), importing makes the first imported profile active.
19. **Import via drag-and-drop:** drag a `.dailylog` (or `.json`) file from Finder onto the Connections tab → the tab shows a 1 px accent border while targeted and opens the same confirmation sheet on drop. Drop a `.txt` file or a file over 1,000,000 bytes → alert with `This isn't a Daily Log profile file.` or `This file is too large to be a profile file.`, and no sheet opens.
20. **First-run import:** reset profiles (`defaults delete app.dailylog.mac`, optionally remove Keychain test credentials) and reopen Connection Setup. Click **Import profile file…**, choose a file with API/webhook/local-file profiles, confirm in the sheet → included profiles are saved inactive and the first imported profile is loaded into the form (name, destination, auth mode, headers, webhook/local-file config, status mapping, custom fields) with the credential field empty and the follow-up hint shown. For an API/webhook profile, **Test Connection** is blocked until you paste a credential; **Save & Connect** then saves and activates it. For a Local files profile, the folder is loaded (home `~` expanded), no credential is needed, and **Test Connection** / **Save & Connect** are enabled immediately.
21. **Hostile or mismatched profile file:** create `.dailylog` files by hand and import each: non-JSON text → alert "Couldn't read the profile file: it isn't valid JSON."; `{"hello":1}` or wrong `format` → "This isn't a Daily Log profile file."; `version: 99` → newer-Daily-Log version alert; empty `profiles` → empty-file alert; valid JSON with all profiles invalid (bad destination/auth/URL/relative local folder) → "None of the profiles in this file could be imported. …"; a mix of valid and invalid profiles imports the valid ones and lists rejected reasons under **Skipped (N)**. A header with a bad name or CR/LF value is skipped with a warning; a duplicate name gets a suffix warning. Confirm the file contains no credential values and that importing writes nothing to the Keychain until you save a credential. Automated coverage: `ProfileExchangeTests` and `ProfileImportSummaryTests` in `DailyLogTests`.

## Change playbooks

**Add or change a Daily Log API call**
1. Add the method and DTO in `Services/APIClient.swift` / `Models/LogModels.swift`, using the active `ServerProfile`'s base URL, `apiPrefix`, `AuthMode`, and `customHeaders`. These calls are used by `StandardAPIDestination` only; route task CRUD through the `TaskDestination` protocol rather than calling `APIClient` from views/`AppStore`.
2. Route state changes through `AppStore` (optimistic local update where the existing code does it, then `await run { … }`), and keep `NewTask`'s `CodingKeys` free of `extras`/`projectName`.
3. Update the API table and destination/persistence notes in `docs/ARCHITECTURE.md`, and tests in `DailyLogTests`.

**Add or change server profile/auth or destination behavior**
1. Update `Models/ServerConfig.swift` (`ServerProfile`, `AuthMode`, tolerant decoding for older profiles), `Models/Destination.swift` / `DestinationFormLogic.swift` for destination config, Keychain account handling, and onboarding/Settings editors.
2. Keep secrets in Keychain only (service = `Bundle.main.bundleIdentifier`, account = `profile.<profileUUID>`) for any profile whose auth mode requires one — API and webhook alike — and keep auth expiry `401`-driven.
3. Preserve capability gating (hide unsupported UI, `DraftSendGate`, `IdentityLabel`) and never bypass review; update `docs/ARCHITECTURE.md`, `README.md`, `AGENTS.md`, `docs/DECISIONS.md`, and the onboarding/auth sections of this guide.

**Add or change a destination**
1. Add/update the config in `Models/Destination.swift` (and form helpers/sanitising in `DestinationFormLogic.swift`), implement `TaskDestination` with accurate `DestinationCapabilities`, add a `DestinationFactory` arm, and provide ledger/template/file helpers as needed in `Services/Destinations/`.
2. Add the editor/supporting controls under `Views/Destinations/` and wire `ConnectionSetupView` / `SettingsView`; gate every affected control from capabilities and keep `TaskDestination` the only path from `AppStore`.
3. Add tests under `DailyLogTests/` (form logic, renderer/ownership, capability gating) and update [ARCHITECTURE.md](ARCHITECTURE.md), [DECISIONS.md](DECISIONS.md), [README.md](../README.md), [AGENTS.md](../AGENTS.md), and this guide's checklist/troubleshooting.

**Add a session source**
Follow the checklist at the end of [SESSION-SOURCES.md](SESSION-SOURCES.md#adding-a-new-source).

**Add a setting**
1. Add a stored property with `didSet` persistence in `AppStore` (or the owning service, e.g. `SpeechRecorder.preferredLocaleID`, `HotKeyCenter`).
2. Add the row in `Views/SettingsView.swift`.
3. Add the key to the persistence table in `docs/ARCHITECTURE.md`.

**Change LLM prompts or schemas**
1. Edit `Services/Organizer.swift` — keep the `GenerationSchema` properties (including `customFieldProperties`) and the `entry.value(…, forProperty: …)` parsing in sync.
2. Keep the `NEW` sentinel and `newProjectName` semantics: `Draft.projectID == nil && newProjectName == nil` blocks Send in every review view, and new-project drafts are gated by `DraftSendGate`. Keep custom-field limits/reserved keys in `Models/CustomFields.swift` aligned with the schema.
3. Run the voice, notes, and digest flows on real input; note notable behavior changes in `docs/DECISIONS.md`.

**Publish a change**
1. Update `README.md` and the relevant `docs/` files to match the new behavior (settings, destinations, paths, endpoints, permissions, packaging, auth).
2. Record non-trivial design choices in `docs/DECISIONS.md` (next `D-0NN`, status, context, decision, consequences).
3. Run `./build.sh --test`, clean build, and walk the checklist above.
4. Commit code and docs together; CI runs `.github/workflows/ci.yml`. Release artifacts come from `.github/workflows/release.yml` / `scripts/package-dmg.sh`.
