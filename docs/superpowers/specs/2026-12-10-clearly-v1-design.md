# Clearly v1 — Design

*"Clearly" is a working name.* Status: draft for approval. Date: 2026-12-10.

## 1. Intent

When a Mac fills up, people either poke around Finder (slow, scary) or press one
big "Clean" button in a tool they don't fully trust. Clearly is the Mac storage
cleaner that **tells you why**: every item it finds says what it is, what happens
if you delete it, and whether it's safe — and it checks that nothing is using it
before it deletes.

Origin: a manual cleanup of a developer Mac (98% full → 213 GB free). Almost all
of the space came from developer tooling (NuGet, Xcode test simulators, Android
emulators, .NET workloads, JetBrains). The deletions that mattered were safe only
because of context: which SDK a project pins, which simulator an agent is using,
which emulator is booted. That context, made visible, is the product.

## 2. Users

- **Developers first** (the wedge): biggest wins, worst served by existing tools,
  most likely to recommend it.
- **General Mac users**: pulled in by the System Data explainer, app-leftovers
  finder, unused apps, and old downloads.

Success for v1: on a full developer Mac, a user frees most of the reclaimable
space in one session, understands every item they deleted, and nothing they
needed breaks.

## 3. Goals, non-goals, anti-goals

**Goals**
- Find reclaimable space across developer toolchains, app/browser caches, app
  leftovers, unused apps, old downloads/installers, iPhone backups, Trash.
- For every item: plain-language explanation, what happens if deleted, size,
  safety level.
- In-use checks at scan time and again right before deletion.
- Reversible where it matters: user-made files go to Trash; regenerable caches
  are deleted.
- A history of everything deleted.

**Non-goals (v1)**
- Low-space alerts / menu bar / background monitoring.
- Duplicate finder, disk treemap, project build-folder sweeper.
- Anything needing admin rights (e.g. `/usr/local/share/dotnet` SDKs, local
  snapshot deletion).
- Windows/Linux. App Store version.

**Anti-goals (failure even if it "works")**
- Breaking something the user needed (a pinned SDK, a running emulator, an app's
  login/settings).
- Inflated or scary numbers ("12 GB of junk!"); counting caches that regrow in a
  day as a big win without saying so.
- "Speed up your Mac", RAM freeing, malware scanning, upsell nags.
- Any network traffic except update checks. Scan results, paths and history never
  leave the Mac. The only connection is a daily update check (Sparkle), which the
  user can turn off in Settings.

## 4. Constraints

- Native macOS app: Swift 6, SwiftUI, **macOS 14 Sonoma or later**.
- Distributed directly (Developer ID signed + notarized), **not sandboxed**,
  hardened runtime. Release signing needs a paid Apple Developer account.
- Needs **Full Disk Access** to see Containers, Mail, iPhone backups, Safari.
  Works partially without it and says what it can't see.
- No third-party dependencies in the core. The app target uses Sparkle for updates
  (signed appcast, EdDSA key). Dev tooling: XcodeGen (`project.yml`).
- Operates only inside the user's home folder in v1 (plus read-only info calls
  like `tmutil`, `xcrun simctl`, `docker`). One exception: moving a user-owned
  top-level `.app` in `/Applications` to the Trash (see §7).

## 5. Approaches

| | Approach | Trade-off |
|---|---|---|
| **A (chosen)** | Native SwiftUI app + `ClearlyCore` Swift package | Best fit for Full Disk Access, menu bar, future privileged helper; small, fast, looks native — trust in the first 10 seconds. New language for the author. |
| B | C# + Avalonia | Author's strongest language, Windows later; less native, larger, Mac integration needs glue. |
| C | CLI first, app later | Fastest to developers; nothing for general users. |

Chosen: **A**, because the audience decides whether to trust a disk cleaner in
seconds and native wins that. The engine lives in a separate package with its own
tests, so a CLI (C) can come later cheaply. Electron ruled out (a 300 MB cleaner
undermines the product).

## 6. Experience

### Flow

1. **First launch — Full Disk Access screen.** Why it's needed, what Clearly reads,
   "nothing leaves your Mac". Button opens System Settings → Privacy & Security →
   Full Disk Access. "Continue without" allowed. Re-checked on app activation.
   Privacy line: "Clearly only connects to the internet to check for updates. You
   can turn that off in Settings." 
