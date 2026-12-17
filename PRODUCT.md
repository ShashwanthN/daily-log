# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Software engineers, builders, and technical teams working on macOS who need to log daily work tasks to a compatible Daily Log server without breaking flow or opening a browser tab.

## Product Purpose

Make daily task logging faster than switching to a browser while turning messy real-world inputs—quick typed notes, spoken rambling, Apple Notes, and daily AI coding sessions—into clean, accurate, reviewable task entries. Success means today's log stays effortlessly up to date with minimal visual friction.

## Positioning

A 100% on-device macOS menu-bar utility with zero cloud LLM dependencies: speech transcription (`SpeechAnalyzer`), task extraction (`FoundationModels`), and read-only local session collection across T3 Code, Claude Code, OpenCode, and Antigravity run privately on-device and always require user review before posting to any configured server.

## Operating Context

- **Target OS & shell:** macOS 26+ SwiftUI menu bar app (`LSUIElement = true`, no Dock icon).
- **Primary workflow:** Today's task list and quick-add live front-and-center in the menu bar popover, with voice capture (`⌥⇧Space`) and coding-session digest one click away.
- **Window separation:** The menu bar popover stays focused on daily logging; full first-run setup and multi-profile (`Standard` / `Experiment`) server configuration live in a dedicated setup/Settings window.
- **Redesign scope:** All four surfaces—Menu Bar Popover, Voice Capture Panel, Setup/Onboarding, and Settings.

## Capabilities and Constraints

- **Stack:** Native Swift 5 + SwiftUI + `@Observable` (`AppStore.shared`), zero third-party dependencies.
- **On-device AI only:** `FoundationModels` and `SpeechAnalyzer`/`SpeechTranscriber`; never add cloud LLM providers or telemetry.
- **Review-before-send invariant:** `Organizer.organize` and `Organizer.digest` return `[Draft]`; Send stays disabled while any included draft has `projectID == nil && newProjectName == nil`.
- **Read-only session stores:** `SessionCollector` never writes to T3 Code, Claude Code, OpenCode, or Antigravity files/DBs.
- **Multi-profile auth & secrets:** Supports `Standard` and `Experiment` server profiles (`baseURL`, `apiPrefix`, optional `webURL`, `Bearer`/`API Key`/`Cookie`/`None` auth, `customHeaders`, local HTTP via `NSAllowsLocalNetworking`). Credentials live strictly in Keychain per profile; auth expiry is server `401`-driven.
- **Distribution:** Signed/notarized (or ad-hoc) `.dmg` + `.zip`, Homebrew Cask (`Casks/daily-log.rb`), and `scripts/install.sh`.

## Brand Commitments

- **Product name:** Daily Log.
- **Neutrality:** No company-specific branding, endpoints, or internal project names.
- **Copy register:** Plain, concise English UI labels; preserve exact `TaskStatus` terminology (`Not Started`, `In Progress`, `Tomorrow`, `Completed`, `Blocked`) and established action names (`Organize Notes`, `Session Digest`, `Pull Sessions Now`, `Re-fetch`, `Re-digest All`, `Draft Tasks`).

## Evidence on Hand

- Live SwiftUI app sources under `Sources/DailyLog/` (`MenuContent.swift`, `ConnectionSetupView.swift`, `VoiceCapturePanel.swift`, `OrganizeView.swift`, `DigestView.swift`, `SettingsView.swift`, `Components.swift`).
- Automated Swift Testing suite (`DailyLogTests/`, 25 passing tests) and release packaging (`scripts/package-dmg.sh`).
- Generated `AppIcon` asset set under `Resources/Assets.xcassets/AppIcon.appiconset/`.

## Product Principles

1. **Disappear into the task:** Today's log and quick-add come first; secondary controls stay quiet until invoked.
2. **Earn trust before posting:** AI drafts are always editable and project-validated before anything hits the server.
3. **Private by architecture:** Speech, LLM extraction, and session reads never leave the Mac except for the final user-approved task requests.
4. **Separate daily work from setup:** Keep the menu bar popover lean for daily use; move multi-profile and Experiment API configuration into a clean dedicated window.

## Accessibility & Inclusion

- Native macOS SwiftUI controls, Dynamic Type / standard macOS text styles, clear contrast in both Light and Dark appearances, and full keyboard support (`Return`, `⌘↩`, `Esc`, global `⌥⇧Space`).
