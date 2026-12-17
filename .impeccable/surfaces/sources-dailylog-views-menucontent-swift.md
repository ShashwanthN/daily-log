---
version: 1
slug: "sources-dailylog-views-menucontent-swift"
primary_target: "Sources/DailyLog/Views/MenuContent.swift"
related_targets: ["Sources/DailyLog/Views/ConnectionSetupView.swift","Sources/DailyLog/Views/VoiceCapturePanel.swift","Sources/DailyLog/Views/OrganizeView.swift","Sources/DailyLog/Views/DigestView.swift","Sources/DailyLog/Views/SettingsView.swift","Sources/DailyLog/Views/Components.swift"]
---

# Daily Log — Surface Brief

- **Scope:** Menu Bar Popover (`MenuContent.swift`), Voice Capture Panel (`VoiceCapturePanel.swift`), Organize & Digest (`OrganizeView.swift`, `DigestView.swift`), Setup/Onboarding (`ConnectionSetupView.swift`), and Settings (`SettingsView.swift`), plus `Components.swift`.
- **Mode:** Operate
- **Audience & Job:** Software builders on macOS logging daily tasks in flow (quick-add, voice capture, coding-session digest, and server profile switching) with strict review-before-send.
- **Steer:** Use clean monochrome macOS SF Symbol icons for toolbar actions (mic, terminal, sparkles, gear) instead of text labels; preserve established `TaskStatus` labels (`Not Started`, `In Progress`, `Tomorrow`, `Completed`, `Blocked`) and existing product terminology; eliminate nested cards, pastel pill stacks, emojis, and decorative chrome.

## Direction contract

- **THESIS:** Daily Log behaves like an exhibition checklist laid directly onto the desktop—quiet warm-stone or matte-charcoal ground, hairline dividers, and typographic rank—refusing the nested rounded-card stacks and pastel pill confetti typical of menu-bar task utilities.
- **OWN-WORLD:** Light mode uses warm gallery linen (`#F6F5F0`), charcoal ink (`#18181B`), muted graphite (`#6B6B70`), subtle `7–9%` ink hairline rules, and restrained vermilion (`#C84B31`) strictly for live recording, missing-project warnings, or active Experiment emphasis; Dark mode uses matte gallery slate (`#17181A`), warm alabaster ink (`#ECEBE6`), and muted warm-stone (`#949499`). Statuses use plain colored `TaskStatus` label text (`Not Started`, `In Progress`, `Tomorrow`, `Completed`, `Blocked`) with no dots or filled capsules.
- **STORY:** Clicking the menu bar icon opens directly onto Today's tasks and a single-line composer; pressing Return logs a task, clicking a completion circle marks it done, and clicking a monochrome SF Symbol toolbar icon enters Voice, Digest, Notes, or Settings without modal clutter.
- **FIRST VIEWPORT:** A `400 pt` popover anchored by a single calm header row (date stepper + monochrome `mic`, `terminal`, `sparkles`, `gearshape` icon buttons), a flat hairline-separated quick-add row with inline project picker, and project-grouped task rows separated only by hairline dividers and `11 pt` tracked uppercase section headers. First-run setup and multi-profile Experiment config live in a dedicated setup/Settings window.
- **FORM:** Gallery Checklist (Assigned Roll, candidate 5 of 7, `seed:f32cf4f2b6a65bdd`), raised with Datamatics zero-ornament restraint, Ticket Wallet hairline-ruled fields, Terminal Wayfinding mode separation, and Star Atlas restrained text-color hierarchy, with monochrome SF Symbol toolbar icons per user steer.
- **FINISH:** "unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance"