2. **Scan.** One button. Results stream in by category with a running total.
3. **Results.** Categories → items. Each item shows size, safety badge, one-line
   explanation; expands to "If you delete it" and, for per-path items, the list of
   paths. Safe items are preselected; Review items are not; Keep items can't be
   selected and show why.
4. **Clean.** Confirmation sheet: "Delete 9 items (118 GB). 3 items (4 GB) go to
   Trash — empty Trash to get that space back." Re-checks in-use state per item;
   skips any that became in use and says so.
5. **Done.** Space freed (measured by volume free space before/after), skipped
   items with reasons, and an "Empty these from Trash" button if anything went to
   Trash. It permanently deletes **only the items Clearly moved there in this
   cleanup** (tracked by their Trash location), never the rest of the Trash.
6. **History.** List of past cleanups: date, items, sizes, paths.

### Main window sketch

```
┌ Clearly ─────────────────────────────────────────────────────────────┐
│ Disk: 405 GB used · 11 GB free          [ Scan again ]               │
│                                                                      │
│ Developer tools                                   148 GB  ▾          │
│  ☑ NuGet package cache          57 GB  SAFE   Downloads again when   │
│                                                needed by a restore   │
│  ☑ Xcode test simulator copies  42 GB  SAFE   Comes back on its own  │
│  ☐ Android emulator "Pixel_7a"  24 GB  REVIEW Its apps/data are lost │
│  ⊘ Android emulator "Pixel_8"     3 GB  KEEP   Emulator is running    │
│ Apps you don't use                                  6.8 GB  ▸        │
│ Leftovers from deleted apps                         7.1 GB  ▸        │
│ Caches                                               19 GB  ▸        │
│ Downloads & installers                              2.4 GB  ▸        │
│ What's in "System Data"                       (info only)   ▸        │
│                                                                      │
│ Selected: 99 GB                               [ Review & clean… ]    │
└──────────────────────────────────────────────────────────────────────┘
```

## 7. Safety model

**Levels** (per item, computed at scan):
- **Safe** — regenerates automatically or re-downloads on demand. Preselected.
- **Review** — user data, or costly to recreate. Never preselected. Explanation
  says what's lost.
- **Keep** — in use or required right now. Not selectable; shows the reason.

**Regrowth label** (shown on every item): *Comes back on its own* /
*Downloads again when needed* / *Gone for good*.

**Actions:** `delete` (regenerable data) · `trash` (anything the user made or
installed: downloads, apps, backups, leftovers) · `command` (tool-owned cleanup:
`xcrun simctl delete unavailable`, `docker … prune`).

**Hard guards (enforced in one place, before every delete/trash):**
- Path must be inside the home folder — except action `trash` on a top-level
  `/Applications/<name>.app` owned by the current user and not running — and not be one of: `~`, `~/Library`,
  `~/Documents`, `~/Desktop`, `~/Downloads`, `~/Pictures`, `~/Movies`, `~/Music`,
  `~/Library/Application Support`, `~/Library/Caches`, `~/Library/Containers`,
  `~/Library/Group Containers`, `~/Library/Mobile Documents`, or any ancestor of these.
- Never follow symlinks; a symlink is removed as a link, never resolved.
- Never touch `com.apple.*` / `group.com.apple.*` items unless a rule names them
  explicitly.
- Re-run the item's in-use checks immediately before acting.
- Every action is appended to history before it runs, and its result after.

**In-use checks** (data-driven, reusable): app running (bundle ID), process running
(executable name), modified within N hours. Detectors add their own (e.g. emulator
booted, simulator booted, Docker daemon state).

## 8. Rules

Knowledge lives in **rule files** (JSON, bundled in v1), so new toolchains are data,
not code. Dynamic cases that need logic are **detectors** in code.

### Rule file schema

```json
{
  "id": "xcode.xctestdevices",
  "title": "Xcode test simulator copies",
  "category": "developer",
  "group": "Xcode",
  "paths": ["~/Library/Developer/XCTestDevices"],
  "granularity": "whole",
  "safety": "safe",
  "regrowth": "regenerates",
  "action": "delete",
  "explanation": "Copies of simulators Xcode makes when it runs tests in parallel.",
  "ifDeleted": "Xcode makes fresh copies the next time you run tests.",
  "deleteContentsOnly": true,
  "minAgeDays": 0,
  "minSizeMB": 1,
  "excludeApple": false,
  "inUse": { "apps": [], "processes": [], "modifiedWithinHours": null, "ownerAppRunning": false }
}
```

