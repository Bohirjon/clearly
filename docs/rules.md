# Writing a rule

Rules are JSON files in `Packages/Clearly/Sources/ClearlyCore/Resources/Rules/`. A new toolchain or cache is usually a rule, not code.

**Every new rule needs at least one `references` link** (official docs or the tool's source) that supports the path and what happens when it is deleted. A rule whose path you cannot source does not ship.

A file looks like this:

```json
{
  "schemaVersion": 1,
  "rules": [
    {
      "id": "npm.cache",
      "title": "npm cache",
      "category": "developer",
      "group": "npm",
      "paths": ["~/.npm/_cacache"],
      "safety": "safe",
      "regrowth": "redownloads",
      "action": "delete",
      "explanation": "Packages npm downloaded before.",
      "ifDeleted": "npm downloads them again when a project needs them.",
      "references": ["https://docs.npmjs.com/cli/commands/npm-cache"]
    }
  ]
}
```

Unknown keys are errors, so a typo fails validation instead of being ignored.

## Fields

| Field | Type | Default | Meaning |
|---|---|---|---|
| `id` | string | required | Unique across all rule files, e.g. `xcode.derived-data`. |
| `title` | string | required | Short name shown in the list. Not empty. |
| `category` | string | required | `developer`, `caches`, `apps`, `leftovers`, `downloads` or `system`. |
| `group` | string | required | Heading the item is listed under, e.g. `Xcode`. |
| `paths` | array of string | required | Each starts with `~/`, may use `*` (one path component each), and may not contain `..`. No brace globs. |
| `granularity` | string | `whole` | `whole`: one item, all matches summed. `each`: one item per matched path. |
| `safety` | string | required | `safe`, `review` or `keep`. See below. |
| `regrowth` | string | required | `regenerates`, `redownloads` or `gone`. |
| `action` | string | required | `delete` or `trash`. `command` is reserved for detectors and rejected in data. |
| `explanation` | string | required | What this is, in plain words. Not empty. |
| `ifDeleted` | string | required | What happens after it is deleted. Not empty. |
| `deleteContentsOnly` | bool | `false` | Delete what is inside, keep the folder. |
| `minAgeDays` | int | `0` | For `each`: skip matches modified more recently than this. |
| `minSizeMB` | int | `0` | For `each`: skip matches smaller than this (allocated size). |
| `excludeApple` | bool | `false` | Skip matches named `com.apple.*` or `group.com.apple.*`, and Apple folders without that prefix (`appleCacheNames` in `known-apps.json`, such as `CloudKit`). |
| `catchAll` | bool | `false` | Lowest precedence, for broad rules like "Other app caches". |
| `references` | array of string | `[]` | Links that back up the rule. |
| `inUse` | object | `{}` | In-use checks, see below. |

`inUse` keys:

| Field | Type | Default | Meaning |
|---|---|---|---|
| `apps` | array of string | `[]` | Bundle IDs. The item is Keep while any of these apps runs. |
| `processes` | array of string | `[]` | Executable names. The item is Keep while any runs. |
| `modifiedWithinHours` | number or null | `null` | Keep the item if it changed within this many hours. |
| `ownerAppRunning` | bool | `false` | For `each`: Keep a match while the app whose bundle ID equals its folder name runs. |

Example with filters and checks:

```json
{
  "id": "caches.other-apps",
  "title": "Other app caches",
  "category": "caches",
  "group": "App caches",
  "paths": ["~/Library/Caches/*"],
  "granularity": "each",
  "minSizeMB": 50,
  "excludeApple": true,
  "catchAll": true,
  "inUse": { "ownerAppRunning": true },
  "safety": "safe",
  "regrowth": "regenerates",
  "action": "delete",
  "explanation": "Temporary files that apps keep so they run faster.",
  "ifDeleted": "Each app makes them again when it needs them.",
  "references": ["https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/FileSystemProgrammingGuide/FileSystemOverview/FileSystemOverview.html"]
}
```

## Safety levels

- `safe`: regenerates or downloads again on demand. Preselected. Needs a `references` link, or a stated reason in the PR.
- `review`: user data, or costly to recreate. Never preselected. The explanation says what is lost.
- `keep`: in use or required right now. Not selectable; Clearly shows why. In practice the in-use checks set this at scan time.

## Regrowth labels

| Value | Shown as |
|---|---|
| `regenerates` | Comes back on its own |
| `redownloads` | Downloads again when needed |
| `gone` | Gone for good |

An item with action `trash` must have `regrowth` set to `gone`.

## Actions

- `delete`: for regenerable data.
- `trash`: for anything the user made or installed (downloads, apps, backups). Recoverable from the Trash.

Clearly never touches `com.apple.*` or `group.com.apple.*` items, even when a rule names them. It works only inside your home folder; the one exception is moving an app you own from `/Applications` to the Trash.

## Overlaps

Each path belongs to exactly one finding. Precedence is specific rule, then detector, then catch-all rule. Between rules, the longer matching path prefix wins. A path that contains or sits inside an already claimed path is dropped from the later finding. A catch-all rule never offers a path that a specific rule's pattern covers, even when that rule found nothing there (so "Other app caches" never offers `~/Library/Caches/JetBrains`).

## Adding a project kind

Old project build folders are found by a detector, not by rules. Its kinds live in `Packages/Clearly/Sources/ClearlyCore/Resources/projects.json`:

```json
{
  "schemaVersion": 1,
  "kinds": [
    {
      "id": "rust",
      "title": "Rust",
      "markers": ["Cargo.toml"],
      "folders": ["target"],
      "ifDeleted": "Cargo rebuilds it on the next `cargo build`."
    }
  ]
}
```

| Field | Meaning |
|---|---|
| `id` | Unique name for the kind. |
| `title` | Shown to the user. |
| `markers` | File names that mark a project folder. `*.ext` matches by extension, e.g. `*.csproj`. Any one is enough. |
| `folders` | Build folder names next to the marker file. |
| `ifDeleted` | What happens after deletion, in plain words. |

A folder is offered only when the project has not been touched for 30 days. Keep `folders` to folders the tool recreates; never put source or user data there. Cite the tool's docs for the folder in the PR. Unlike rules, this file has no validator: if it does not decode, no kinds load, so run `clearly scan --json` and check that your kind shows up.

## Rules or detectors

A rule covers fixed paths with the fixed checks above. Anything that has to read what it matched (a config file, a process's arguments, a companion file) is a detector, written in code.

## `schemaVersion`

Every file is `{ "schemaVersion": 1, "rules": [ ... ] }`. Adding an optional key is a minor change within version 1. Any other change bumps `schemaVersion`, and the app keeps loading the previous version for one release.

## Test a rule

```sh
swift run --package-path Packages/Clearly clearly rules validate path/to/rules.json
swift run --package-path Packages/Clearly clearly scan --json
```

`clearly rules validate` runs the same checks as the app's rule loader: unknown keys, duplicate ids, paths outside `~/`, `..`, empty text, `command` in data, `trash` without `gone`, and `safe` without `references` (a warning). `clearly scan --json` shows whether your rule matches anything on your Mac, and with what size and safety.
