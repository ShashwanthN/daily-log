# Profile file format (v1)

Daily Log can export a connection profile — or all of them — to a portable, credential-free `.dailylog` JSON file and import it on another Mac. This document describes format version 1 exactly as implemented in `Sources/DailyLog/Models/ProfileExchange.swift` (encoding/decoding, validation, limits) and the UI that uses it. `.json` files with the same contents are also accepted by the import panels and drag-and-drop.

The pure core (`ProfileExchange`) only builds, encodes, parses and validates values. It never reads or writes the Keychain or UserDefaults, never touches the network, and never activates a profile. Saving happens only after the user confirms in the import sheet.

## Envelope

A profile file is UTF-8 JSON with this top-level shape:

```json
{
  "format": "dailylog.profile",
  "version": 1,
  "exportedAt": "2026-01-15T09:00:00Z",
  "profiles": []
}
```

(`profiles` holds one or more `SharedProfile` objects; an empty array is rejected on import.)

| Field | Type | Rules |
|---|---|---|
| `format` | String | Must be exactly `dailylog.profile`. Exports use `ProfileBundle.formatID`. |
| `version` | Int | Current version is `1` (`ProfileBundle.currentVersion`). A file with a higher version is rejected with "This profile file was made by a newer Daily Log (format vN). Update the app and try again." Versions `<= 1` are accepted. |
| `exportedAt` | String | ISO-8601 UTC timestamp from export time. Informational only; import does not check it. |
| `profiles` | `[SharedProfile]` | Required. Empty is rejected with "This profile file doesn't contain any profiles." At most `maxProfiles` (50) are read; the rest are listed as skipped with "Only the first 50 profiles were read." |

Exports are pretty-printed JSON with sorted keys and unescaped slashes (`ProfileExchange.encode`). Key order does not matter on import.

## Profile object (`SharedProfile`)

Every field and the destination kinds that use it:

