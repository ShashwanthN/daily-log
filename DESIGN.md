---
name: Daily Log
description: A quiet, hairline-ruled native macOS 26 menu-bar task logger with on-device Apple Intelligence and multi-profile server support.
colors:
  canvas-light: "#f6f5f0"
  canvas-dark: "#17181a"
  elevated-light: "#efece4"
  elevated-dark: "#202225"
  ink-light: "#18181b"
  ink-dark: "#ecebe6"
  muted-ink-light: "#646469"
  muted-ink-dark: "#949499"
  vermilion-light: "#c84b31"
  vermilion-text-light: "#b33f27"
  vermilion-dark: "#e06246"
  completed-light: "#1f7a4c"
  completed-dark: "#4ca676"
  tomorrow-light: "#2563eb"
  tomorrow-dark: "#60a5fa"
  blocked-light: "#b91c1c"
  blocked-dark: "#f87171"
typography:
  section-header:
    fontFamily: "SF Pro Text"
    fontSize: "10px"
    fontWeight: 600
    lineHeight: 1.2
    letterSpacing: "0.08em"
  task-row:
    fontFamily: "SF Pro Text"
    fontSize: "13px"
    fontWeight: 400
    lineHeight: 1.38
    letterSpacing: "0em"
  status-label:
    fontFamily: "SF Pro Text"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.2
    letterSpacing: "0em"
  tabular-metric:
    fontFamily: "SF Mono"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.2
    letterSpacing: "0em"
rounded:
  field: "6px"
  panel: "12px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "14px"
  lg: "18px"
components:
  popover-shell:
    backgroundColor: "{colors.canvas-light}"
    textColor: "{colors.ink-light}"
    width: "400px"
  status-label-completed:
    textColor: "{colors.completed-light}"
    typography: "{typography.status-label}"
  status-label-in-progress:
    textColor: "{colors.vermilion-light}"
    typography: "{typography.status-label}"
  text-field-surface:
    backgroundColor: "{colors.elevated-light}"
    textColor: "{colors.ink-light}"
    rounded: "{rounded.field}"
---

# Design System: Daily Log

## Overview

**Creative North Star: "The Gallery Checklist"**

Daily Log is designed like a museum exhibition checklist resting directly on the macOS desktop: calm warm-stone paper in Light appearance and matte gallery slate in Dark appearance, ruled solely by hairline dividers and clear typographic rank.

The interface rejects nested rounded cards, pastel pill stacks, status dots, emojis, and decorative icon badges. Color appears strictly where state or action demands attention—primary submit actions, live microphone recording, missing-project validation, active `EXPERIMENT` profile markers, and semantic `TaskStatus` text labels.

**Key Characteristics:**
- Monochrome macOS SF Symbols (`mic`, `terminal`, `sparkles`, `gearshape`) in the popover toolbar with subtle hover states and no outer boxes.
- Flat hairline-separated rows (`HairlineDivider`) replacing boxed card stacks across Today's list, Organize, Digest, Setup, and Settings.
- Exact `TaskStatus` raw text labels (`Completed`, `In Progress`, `Not Started`, `Tomorrow`, `Blocked`) colored directly via ink color without dots or capsules.
- Clear separation of duties: the `400 pt` popover owns Today's log and daily capture; dedicated `480 pt` Setup and `520×580` Settings windows own multi-profile and Experiment server configuration.

## Colors

Restrained adaptive palette tuned for all-day legibility under Light and Dark macOS appearances (`GalleryTheme` in `Sources/DailyLog/Views/Components.swift`).

### Primary & Semantic
- **Gallery Vermilion** (`#C84B31` Light / `#E06246` Dark; text-safe `#B33F27` Light `accentText`): Primary actions (`Organize`, `Send`, `Save & Connect`, `Review`), live recording mic icon, unassigned project warnings, `In Progress` status text, and `EXPERIMENT` indicator.
- **Archival Green** (`#1F7A4C` Light / `#4CA676` Dark): `Completed` status text, completion checkmark, and verified connection status.
- **Drafting Cobalt** (`#2563EB` Light / `#60A5FA` Dark): `Tomorrow` status text.
- **Errata Red** (`#B91C1C` Light / `#F87171` Dark): `Blocked` status text and error banners.

### Neutral
- **Canvas** (`#F6F5F0` Light / `#17181A` Dark): Root background across popover, voice panel, setup window, and settings.
- **Elevated Field** (`#EFECE4` Light / `#202225` Dark): Quiet recessed fill reserved for multi-line `TextEditor` and text inputs.
- **Ink** (`#18181B` Light / `#ECEBE6` Dark): Primary text, headings, and active controls.
- **Muted Ink** (`#6B6B70` Light / `#949499` Dark): Secondary labels, section headers, counts, `Not Started` status text, and inactive toolbar icons.
- **Hairline** (`#18181B` @ 9% Light / `#ECEBE6` @ 10% Dark) & **Row Hairline** (`6.5%` / `7%`): `1 px` structural and row dividers.