- `paths`: `~`-prefixed; may contain `*` globs (one path component each).
- `granularity`: `whole` (one item, all matches summed) or `each` (one item per
  matched path, individually selectable — e.g. each AVD, each old installer).
- `regrowth`: `regenerates` | `redownloads` | `gone`.
- `category`: `developer` | `caches` | `apps` | `leftovers` | `downloads` | `system`.
- `deleteContentsOnly`: delete what's inside, keep the folder (tools expect it).
- `minAgeDays` / `minSizeMB`: filters for `each` matches (by modification date /
  allocated size).
- `excludeApple`: skip matches named `com.apple.*` / `group.com.apple.*`.
- `inUse.ownerAppRunning`: for `each` matches, Keep the match while an app whose
  bundle ID equals the match's folder name is running (e.g. "Other app caches").
- One file is `{ "schemaVersion": 1, "rules": [ … ] }`. Multiple patterns are
  multiple `paths` entries; no brace globs.

**Where the line is between rules and detectors:** a rule covers fixed paths with
the fixed checks above. Anything that must read what it matched (a config file,
a process's arguments, a companion file) is a detector.

### v1 rules (data)

| Rule | Safety | Action |
|---|---|---|
| Xcode test simulator copies `~/Library/Developer/XCTestDevices` | Safe | delete contents |
| Xcode DerivedData | Safe | delete contents |
| Xcode iOS DeviceSupport (each version folder) | Review | delete |
| NuGet packages `~/.nuget/packages` + http-cache `~/.local/share/NuGet/http-cache` | Safe | delete contents |
| npm cache `~/.npm/_cacache` | Safe | delete |
| Gradle caches `~/.gradle/caches` | Safe | delete |
| JetBrains caches `~/Library/Caches/JetBrains/*/caches`, `…/*/index` (never `LocalHistory`, which holds saved revisions of the user's files) | Safe | delete |
| Puppeteer / Playwright browsers `~/.cache/puppeteer`, `~/Library/Caches/ms-playwright` (the tools don't download them back on their own) | Review | delete |
| Homebrew, pip, pnpm, Yarn caches | Safe | delete |
| Browser caches (Chrome, Brave, Edge, Arc, Firefox under `~/Library/Caches`) | Safe; skip while browser runs | delete |
| Other app caches `~/Library/Caches/*` (each, ≥ 50 MB, `excludeApple`, `ownerAppRunning`) | Safe; Keep while its app runs | delete |
| Spotify cache | Safe; skip while running | delete |
| Old installers `~/Downloads/*.dmg`, `*.pkg`, `*.zip` older than 30 days | Review | trash |
| Old downloads `~/Downloads/*` older than 90 days, ≥ 50 MB (each) | Review | trash |
| iPhone/iPad backups `~/Library/Application Support/MobileSync/Backup/*` (each) | Review | trash |
| Trash `~/.Trash` | Review | delete contents |

### Overlaps

Each path is claimed by exactly one finding, so totals never double-count.
Precedence: **specific rule > detector > catch-all rule** ("Other app caches",
"Old downloads"). Between rules, the one with the longer matching path prefix
wins; "Old installers" beats "Old downloads". A leftover app's cache folder is
claimed by the leftovers detector (grouped with that app) but keeps the action of
its folder type: under `~/Library/Caches` it's deleted, everything else is trashed.

**Nested matches.** A path that contains, or sits inside, an already-claimed path
is dropped from the later finding (e.g. "Other app caches" never offers
`~/Library/Caches/Google` once the Chrome rule claimed
`~/Library/Caches/Google/Chrome`). There is no "everything except" action.

**Streaming.** The scanner runs in three phases: specific rules, then detectors,
then catch-all rules. A finding is emitted only after every higher-precedence
phase has finished, so nothing shown is ever withdrawn; the event stream has no
remove or update events. Specific rules are fast, so results still appear within
2 seconds.

### v1 detectors (code)

1. **App leftovers** — folders in `~/Library/{Application Support, Caches,
   Containers, Group Containers, HTTPStorages, Preferences, Saved Application
   State, WebKit, Logs, Application Scripts}` that belong to no installed app.
   Match by **whole bundle ID or exact folder name** against installed apps
   (`/Applications`, `~/Applications`, one level of subfolders), never by
   substring (lesson: "pac**kagi**ng" matched "kagi"). An app is "installed" for a
   folder if the folder name (case-insensitive) equals its bundle ID, `.app` file
   name, `CFBundleName` or `CFBundleExecutable`. **Conservative:** only folders whose
   name is reverse-DNS shaped (≥ 2 dots, e.g. `com.hnc.Discord`) or listed in the
   bundled known-leftovers map (display-name folders like `discord`, `Zed`,
   `Postman` → their bundle IDs) are ever flagged; every other unmatched folder is
   ignored, so CLI tools, helpers and unknown folders are never shown. A bundled alias map handles
   vendor folders (`BraveSoftware` → `com.brave.Browser`, `Google` →
   `com.google.Chrome`, `JetBrains` → JetBrains apps …). Team-ID prefixes
   (`UBF8T346G9.`) and `group.` are stripped before matching. Grouped per app,
   Review, trash. Skip Apple items. Shared vendor folders (e.g. Microsoft Office's
   group container) are kept while any app from that vendor is installed.
2. **Unused apps** — non-Apple apps in `/Applications` and `~/Applications`
   with last-used date (`kMDItemLastUsedDate`) older than 180 days or never.
   Review, trash the `.app`; offer its leftovers via detector 1 after removal.
   Keep if running. Skip apps not removable by the user (owned by root).
3. **Android system images not used by any emulator** — `system-images/<api>/<tag>`
   not referenced by any AVD's `config.ini` (`image.sysdir.1`). Review, delete.
4. **Old JetBrains versions** — `~/Library/Application Support/JetBrains/<Product><Version>`
   when a newer version of that product exists or the product isn't installed.
   Review, delete. Never the newest version of an installed product.
5. **Unavailable simulators** — `xcrun simctl list devices -j`; unavailable
   devices' size summed. Safe, command `xcrun simctl delete unavailable`.
6. **Docker** — if the `docker` CLI exists and the daemon answers: reclaimable
   images + build cache from `docker system df`. Review, commands
   `docker image prune -a -f` and `docker builder prune -a -f`. **Never volumes.**
   Daemon not running → info item "Open Docker to measure".
8. **Android emulators** — each `~/.android/avd/<name>.avd` plus its
   `<name>.ini`, one finding per emulator. Review, delete. Keep only the emulator
   that's running: read running `qemu-system-*` processes' arguments for
   `-avd <name>`; if arguments can't be read, Keep all while any emulator runs.
7. **System Data explainer (info only)** — local Time Machine snapshots
   (`tmutil listlocalsnapshots /`), swap (`/private/var/vm`), and links to items
   already found (simulators, caches, backups, Docker disk). No actions in v1.

External commands run with a 30-second timeout; a missing tool means the rule is
skipped silently.

## 9. Architecture

### 9.1 Goals for the code

- **Extendable:** a new cleanup is one rule file entry (data) or one detector
  file plus one line registering it. Nothing else changes.
- **Scalable:** for disk size, a full scan of a home with millions of files
  finishes in under 2 minutes (§10); for code size, module boundaries are
  checked by the compiler, so growth can't blur them.
- **Clean, standard Swift:** Swift API Design Guidelines, Swift 6 strict
  concurrency, `swift-format`, tests per module, CI on every push.
- **User-friendly by construction:** results stream in, every scan is
  cancelable, every user-facing string is localizable, VoiceOver labels on all
  controls.
- **Who extends it (author's decision):** the author, AI agents, and outside
  contributors. The code is **open source on GitHub**; anyone can file issues
  and send pull requests, most often new rule files. Rules still ship bundled
  and arrive with app updates (no rule downloads, keeping the network promise).
  The rule format is a **public contract** from v1 (§9.9).

### 9.2 Approaches (code structure)

| | Approach | Trade-off |
|---|---|---|
| A | One `ClearlyCore` module, folders by convention | Least setup; nothing stops UI or a future feature from deleting files without the safety guard. |
| **B (chosen)** | A few SwiftPM modules, boundaries checked by the compiler | ~1 hour more setup; the delete path can only be reached through the guard; the cleaning module can move into a v2 admin helper. |
| C | Layered "clean architecture" (Domain / UseCases / Infrastructure / Presentation, interface per class, DI container) | Familiar from .NET; ~2× the files, mostly single-implementation interfaces; ceremony in Swift. |

Chosen: **B** (author's decision), because "every delete passes the safety
guard" is the product's core promise and B is the only option where the
compiler helps keep it. Third-party architecture frameworks (e.g. The Composable
Architecture) ruled out: they break the no-dependencies rule for the engine.

### 9.3 Modules

One Swift package, `Packages/Clearly`, with these targets:

```
App (SwiftUI, Xcode target) ─┬─▶ ClearlyCore
                             ├─▶ ClearlyCleaning ─▶ ClearlyCore ─▶ ClearlySystem
                             └─▶ ClearlySystem
clearly (CLI executable) ──────────────────────▶ ClearlyCore
ClearlyTestSupport (TempHome, fakes) ─▶ ClearlySystem, ClearlyCore   (tests only)
```

| Module | Owns | Must not |
|---|---|---|
| `ClearlySystem` | Everything that asks macOS something: `CommandRunning`, `ProcessListing`, `InstalledAppsProviding`, `SizeCalculator`, `DiskSpace`, `FullDiskAccess`. Small protocols only where tests need fakes. | Know about rules, findings or cleaning. |
| `ClearlyCore` | Model types (`Rule`, `Finding`, `Safety`, `Regrowth`, `ActionKind`, `Category`, `Selection`), `RuleCatalog` + bundled rule files, `PathExpander`, `InUseChecker`, `Detector` protocol + detectors, `RuleEvaluator`, `Scanner`, `ScanContext`. | Remove, move or modify any file. Read-only. |
| `ClearlyCleaning` | `SafetyGuard`, `Cleaner`, `HistoryStore`. The only module that removes or trashes. | Expose `SafetyGuard` or any raw delete helper publicly; the public entry points are `Cleaner.clean(_:)` and `Cleaner.emptyFromTrash(_:)`, which always run the guard. |
| `clearly` (CLI) | `clearly scan [--json]`: runs the real scanner on this Mac and prints findings. `clearly rules validate <file>…`: runs the same checks as `RuleCatalog` and the rule tests, for contributors. A tool for the author and agents in v1, not shipped to users, so no signing, install or stable output format yet. Argument parsing by hand, no dependency. | Depend on `ClearlyCleaning` or clean anything in v1. |
| App | SwiftUI screens, `@Observable` feature models, Sparkle. | Contain scanning or cleaning logic. |

**Access control.** `public` only for what the app and CLI call. `package`
(Swift 5.9+) for what sibling modules share. Everything else `internal` or
`private`.

**Commands.** Commands are never data and never free-form:
- Read-only queries are a closed enum in `ClearlySystem`
  (`SystemQuery.simctlListDevices`, `.dockerSystemDF`, `.tmutilListSnapshots`)
  run by `QueryRunner`. The generic `ProcessRunner` behind it is `package`
  (shared with `ClearlyCleaning`); CI forbids it in `ClearlyCore`, the CLI and the
  app.
- Destructive commands are a closed enum `CleanCommand`
  (`.simctlDeleteUnavailable`, `.dockerPruneImages`, `.dockerPruneBuildCache`)
  declared in `ClearlyCore` (a finding carries cases, not argv). Their argument
  lists and the code that runs them live only in `ClearlyCleaning`. A finding
  can't make `Cleaner` run anything outside that enum. History records the case
  name.

**Enforcing "read-only" and "guarded deletes".** The compiler enforces that the
app and CLI can reach deletion only through `Cleaner`. Foundation's
`removeItem`/`trashItem` are still callable from any module, so CI also runs a
check that fails if `removeItem`, `trashItem`, `unlink` or `rmdir` appear outside
`Sources/ClearlyCleaning` (test helpers excepted), or `Process`/`ProcessRunner`/
`ProcessRunning` appear outside `Sources/ClearlySystem`, `Sources/ClearlyCleaning`
and test helpers.

### 9.4 Extension points

- **Rules (data).** Optional `references: [url]` per rule (docs showing the
  folder is safe to delete); expected in contributed rules, shown to reviewers,
  not in the UI. Each file is `{ "schemaVersion": 1, "rules": [ … ] }`.
  `RuleCatalog` rejects: unknown keys (catches typos), unknown schema versions,
  duplicate IDs, paths not starting with `~/`, `..` components, `action`
  `command` (commands are code, see §9.3), and `trash` rules whose `regrowth`
  isn't `gone`. Rule IDs are
  `<group>.<name>`, stable forever (history and translations reference them).
  `RuleCatalog` loads from a list of sources; v1 has one (the bundle). A later
  "rules folder" or remote pack is another source, nothing else.
- **Rule checks as tests.** One test loads every bundled rule and checks: valid,
  non-empty `explanation` and `ifDeleted`, and paths expand without error on a
  fixture home. Adding a rule needs no new test code.
- **Detectors (code).** Conform to `Detector`, then add one line to
  `Detectors.all` in `ClearlyCore`. Precedence and dedupe stay in `Scanner`, so a
  detector never deals with overlaps.
- **Future seams, named but not built:** v2 admin helper (`ClearlyCleaning` runs
  in an XPC helper; the app talks to it through the same `Cleaner` API); menu
  bar / alerts (a second consumer of `Scanner`); rule packs loaded from outside
  the app (a second rule source).

### 9.5 Inside the modules

- **Composition root.** `ScanContext.live(home:)` and `Cleaner.live(home:)` build
  real adapters in one place each. Tests build the same types with fakes from
  `ClearlyTestSupport`. No DI container.
- **Concurrency.** `Scanner` returns `AsyncStream<ScanEvent>`; rules and
  detectors run in a task group; the claimed-path set lives inside the stream's
  single consuming loop (no shared mutable state). `Cleaner` and `HistoryStore`
  are actors, so two cleanups can't interleave. All model types are `Sendable`
  values. UI models are `@MainActor`.
- **Errors.** Programmer/data errors throw typed errors (`RuleCatalogError`,
  `SafetyViolation`). Per-item results of a cleanup are values (`CleanOutcome`),
  never thrown, so one failure never stops the rest.
- **Logging.** `os.Logger`, subsystem `app.clearly`, one category per module.
  Paths are logged with `privacy: .private`. Nothing is logged to disk beyond
  history.
- **Sizes.** Allocated size (`totalFileAllocatedSize`); APFS clones may be
  over-counted, so sizes are shown as approximate ("about 42 GB").
  `SizeCalculator` is the only place that walks directories for size, so a
  faster implementation (`getattrlistbulk`) can replace it alone.
- **History.** JSON Lines at `~/Library/Application Support/Clearly/history.jsonl`.

### 9.6 App structure

Feature folders, one small `@Observable` model per feature, views hold no logic:

```
App/
  ClearlyApp.swift          @main, scenes, Sparkle
  AppModel.swift            phase (onboarding → idle → scanning → results → cleaning → done), FDA state
  Onboarding/               FullDiskAccessView
  Scan/                     ScanModel (findings, progress, Selection), ResultsView, FindingRow
  Clean/                    CleanModel (report, empty-from-Trash), CleanConfirmSheet, DoneView
  History/                  HistoryModel, HistoryView
  Settings/                 SettingsView
  Shared/                   badges, byte formatting, Localizable.xcstrings
```

### 9.7 Localization and accessibility

- All UI text in a String Catalog (`Localizable.xcstrings`), English only in v1.
- Rule text: the JSON holds English. `ClearlyCore` looks up
  `<ruleID>.title`, `.explanation`, `.ifDeleted` in its own `Rules.xcstrings`
  table and falls back to the JSON text, so a translation is a catalog entry,
  never a code or rule change.
- Every control and badge has a VoiceOver label; badges always carry text, not
  only color; full keyboard navigation in the results list.

### 9.8 Repository and tooling

```
clearly/
  project.yml                      XcodeGen: app target, depends on the package
  App/
  Packages/Clearly/
    Package.swift
    Sources/{ClearlySystem,ClearlyCore,ClearlyCleaning,ClearlyTestSupport,clearly}/
    Tests/{ClearlySystemTests,ClearlyCoreTests,ClearlyCleaningTests}/
  .swift-format                    Apple's swift-format, default style
  .github/workflows/ci.yml         macOS runner: format lint, guarded-delete check, swift test, xcodebuild build
  docs/decisions/NNNN-title.md     one short file per architecture decision
  scripts/release.sh
```

- Tests: Swift Testing (`import Testing`), one test file per source file,
  fixtures in temp dirs, fakes only for macOS adapters.
- Comments: one line, a few words (author's rule).
- Commits: Conventional Commits (`feat(core): …`).

### 9.9 Open-source repository

- **Public on GitHub, MIT license** (author's decision). `README.md` (what it is,
  screenshots, build steps), `LICENSE` (MIT), `CONTRIBUTING.md` (build, test, commit style, how a rule PR is
  reviewed), `docs/rules.md` (the rule format: every field, the rules-vs-detectors
  line, safety levels, how to test a rule with `clearly rules validate` and
  `clearly scan`), `SECURITY.md` (report a "Clearly deleted something it
  shouldn't" bug privately via GitHub's private vulnerability reporting).
- **Issue forms** (`.github/ISSUE_TEMPLATE/`): Bug (Clearly version, macOS
  version, what happened, optional diagnostics), Suggest a cleanup (app/tool,
  folder, typical size, how you know it's safe, a link if any; maps onto a rule
  entry), Idea. Plus a pull request template with a rule checklist.
- **Copy diagnostics** (app, Help menu): app version, macOS version, the scan's
  finding IDs and sizes, with the home folder replaced by `~`. No paths with
  usernames ever need pasting into a public issue.
- **Rule PRs are safety changes.** A new or changed rule is reviewed like code
  in `ClearlyCleaning`: CI validates it, the author approves it, and a `safe`
  rule needs a `references` link or a stated reason.
- **CI on pull requests from forks** runs format lint, the guarded-delete check,
  `swift test` and the app build, with no secrets. Signing, notarization, the
  Sparkle EdDSA key and releases stay on the author's machine
  (`scripts/release.sh`); no secret is ever stored in the repo or in CI.
- **Rule format changes** after release: adding an optional key is a minor
  change within `schemaVersion` 1; anything else bumps `schemaVersion`, and
  `RuleCatalog` keeps loading the previous version for one release.

## 10. Performance

Results start appearing within 2 seconds; a full scan of a ~400 GB developer home
finishes in under 2 minutes on Apple silicon. Rules run concurrently. Cancelable.

## 11. Decided by the author

- Product direction: "tells you why", developers first, general users included.
- Approach A (SwiftUI). v1 scope as in §3 and §8.
- Code structure B (compiler-checked modules, §9.2).
- Open source on GitHub, MIT license; issues and pull requests open to everyone (§9.9).
- Extended by the author, AI agents and outside contributors; rules bundled, format is a public contract (§9.1).

## 11b. Calls made during review (author may override)

- Unused apps: narrow guard exception to trash user-owned `/Applications/*.app`.
- Leftovers: conservative matching (reverse-DNS names + known map only).
- Overlaps: specific rule > detector > catch-all; one claim per path.
- "Empty from Trash" removes only what Clearly moved this cleanup.
- Updates (author's decision): Sparkle daily check, user can turn off.
- Nested matches: the later finding drops the overlapping path; no retraction
  while streaming (§8).
- Commands: closed enums, read-only queries vs destructive `CleanCommand`; only
  `ClearlyCleaning` runs destructive ones (§9.3).
- CLI: author/agent tool in v1, read-only, depends on `ClearlyCore` only.
- Rule schema v1 gains `excludeApple` and `inUse.ownerAppRunning`; Android
  emulators move from a rule to detector 8 (§8).

## 12. Left to the builder

- Visual styling, icons, copy polish beyond the explanations in rule files.
- Exact Full Disk Access probe (e.g. attempt to read the user TCC database).
- Concurrency limits, size-calculation implementation (e.g. `getattrlistbulk`).
- Exact `swift-format` settings beyond the default style.
- Process listing method (`NSWorkspace` for apps, `libproc` for processes).

## 13. Open (not blocking v1)

- Final name; pricing (free, or paid signed builds of the open-source code); Apple Developer account for
  signed releases; where the appcast and downloads are hosted; community rules repo; v2 (alerts + menu bar, admin helper for
  `/usr/local` SDKs and snapshots, project build-folder sweeper, duplicates).