| Field | Type | Used by | Rules on import |
|---|---|---|---|
| `name` | String | all | Trimmed; capped at `maxNameLength` (80) characters. Empty becomes the destination's display name (`Daily Log API`, `Custom webhook`, or `Local files`). Duplicate names (case-insensitive, against the importing Mac's existing profiles and earlier profiles in the same file) are renamed with ` (2)`, ` (3)`, … using the base name before the cap; a warning "Renamed to “…” because that name was already used." is added. |
| `destination` | String | all | `standardAPI`, `webhook`, or `localFile` (`DestinationKind` raw values). Defaults to `standardAPI` when omitted in a hand-written file. Unknown values reject that profile ("unknown destination “…”."). |
| `environment` | String | API, webhook (ignored by local files UI) | `Standard` or `Experiment` (`EnvironmentKind` raw values, capitalized). Missing or unrecognized values fall back to `Standard` without a warning. |
| `baseURL` | String? | `standardAPI` only | Export sets it only for API profiles (`null`/omitted otherwise). Required, trimmed, and must be an `http` or `https` URL with a host; otherwise the profile is rejected ("the server URL is missing or isn't an http(s) address."). |
| `apiPrefix` | String? | `standardAPI` only | Export sets it only for API profiles. Defaults to `/api` when omitted; trimmed. |
| `webURL` | String? | `standardAPI` only | Export sets it only for API profiles (omitted when nil). Optional; if non-empty and not a valid `http(s)` URL it is ignored with "Ignored an invalid web URL." |
| `auth` | `SharedAuth` | API, webhook (local files always use `none`) | Missing defaults to `{"mode":"bearer"}` in a hand-written profile. Unknown modes reject the profile ("unknown auth mode “…”."). See [Authentication](#authentication). |
| `headers` | `[SharedHeader]` | API, webhook | Custom request headers; exported for every profile from `customHeaders`. Only the first `maxHeaders` (20) are read. For `localFile` profiles, import clears headers and blanked-header warnings. See [Custom headers](#custom-headers). |
| `webhook` | `WebhookConfig`? | `webhook` only | Export sets it only for webhook profiles. Required for webhook profiles ("the webhook settings are missing."). See [Webhook settings](#webhook-settings). |
| `localFile` | `LocalFileConfig`? | `localFile` only | Export sets it only for local-file profiles. Required for local-file profiles ("the local file settings are missing."). See [Local file settings](#local-file-settings). |
| `statusMapping` | `[String: String]` | all | Canonical status → destination label. Only the five canonical keys are kept; values are trimmed, blank values ignored, labels truncated to 60 characters. Unknown keys are ignored. Missing/empty means canonical labels. See [Status mapping](#status-mapping). |
| `customFields` | `[CustomFieldDef]` | all | Flat fields, sanitized on import to at most 3. See [Custom fields](#custom-fields). |

Optional fields that are `nil` are omitted from exported JSON (Swift's synthesized `encodeIfPresent`). Non-optional fields (`name`, `destination`, `environment`, `auth`, `headers`, `statusMapping`, `customFields`) are always present, including empty arrays and `{}`.

A hand-written profile can omit nearly everything: `SharedProfile`'s decoder supplies defaults for missing keys (`name` `""`, `destination` `standardAPI`, `environment` `Standard`, `auth` bearer, empty headers/status mapping/custom fields). If the JSON cannot be decoded into the envelope/profile shape at all, the whole file is treated as not a profile file.

## Authentication

`SharedAuth.mode` is one of four strings. Exported files include only the fields that apply to the mode:

| Mode | Fields | Import defaults |
|---|---|---|
| `bearer` | `mode` | — |
| `apiKey` | `mode`, `header`, `prefix` | `header` defaults to `X-API-Key`; `prefix` defaults to `""` |
| `cookie` | `mode`, `cookieName`, `sendOrigin` | `cookieName` defaults to `session`; `sendOrigin` defaults to `true` |
| `none` | `mode` | — |

Examples (one `auth` object per line):

```text
{ "mode": "bearer" }
{ "mode": "apiKey", "header": "X-API-Key", "prefix": "" }
{ "mode": "cookie", "cookieName": "session", "sendOrigin": true }
{ "mode": "none" }
```

The credential itself (Bearer token, API key value, cookie value) is never part of `auth` or any exported field; it lives only in the macOS Keychain on the importing Mac. Local-file profiles are forced to `authMode = .none` on import, regardless of what the file says.

## Custom headers

Each `SharedHeader` object is:

```json
{ "name": "X-Org", "value": "example-org", "enabled": true }
```

- `name` is required. After trimming it must be 1–100 ASCII characters using HTTP token characters (`A–Z a–z 0–9 ! # $ % & ' * + - . ^ _ \` | ~`). Invalid names are skipped with a warning ("Skipped a header with an invalid name.").
- `value` is optional and defaults to `""`. Values containing a carriage return or line feed are skipped with a warning ("Skipped header “Name” because its value contains a line break.").
- `enabled` is optional and defaults to `true`.

### Sensitive header blanking

On export, `ProfileExchange.isSensitiveHeader(_:)` checks whether the lowercased header name **contains any** of these fragments:

`authorization`, `cookie`, `token`, `secret`, `key`, `password`, `auth`, `session`, `credential`

A matching header keeps its `name` and `enabled` flag, but its `value` is exported as `""`. On import, any header whose value is empty and whose name matches the same heuristic is listed in the import preview's `blankedHeaders` and shown as "Needs a value: …".

This is a name-based heuristic with known limits:

- It can blank harmless headers whose names happen to contain a fragment (for example `X-Monkey` contains `key`, and `X-Author` contains `auth`).
- It cannot detect secrets stored in headers whose names do not match (for example `X-Org` with a private identifier, or `X-Tenant`), in URL query strings, in webhook body templates, in project names, in folder paths, or in custom-field options/defaults.
- Always inspect an exported file before sharing it. The save panel message reminds the exporter: "This file contains no credentials, but check it before sharing it publicly."

## Webhook settings

`webhook` applies only when `destination` is `webhook`. All fields tolerate omission in hand-written files:

| Field | Default | Rules on import |
|---|---|---|
| `url` | `""` | Required, trimmed, must be an `http(s)` URL; otherwise the profile is rejected ("the webhook URL is missing or isn't an http(s) address."). Supports `{{date}}` and other template tokens. |
| `method` | `POST` | Stored as provided (trimmed); validated by the destination/editor when testing or sending. |
| `contentType` | `application/json` | Stored as provided; validated by the destination/editor. |
| `bodyTemplate` | the default JSON template (see example) | Max `maxTemplateLength` (20,000) characters; longer rejects the profile ("the body template is too long."). Template problems (unknown tokens, quoted JSON tokens, invalid rendered JSON) do not reject the profile; the first problem adds a warning ("The body template has a problem: …"). |
| `projectNames` | `[]` | Trimmed, blank entries dropped, capped at `maxProjectNames` (50). |
| `read` | omitted / `null` | Optional read endpoint. Omitted means write-only. |

`read` (`WebhookReadConfig`) fields and defaults: `url` (required for a read config), `method` (`GET`), `itemsPath` (`""`), `idKey` (`id`), `titleKey` (`title`), `statusKey` (`status`), `projectKey` (`project`). The read `url` supports `{{date}}`. If the read URL (with `{{date}}` substituted for validation) is not an `http(s)` URL, the read endpoint is dropped and a warning is added ("Dropped the read endpoint because its URL isn't an http(s) address.").

## Local file settings

`localFile` applies only when `destination` is `localFile`. Fields and defaults:

| Field | Default | Rules on import |
|---|---|---|
| `folderPath` | `""` | Required after `~` expansion. `~` and `~/...` expand to the importing Mac's home directory; the result must start with `/` (absolute), otherwise the profile is rejected ("the folder isn't an absolute path."). Export abbreviates the exporting Mac's home directory prefix to `~` (so `/Users/tester/Documents/Daily Log` exports as `~/Documents/Daily Log`). |
| `format` | `markdown` | `markdown` or `jsonl` (`LocalFileFormat` raw values). |
| `fileNameTemplate` | `{{date}}` | File name template (without extension); supports `{{date}}`. |
| `groupByProject` | `true` | Boolean. |

For local-file profiles import clears `customHeaders` and the blanked-header list, and forces `authMode = .none`. `environment` is exported as stored but not used by the local-files UI.

## Status mapping

`statusMapping` is a JSON object keyed by the five canonical statuses:

`Not Started`, `In Progress`, `Tomorrow`, `Completed`, `Blocked`

Values are destination labels for those statuses (for example `"Completed": "Done"`). Export writes only keys with non-empty trimmed labels (all five canonical keys are considered). On import, keys outside the five canonical statuses are ignored, values are trimmed, blank values are ignored, and labels are truncated to 60 characters. Missing or empty object means canonical labels everywhere.

## Custom fields

`customFields` is sanitized by `CustomFieldDef.sanitized` on import:

- At most `CustomFieldDef.maxCount` = **3** fields.
- `key`: required; normalized to lowercase letters, digits and underscore. Blank keys, reserved keys, and duplicate keys (after normalization) are dropped. Reserved keys: `task`, `project`, `project_id`, `status`, `date`, `start_time`, `end_time`, `reference`, `comments`, `entries`.
- `label`: whitespace-collapsed, capped at 40 characters; defaults to the key when empty.
- `options`: optional; choice field when non-empty. Options are whitespace-collapsed, blanks removed, de-duplicated case-insensitively, each capped at 80 characters, and capped at `maxOptions` = **12**.
- `defaultValue`: optional; must match an option for choice fields, otherwise blanked. Free-text defaults are collapsed and capped at 80 characters.
- `id`: a UUID. Exported `CustomFieldDef` objects include their `id`; it is optional in hand-written files (a new UUID is generated when absent) and preserved when present. It identifies the field only inside its profile; it is not a profile identifier.

If sanitizing drops or changes the number of fields, import adds a warning ("Some custom fields were dropped because they were invalid or over the limit of 3.").

## Import validation and limits

Constants in `ProfileExchange`:

| Constant | Value | Effect |
|---|---|---|
| `maxFileBytes` | 1,000,000 | Files larger than this are rejected with "This file is too large to be a profile file." The open panel and drag-and-drop check file size before reading. |
| `maxProfiles` | 50 | Only the first 50 profiles in `profiles` are processed; extra entries appear as skipped ("Only the first 50 profiles were read."). |
| `maxHeaders` | 20 | Only the first 20 headers are read; extras are ignored. |
| `maxNameLength` | 80 | Profile name base is truncated to 80 characters before uniqueness suffixing. |
| `maxTemplateLength` | 20,000 | Longer webhook `bodyTemplate` rejects that profile. |
| `maxProjectNames` | 50 | Webhook `projectNames` are capped at 50. |

Additional limits: header name max 100 characters; status labels max 60 characters; custom fields max 3, options max 12, label max 40, option/value max 80.

### Whole-file errors (`ProfileExchangeError`)

| Error | Message | When |
|---|---|---|
| `tooLarge` | "This file is too large to be a profile file." | Over `maxFileBytes`. |
| `unreadable(String)` | "Couldn't read the profile file: …" | Not valid JSON ("it isn't valid JSON."), or the file could not be read. |
| `notAProfileFile` | "This isn't a Daily Log profile file." | Valid JSON but wrong envelope/shape, or `format` is not `dailylog.profile`. |
| `newerVersion(Int)` | "This profile file was made by a newer Daily Log (format vN). Update the app and try again." | `version` > 1. |
| `empty` | "This profile file doesn't contain any profiles." | `profiles` is empty. |
| `nothingValid([String])` | "None of the profiles in this file could be imported. …" | Every profile in the file was rejected; the reasons are included. |

### Per-profile rejection and warnings

An invalid profile is skipped while valid profiles in the same file remain importable; skipped entries are shown in a collapsed **Skipped (N)** section as `“Name”: reason`. Rejection reasons include:

- `unknown destination “…”`
- `unknown auth mode “…”`
- `the server URL is missing or isn't an http(s) address.`
- `the webhook settings are missing.`
- `the webhook URL is missing or isn't an http(s) address.`
- `the body template is too long.`
- `the local file settings are missing.`
- `the folder isn't an absolute path.`

Warnings attached to an accepted `ImportedProfile` (shown on its card in the import sheet):

- Renamed because the name was already used.
- Ignored an invalid web URL.
- Dropped the read endpoint because its URL isn't an http(s) address.
- Skipped a header with an invalid name.
- Skipped header “Name” because its value contains a line break.
- Some custom fields were dropped because they were invalid or over the limit of 3.
- The body template has a problem: … (first validation problem).

Empty values for sensitive headers are reported separately as `blankedHeaders` ("Needs a value: …"), not as warnings; `needsCredential` is true when the profile's auth mode requires a credential (bearer, API key, or cookie).

## Imported profiles

`ProfileExchange.preview(data:existingNames:homeDirectory:makeID:)` returns an `ImportPreview` with accepted `ImportedProfile`s and rejected strings. Each accepted profile:

- gets a **fresh UUID** (`makeID` defaults to `UUID()`), so importing never collides with existing profiles or Keychain accounts;
- gets a unique name (numeric suffix + warning) based on existing profile names and earlier accepted profiles;
- has its destination validated and normalized as described above;
- is **not** active, not saved, and has no credential. Saving is done by the UI only after the user confirms.

The confirmation sheet (`Views/Destinations/ProfileImportSheet.swift`) is the trust boundary. It shows:

- the notice: "Only import files from people you trust. These profiles will send your tasks to the addresses shown.";
- one flat card per accepted profile, using `ProfileImportSummary`: name, destination kind, environment label when `Experiment`, where it sends (server host/port from `baseURL`; webhook host plus read host or "write-only"; local folder path — never query strings, paths, or user info from URLs), auth mode display name, custom header **names** (never values), custom-field labels, status-mapping summary, warnings, "You'll add your own credential after importing" when a credential is required, and "Needs a value: <names>" for blanked sensitive headers;
- a per-profile include checkbox (default on);
- a collapsed **Skipped (N)** section with rejection reasons;
- **Cancel** and **Import N Profiles** (singular "Import 1 Profile" when one is selected; disabled when none are selected).

## What is never exported

- **Credentials** of any kind (Bearer tokens, API keys, cookie values). Credentials live in Keychain, not on `ServerProfile`, and `ProfileExchange.export` never touches Keychain.
- **Profile IDs** (`ServerProfile.id` / the importing Mac's UUIDs). Import generates new IDs.
- **Keychain entries**, **LocalLedger** task/project history, tasks, projects, digest watermarks, sent-note lines, active-profile selection, and app settings/preferences.
- Destination-irrelevant config: `baseURL`, `apiPrefix`, and `webURL` are only exported for API profiles; `webhook` only for webhook profiles; `localFile` only for local-file profiles.
- Sensitive header **values** (blanked as described above; the names are kept so the importer knows what to fill in).

Note: exported custom-field objects do include their own `CustomFieldDef.id` UUID (see [Custom fields](#custom-fields)). That identifier is not a profile identifier and is not a credential, but it is present in v1 files.

## Example: Daily Log API profile

```json
{
  "exportedAt" : "2026-01-15T09:00:00Z",
  "format" : "dailylog.profile",
  "profiles" : [
    {
      "apiPrefix" : "/api",
      "auth" : {
        "header" : "X-API-Key",
        "mode" : "apiKey",
        "prefix" : ""
      },
      "baseURL" : "https://tasks.example.com",
      "customFields" : [
        {
          "defaultValue" : "Internal",
          "id" : "11111111-1111-1111-1111-111111111111",
          "key" : "category",
          "label" : "Category",
          "options" : [
            "Client",
            "Internal"
          ]
        },
        {
          "defaultValue" : "",
          "id" : "22222222-2222-2222-2222-222222222222",
          "key" : "tags",
          "label" : "Tags",
          "options" : [

          ]
        }
      ],
      "destination" : "standardAPI",
      "environment" : "Standard",
      "headers" : [
        {
          "enabled" : true,
          "name" : "X-Org",
          "value" : "example-org"
        },
        {
          "enabled" : true,
          "name" : "Authorization",
          "value" : ""
        }
      ],
      "name" : "Team API",
      "statusMapping" : {
        "Completed" : "Done",
        "In Progress" : "Doing"
      },
      "webURL" : "https://tasks.example.com/app"
    }
  ],
  "version" : 1
}
```

The `Authorization` header value was blanked on export; `X-Org` is non-sensitive and was kept.

## Example: Custom webhook profile

```json
{
  "exportedAt" : "2026-01-15T09:00:00Z",
  "format" : "dailylog.profile",
  "profiles" : [
    {
      "auth" : {
        "mode" : "bearer"
      },
      "customFields" : [
        {
          "defaultValue" : "",
          "id" : "33333333-3333-3333-3333-333333333333",
          "key" : "category",
          "label" : "Category",
          "options" : [
            "Client",
            "Internal"
          ]
        }
      ],
      "destination" : "webhook",
      "environment" : "Standard",
      "headers" : [

      ],
      "name" : "Team Webhook",
      "statusMapping" : {
        "Completed" : "Done"
      },
      "webhook" : {
        "bodyTemplate" : "{\n  \"task\": {{task}},\n  \"project\": {{project}},\n  \"status\": {{status}},\n  \"date\": {{date}},\n  \"start_time\": {{start_time}},\n  \"end_time\": {{end_time}}\n}",
        "contentType" : "application/json",
        "method" : "POST",
        "projectNames" : [
          "Alpha",
          "Beta"
        ],
        "read" : {
          "idKey" : "id",
          "itemsPath" : "data.tasks",
          "method" : "GET",
          "projectKey" : "project",
          "statusKey" : "status",
          "titleKey" : "title",
          "url" : "https://hooks.example.com/tasks?date={{date}}"
        },
        "url" : "https://hooks.example.com/tasks/{{date}}"
      }
    }
  ],
  "version" : 1
}
```

`bodyTemplate` is the default JSON template from `WebhookConfig.defaultBodyTemplate`; it can be omitted in hand-written files to get the same default.

## Example: Local files profile

```json
{
  "exportedAt" : "2026-01-15T09:00:00Z",
  "format" : "dailylog.profile",
  "profiles" : [
    {
      "auth" : {
        "mode" : "none"
      },
      "customFields" : [

      ],
      "destination" : "localFile",
      "environment" : "Standard",
      "headers" : [

      ],
      "localFile" : {
        "fileNameTemplate" : "{{date}}",
        "folderPath" : "~/Documents/Daily Log",
        "format" : "markdown",
        "groupByProject" : true
      },
      "name" : "Team Files",
      "statusMapping" : {

      }
    }
  ],
  "version" : 1
}
```

## Writing a file by hand

- Start from the minimal envelope: `format` must be `dailylog.profile`, `version` `1`, `exportedAt` any ISO-8601 string (can be `""`), `profiles` non-empty.
- Omitted fields use defaults. Handy minimum for an API profile:
  ```json
  {"format":"dailylog.profile","version":1,"exportedAt":"2026-01-15T09:00:00Z",
   "profiles":[{"name":"Team","destination":"standardAPI","baseURL":"https://tasks.example.com","auth":{"mode":"bearer"}}]}
  ```
  That imports with `apiPrefix` `/api`, identity status mapping and no custom fields.
- Always specify `auth` explicitly; omitting it defaults to `bearer`. Use `{"mode":"none"}` for none.
- `destination` is required for webhook/localFile profiles, along with `webhook` / `localFile`. A webhook needs at least `{"url":"https://hooks.example.com/tasks"}` (other webhook fields take defaults).
- A local-file profile needs `localFile.folderPath` as an absolute path or `~/...`; other local-file fields take defaults.
- To avoid blanked sensitive headers, do not use header names containing `authorization`, `cookie`, `token`, `secret`, `key`, `password`, `auth`, `session`, or `credential` for non-secret values; importers will be told to fill them in.
- For JSON webhook templates, write tokens unquoted (`{{task}}`), because tokens expand to complete JSON string literals.
- Stick to example hosts such as `tasks.example.com` and `hooks.example.com` in docs or shared samples; never put real credentials, tokens, or private hostnames in a profile file meant to be shared.
- Saved file extension: `.dailylog` (the panels also allow `.json`).

## Security notes

- **Trust model.** A profile file is configuration, not code, but importing it points the recipient's Daily Log at the addresses in the file. The confirmation sheet is the trust boundary: every accepted profile is shown with its destination host/folder, auth mode, header names, custom fields, status mapping, and warnings before anything is saved. Profiles in a file can be unchecked individually. Nothing is imported on open/drop until the sheet is confirmed.
- **No credentials.** Export never writes secrets. Import never reads or writes the Keychain and never writes a credential; `saveProfile` is called with `credential: nil`. Credential gates remain in place — imported profiles that need a bearer token, API key, or cookie show "You'll add your own credential after importing" and remain in the signed-out/setup state until the user enters one and tests/saves.
- **No auto-activation or sending.** Core import has no side effects. In Settings → Connections, confirmed profiles are saved inactive unless the store had **no** profiles at all, in which case the first imported profile is made active. In the first-run setup window, confirmed profiles are saved inactive and the first is loaded into the form for review; pressing **Save & Connect** activates it the same as a hand-entered profile. No network request is made during preview/import, and no task is sent.
- **Where things go on disk.** Exported files are written atomically by `NSSavePanel`/`ProfileFilePanels.exportProfiles` only after the user chooses a destination. Import reads one file chosen by the user (or dropped on the Connections tab), checking extension and the 1 MB size limit before reading. No other files are read or modified.
- **Sensitive-header heuristic limits.** As above, blanking is by name substring only; review the file before sharing and expect to fill in any blanked header after import.
