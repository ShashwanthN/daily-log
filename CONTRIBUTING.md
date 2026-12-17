# Contributing to Daily Log

Thanks for helping improve Daily Log. It is a native SwiftUI menu bar app for macOS 26 with **no third-party dependencies** — LLM and speech work use Apple's on-device frameworks, and tests use Apple's built-in `Testing` framework.

## Ground rules

Read [`AGENTS.md`](AGENTS.md) before changing code; these invariants apply to human and AI contributors alike:

- **On-device only.** Keep all LLM and speech work on `FoundationModels` and `SpeechAnalyzer` / `SpeechTranscriber`. Do not add cloud model providers, telemetry, or third-party packages. Network traffic goes only to the active profile's configured endpoints (Daily Log API base URL, or webhook/read URLs); Local files makes no network requests.
- **Destinations and capabilities.** Profiles target `.standardAPI`, `.webhook`, or `.localFile` through `TaskDestination` and `DestinationCapabilities`. Hide controls a destination cannot do, keep review-before-send, and never bypass the local file ownership guard (never overwrite foreign files).
- **Review before send.** AI features return `[Draft]`; nothing is sent to any destination without the user pressing Send/Log (the explicit webhook **Send test payload** is the only marked sample send).
- **Read-only session stores.** Never write to T3 Code, Claude Code, OpenCode, or Antigravity files or databases.
- **Secrets stay in Keychain.** Credentials (API or webhook auth modes) live only in Keychain under service `Bundle.main.bundleIdentifier` (`app.dailylog.mac` by default), account `profile.<profileUUID>`. Never put tokens, API keys, cookies, or local signing secrets in commits, logs, docs, or `Config/Local.xcconfig`.
- **No third-party dependencies.** Prefer system frameworks and the existing plain SwiftUI + `@Observable` style.

## Development setup

Prerequisites:

- macOS 26 or later.
- Xcode with the macOS 26+ SDK (for app and test builds).
- Apple Intelligence enabled on your Mac to exercise voice, organize, and digest flows.

Optional local build configuration:

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Defaults (including bundle identifier `app.dailylog.mac`) live in `Config/Shared.xcconfig`. Put personal overrides such as signing identity or team in `Config/Local.xcconfig` and leave it untracked.

## Build and test

```sh
./build.sh                 # Release build → build/Daily Log.app
rm -rf build && ./build.sh # force a clean rebuild after moving/adding files
./build.sh --test          # run DailyLogTests (Apple's Testing framework)
./build.sh --install       # build + replace /Applications/Daily Log.app + relaunch
./scripts/package-dmg.sh   # package Daily-Log-<version>.dmg
```

- `DailyLogTests` uses Apple's built-in `Testing` framework; keep it dependency-free and add tests for deterministic logic alongside behavior changes.
- There is no substitute for the manual GUI checklist: after code changes, run the automated tests, do a clean build, and walk the relevant steps in [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md#manual-test-checklist). Do not claim verification you did not run.
- If you cannot run the GUI (for example, no server or Apple Intelligence environment), say so and report only the build/test results you ran.

CI runs build and tests from `.github/workflows/ci.yml`. Releases are produced by `.github/workflows/release.yml` and published as `Daily-Log-<version>.dmg` on GitHub Releases; signed/notarized releases require Apple Developer ID credentials in the workflow environment. Without them, builds are unsigned or ad-hoc and require right-click → Open (or clearing quarantine) on first launch.

## Coding conventions

- Match the existing plain SwiftUI + `@Observable` style; no view models unless a file needs one; no third-party dependencies; avoid comment-heavy code.
- Keep UI strings plain and concise (English only today).
- Use `DayFormat.api` (`yyyy-MM-dd`, `en_US_POSIX`) and `DayFormat.time` (`HH:mm`) for API dates/times; `Calendar.current` for day math.
- Put shared models in `Sources/DailyLog/Models/` and shared views in `Sources/DailyLog/Views/Components.swift`.
- Do not reformat or rename unrelated code in the same change.
- Daily Log API request/response shapes are `snake_case` via `APIClient`; don't silently change field names. `NewTask` must not encode custom fields (`extras`) or `projectName` to the API.
- Don't hand-edit `DailyLog.xcodeproj/project.pbxproj` to add Swift files — the `Sources/DailyLog` synchronized root group picks them up automatically.

## Documentation

If behavior, settings, permissions, destinations, endpoints, file layout, packaging, auth, or session parsing changes, update `README.md` and the matching file in `docs/` in the same change.

Record non-trivial design choices and known limitations in `docs/DECISIONS.md` using the next `D-0NN` entry (Status / Context / Decision / Consequences). Keep entries factual; mark unimplemented ideas as `Open`. Update `AGENTS.md` when commands, layout, or invariants change.

**Before every push**, check `README.md` and `docs/` against every commit being pushed; update anything that no longer matches the code and commit the doc changes before pushing (or state that nothing needed updating in the push summary).

## Pull requests

- Branch from the default branch and keep changes focused; commit code and matching docs together.
- Explain what changed and how you verified it (exact commands/results, plus which manual checklist steps you ran).
- CI must be green: build and `DailyLogTests` via `.github/workflows/ci.yml`.
- Do not include credentials, local `Config/Local.xcconfig`, build output, or machine-specific paths in commits.
- Report security issues privately through the repository's GitHub Security advisories rather than a public issue. For ordinary bugs, include the symptom, macOS version, active destination kind and profile/auth mode (never the secret), and relevant logs with credentials redacted.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