### Named Rules
**The Ink-Only Status Rule.** `TaskStatus` values (`Completed`, `In Progress`, `Not Started`, `Tomorrow`, `Blocked`) communicate state purely through semantic text color and weight—never add dots, badges, or background capsules.

## Typography

Native macOS `SF Pro Text` carries the entire UI, paired with `SF Mono` (`.monospacedDigit()`) strictly for timers, task counters, shortcuts, and server URLs/headers.

### Hierarchy
- **Window Title** (`15 pt`, semibold): Dedicated Setup window header (`Connect Daily Log`).
- **Task & Input Body** (`13 pt`, regular): Editable task lines, notes editors, and Settings field values.
- **Action & Header** (`12 pt`, medium/semibold): Popover day label (`Today`), sub-headers, and primary/secondary text buttons.
- **Status & Metadata** (`11 pt`, medium): Colored `TaskStatus` labels, helper captions, and footer metadata.
- **Section Index** (`10 pt`, semibold, `0.8–0.9` tracking, uppercase): Project headings (`MOBILE APP`), Setup/Settings section heads, and `EXPERIMENT`.

## Layout

- **Menu Bar Popover (`MenuContent`):** `400 pt` fixed width, single-row header (`‹ Today ›`, optional `EXPERIMENT`, monochrome SF Symbols), flat `AddBar`, optional 1-line digest notice, scrollable `TaskList`, quiet footer.
- **Voice Capture Panel (`VoiceCapturePanel`):** `440 pt` floating `NSPanel` (`mic` header, duration + 28-bar hairline waveform while recording with `Cancel` / active `mic.fill`; transitions directly on stop to the editable transcript with `Cancel` / inactive `mic` / send `arrow.up.circle.fill`).
- **Connection Setup (`ConnectionSetupView`):** `480 pt` dedicated `setup` window for initial server & Experiment configuration.
- **Settings (`SettingsView`):** `520×580` window with underline tab strip (`General`, `Connections`, `Voice & AI`, `Digest`) and aligned `124 pt` label columns.

## Elevation & Depth

Surfaces are **flat with hairline separation**. Do not use drop shadows, glowing focus halos, or nested rounded cards inside windows. Only the floating `VoiceCapturePanel` uses a native system `NSPanel` shadow + `1 px` `GalleryTheme.hairline` outline to separate from arbitrary desktop windows.

## Shapes

- **Panel Frame:** `12 pt` continuous corner radius on `VoiceCapturePanel`.
- **Recessed Input Surfaces:** `6 pt` continuous corner radius with `1 px` `GalleryTheme.hairline` border (`TextEditor` and setup/settings fields).
- **Rows & Dividers:** Unrounded full-bleed `1 px` `HairlineDivider` rules.

## Components

- **`ToolbarIconButton`:** `26×24 pt` borderless monochrome SF Symbol button (`mic`, `terminal`, `sparkles`, `gearshape`) with subtle hover fill (`GalleryTheme.ink` @ 5%).
- **`StatusMenu` / `StatusChip`:** Borderless menu rendering plain semantic colored `TaskStatus.rawValue` text.
- **`ProjectMenu`:** Borderless inline picker showing selected project or `GalleryTheme.accent` `"Project"` when unassigned.
- **`DraftRow`:** Flat hairline-bottom row with native checkbox, editable `TextField`, `ProjectMenu`, and `StatusMenu`.
- **`RollingWaveform` & `AudioMeterBar`:** `2 px` hairline audio bars in `GalleryTheme.accent` and muted `GalleryTheme.mutedInk`.

## Do's and Don'ts

### Do:
- **Do** preserve exact `TaskStatus` strings (`Not Started`, `In Progress`, `Tomorrow`, `Completed`, `Blocked`) and existing workflow terminology.
- **Do** test both Light (`#F6F5F0`) and Dark (`#17181A`) adaptive colors whenever adjusting views.
- **Do** keep multi-profile / Experiment server setup inside `ConnectionSetupView` (`setup` window) and `SettingsView`.

### Don't:
- **Don't** wrap task groups, draft rows, or settings rows inside rounded card containers.
- **Don't** add emojis, status dots, background capsules, or gradient tiles to icons or labels.
- **Don't** re-introduce a separate `"Edit Text"` button or helper clutter under the Voice Capture waveform.
