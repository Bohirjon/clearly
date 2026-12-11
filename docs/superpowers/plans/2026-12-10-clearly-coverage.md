# Clearly Wider Coverage Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Find more reclaimable space for every kind of user: more toolchain and everyday-app rules, a `~/.cache` catch-all, a forgotten-big-files section, and old project build folders.

**Architecture:** New rules are JSON data in the existing catalog. One new detector, `HomeFilesDetector`, walks the home folder once (skipping `~/Library`, hidden folders, packages, other volumes) and yields project build folders and big files. `Finding` gains an optional detail line and sort date so the UI can show "Last opened …" and order big files oldest-first.

**Tech Stack:** Swift 6, SwiftUI, macOS 14+, SwiftPM package `Packages/Clearly`, Swift Testing, CoreServices (Spotlight `MDItem`) in ClearlySystem.

**Spec:** `docs/superpowers/specs/2026-12-10-clearly-coverage-design.md` (builds on `docs/superpowers/specs/2026-12-10-clearly-v1-design.md`).

## Global Constraints

- Swift 6 strict concurrency, macOS 14+, no third-party dependencies in ClearlyCore.
- ClearlyCore stays read-only; only ClearlyCleaning deletes. `scripts/check-boundaries.sh` must pass.
- Operates only inside the home folder. No network traffic.
- Every new rule has at least one `references` entry backing its path and its `ifDeleted` claim. A rule whose path can't be sourced doesn't ship.
- Big files: default threshold **600 MB** (allocated size), changeable in Settings; files opened or modified within **30 days** aren't listed; safety `review`, action `trash`, never preselected.
- Project folders: marker in the same parent folder; untouched = no file outside the build folder(s) and `.git` modified in **30 days** (file dates); safety `review`, action `delete`, regrowth `regenerates`, never preselected.
- Measuring must never fetch a cloud file: skip dataless files (`SF_DATALESS`), read only resource values / `lstat`, never open file contents.
- Comments are one line, a few words. `swift format lint --strict` passes.
- Commits carry no Claude attribution lines (no `Co-Authored-By: Claude`, no "Generated with Claude Code").
- Copy is plain and short and says what happens if deleted.

## Review Focus

1. **iCloud / Dropbox placeholder files** (evicted, dataless) over 600 MB logical size: must not be listed and must not be downloaded. Test in Task 4 (`skipsDatalessFiles` via the allocated-size path, plus the flag check).
2. **A big file inside `node_modules` of an active project:** must not appear as a big file. The walk never descends into any recognised build folder, active or not. Test in Task 4.
3. **Symlink loops and symlinked folders in home:** the walk must not follow them. Test in Task 3.
4. **Unreadable folders** (permission denied): skipped, scan continues. Test in Task 3.
5. **Cancel mid-walk on a huge home:** the detector returns promptly. Test in Task 3.

---

### Task 1: Finding detail and sort date, Big files category

**Files:**
- Modify: `Packages/Clearly/Sources/ClearlyCore/Model/Types.swift`
- Modify: `Packages/Clearly/Sources/ClearlyCore/Model/Finding.swift`
- Modify: `App/Scan/CategoryCard.swift`, `App/Scan/FindingRow.swift`
- Modify: `Packages/Clearly/Sources/clearly/main.swift`
- Test: `Packages/Clearly/Tests/ClearlyCoreTests/TypesTests.swift`

**Interfaces:**
- Produces: `Category.bigFiles` (title `"Big files"`), last in `allCases`.
- Produces: `Finding.detail: String?`, `Finding.sortDate: Date?` (init params `detail: String? = nil, sortDate: Date? = nil`, placed after `isInfoOnly`).
- Produces: `extension Array where Element == Finding { func displayOrder() -> [Finding] }` in Core: drops `isInfoOnly`, sorts by `sortDate ?? .distantFuture` ascending, then bytes descending, then id.

- [ ] **Step 1: Write failing tests** in `TypesTests.swift`:

```swift
@Test func bigFilesCategoryIsLast() {
  #expect(Category.allCases.last == .bigFiles)
  #expect(Category.bigFiles.title == "Big files")
}

@Test func displayOrderPutsOldestFirstThenLargest() {
  func f(_ id: String, _ bytes: Int64, _ date: Date?) -> Finding {
    Finding(id: id, title: id, category: .bigFiles, group: "g", safety: .review,
      regrowth: .gone, action: .trash, explanation: "", ifDeleted: "",
      paths: [MeasuredPath(url: URL(filePath: "/x/\(id)"), bytes: bytes, partial: false)],
      sortDate: date)
  }
  let old = Date(timeIntervalSince1970: 0), new = Date(timeIntervalSince1970: 1000)
  let order = [f("a", 5, new), f("b", 1, .distantPast), f("c", 9, nil), f("d", 7, old)]
    .displayOrder().map(\.id)
  #expect(order == ["b", "d", "a", "c"])
}
```

- [ ] **Step 2: Run** `swift test --filter TypesTests` in `Packages/Clearly`. Expected: FAIL (no `bigFiles`, no `sortDate`).
- [ ] **Step 3: Implement** the interfaces above. `CategoryCard.rows` returns `findings.displayOrder()`. `FindingRow.summary` shows `finding.detail` under the title (`.subheadline`, `.secondary`, one line, middle truncation, `.help`). CLI JSON adds `"detail"` (or `NSNull`); text output appends ` (detail)` when present. Category header icon/colour for `.bigFiles`: follow whatever `CategoryCard` does for other categories (exhaustive switches will flag every spot).
- [ ] **Step 4: Run** `swift test` and `xcodebuild -scheme Clearly -destination 'platform=macOS' build` (after `xcodegen generate`). Expected: PASS, BUILD SUCCEEDED.
- [ ] **Step 5: Commit** `feat(core): finding detail, sort date and big files category`.

### Task 2: Last-opened adapter and scan options

**Files:**
- Create: `Packages/Clearly/Sources/ClearlySystem/LastOpened.swift`
- Modify: `Packages/Clearly/Sources/ClearlyTestSupport/Fakes.swift`
- Modify: `Packages/Clearly/Sources/ClearlyCore/Scan/ScanContext.swift`, `Scan/Scanner.swift`
- Test: `Packages/Clearly/Tests/ClearlySystemTests/SystemTests.swift`

**Interfaces:**
- Produces: `public protocol LastOpenedProviding: Sendable { func lastOpened(_ url: URL) -> Date? }`
- Produces: `public struct SpotlightLastOpened: LastOpenedProviding` — `MDItemCreateWithURL` + `kMDItemLastUsedDate`; nil when Spotlight has no item or no date.
- Produces: `public struct FakeLastOpened: LastOpenedProviding` with `init(_ dates: [String: Date] = [:])` keyed by path.
- Produces: `ScanContext.init(..., now:, lastOpened: any LastOpenedProviding = NoLastOpened(), bigFileMinBytes: Int64 = 600 * 1_048_576, fullDiskAccess: Bool = true)`; `NoLastOpened` (always nil) lives in ClearlySystem so existing callers compile unchanged. Stored as `package let lastOpened`, `package let bigFileMinBytes`, `package let fullDiskAccess`.
- Produces: `ScanContext.live(home:bigFileMinBytes:)` and `Scanner.live(home:bigFileMinBytes:)` with `bigFileMinBytes` defaulting to 600 MB; live uses `SpotlightLastOpened()` and `FullDiskAccess.isGranted(home:)`.

- [ ] **Step 1: Write failing test** `spotlightLastOpenedIsNilForUnindexedFile`: a fresh file in `TempHome` → `SpotlightLastOpened().lastOpened(url) == nil` (temp dirs aren't indexed; the call must not crash).
- [ ] **Step 2: Run** `swift test --filter SystemTests`. Expected: FAIL (type missing).
- [ ] **Step 3: Implement.** `import CoreServices` only in `LastOpened.swift`.
- [ ] **Step 4: Run** `swift test` and `scripts/check-boundaries.sh`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(system): last-opened lookup and scan options`.

### Task 3: Home walk and project build folders

**Files:**
- Create: `Packages/Clearly/Sources/ClearlyCore/Resources/projects.json`
- Create: `Packages/Clearly/Sources/ClearlyCore/Detectors/HomeFilesDetector.swift`
- Modify: `Packages/Clearly/Package.swift` (add `.process("Resources/projects.json")`; **not** under `Rules/`, which the catalog loads wholesale)
- Modify: `Packages/Clearly/Sources/ClearlyCore/Detectors/Detector.swift` (register in `Detectors.all()`)
- Test: `Packages/Clearly/Tests/ClearlyCoreTests/HomeFilesDetectorTests.swift`

**Interfaces:**
- Consumes: `ScanContext.fullDiskAccess`, `ctx.measure`, `ctx.now`.
- Produces: `public struct HomeFilesDetector: Detector` (`id = "home-files"`, `area = "Your files"`); `init(kinds: [ProjectKind] = ProjectKind.bundled())`.
- Produces: `public struct ProjectKind: Decodable, Sendable { let id: String; let title: String; let markers: [String]; let folders: [String]; let ifDeleted: String }`; `markers` entries are exact names or `*.ext`.
- Produces finding: id `project:<project path>`, title = project folder name, category `.developer`, group `"<title> projects"`, detail `"<project path with ~> · Last changed <relative>"`, paths = the matched build folders (measured), safety `.review`, action `.delete`, regrowth `.regenerates`, explanation `"<title> build output for <name>."`, ifDeleted from the kind.

`projects.json` (schemaVersion 1), exactly these kinds, in this order:

| id | title | markers | folders | ifDeleted |
|---|---|---|---|---|
| node | Node.js | `package.json` | `node_modules` | Run `npm install` (or your package manager) in the project to get it back. |
| rust | Rust | `Cargo.toml` | `target` | Cargo rebuilds it on the next `cargo build`. |
| python | Python | `pyproject.toml`, `requirements.txt` | `.venv` | Recreate it with your project's install step (pip, uv or Poetry). |
| flutter | Flutter | `pubspec.yaml` | `build` | Flutter rebuilds it on the next build or run. |
| gradle | Gradle | `build.gradle`, `build.gradle.kts` | `build` | Gradle rebuilds it on the next build. |
| dotnet | .NET | `*.csproj`, `*.fsproj` | `bin`, `obj` | `dotnet build` makes them again. |

Walk rules (the detector's private walk, reused in Task 4):
- Start at `ctx.home`; `FileManager.enumerator` with `[.skipsPackageDescendants]` and keys `isDirectory, isSymbolicLink, isPackage, volumeIdentifier, totalFileAllocatedSize, fileAllocatedSize, contentModificationDate`.
- Skip descendants of: `~/Library`, `~/.Trash`, any hidden folder (name starts with `.`), any symlink, any folder on another volume than home, and, when `!ctx.fullDiskAccess`, `~/Desktop`, `~/Documents`, `~/Downloads`. Case-insensitive name compare at home level.
- A directory whose name is in some kind's `folders` and whose parent holds a matching marker is a **build folder**: record it, never descend into it (whether or not the project is untouched). Check hidden build folder names (`.venv`) before the hidden-folder skip. First kind in table order wins.
- Errors from the enumerator are ignored (return `true`); check `Task.isCancelled` per entry and return `[]` on cancel.
- After the walk, group build folders by parent (project). For each project compute the newest file modification date under it, excluding its build folders and `.git` (a second, bounded enumeration with the same skips). Untouched when that date ≤ `ctx.now − 30 days` (a project with no other files counts as untouched).

- [ ] **Step 1: Write failing tests** (TempHome; `ScanContext(home:..., now: fixedNow)`; age via `TempHome.file(_:modified:)`):
  - `oldNodeProjectIsFound`: `code/app/package.json` (40 days old), `code/app/node_modules/x/index.js` (1 KB) → one finding, id `project:<…>/code/app`, group `"Node.js projects"`, safety `.review`, action `.delete`, ifDeleted contains `npm install`.
  - `recentProjectIsSkipped`: same but `code/app/src/main.js` modified 2 days ago → no finding.
  - `gitChangesDontCount`: old project plus `code/app/.git/FETCH_HEAD` 1 day old → found.
  - `folderWithoutMarkerIsIgnored`: `code/target/x` with no `Cargo.toml` → no finding.
  - `dotnetFindsBinAndObj`: `svc/Api.csproj` (old) + `svc/bin/a`, `svc/obj/b` → one finding with 2 paths.
  - `skipsLibraryHiddenAndSymlinks`: old projects under `Library/p`, `.hidden/p`, and a symlink `link → code` → only the real `code/app` once.
  - `symlinkLoopTerminates`: `a/loop → a` plus one old project → returns, one finding.
  - `unreadableFolderIsSkipped`: a folder with permissions `000` beside an old project → project found (restore permissions in `defer`).
  - `cancelReturnsEmpty`: run `detect` in a cancelled `Task` over a home with 2,000 files → `[]`.
- [ ] **Step 2: Run** `swift test --filter HomeFilesDetectorTests`. Expected: FAIL.
- [ ] **Step 3: Implement** the detector and `projects.json` as specified.
- [ ] **Step 4: Run** `swift test`, `swift format lint --strict -r Sources Tests`, `scripts/check-boundaries.sh`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(core): find build folders of old projects`.

### Task 4: Big files

**Files:**
- Modify: `Packages/Clearly/Sources/ClearlyCore/Detectors/HomeFilesDetector.swift`
- Test: `Packages/Clearly/Tests/ClearlyCoreTests/HomeFilesDetectorTests.swift`

**Interfaces:**
- Consumes: `ctx.bigFileMinBytes`, `ctx.lastOpened`, the Task 3 walk.
- Produces finding: id `bigfile:<path>`, title = file name, category `.bigFiles`, group `"Big files"`, detail `"<folder with ~> · Last opened <relative>"` or `"<folder> · Never opened"`, `sortDate = lastOpened ?? .distantPast`, safety `.review`, action `.trash`, regrowth `.gone`, explanation by kind, ifDeleted `"It goes to the Trash. You can put it back until you empty the Trash."` plus, in a synced folder, `" This folder syncs, so it's also removed from your other devices."`.

Rules:
- A regular file (not symlink) whose allocated size ≥ `ctx.bigFileMinBytes`, and whose `lstat` `st_flags` lacks `SF_DATALESS` (`0x40000000`).
- Skipped when `lastOpened` or modification date is within 30 days of `ctx.now`.
- Kind from the extension's `UTType`: `.movie`/`.video` → "A video file.", `.diskImage` → "A disk image.", `.archive` → "An archive.", `.audio` → "An audio file.", `.application`-ish installers (`pkg`) → "An installer.", else "A file." Each followed by " Clearly doesn't know what's in it."
- Synced when `isUbiquitousItem` is true, or the first component under home starts with `Dropbox`, `Google Drive`, `OneDrive` or `Box` (case-insensitive).
- Files inside recognised build folders are never seen (Task 3 walk rule).

- [ ] **Step 1: Write failing tests** (`ScanContext(..., lastOpened: FakeLastOpened([...]), bigFileMinBytes: 1_048_576)`; files of 2 MB):
  - `bigOldFileIsFound`: `Movies/trip.mov` 2 MB, modified 200 days ago, no last-opened → one finding, category `.bigFiles`, action `.trash`, safety `.review`, `sortDate == .distantPast`, detail contains `Never opened`, explanation starts `A video file.`
  - `smallFileIsSkipped`: 512 KB → none.
  - `recentlyOpenedIsSkipped`: last opened 3 days ago (fake) → none.
  - `recentlyModifiedIsSkipped`: modified 3 days ago → none.
  - `fileInsideNodeModulesIsNotBig`: active project (`src` modified today) with `node_modules/big.bin` 2 MB old → no big-file finding and no project finding.
  - `syncedFolderAddsWarning`: `Dropbox/old.zip` → ifDeleted contains `other devices`.
  - `skipsDatalessFiles`: unit-test the flag predicate `HomeFilesDetector.isDataless(flags:)` with `0x40000000` → true, `0` → false (dataless files can't be made in a test).
- [ ] **Step 2: Run** `swift test --filter HomeFilesDetectorTests`. Expected: new tests FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test`, lint, boundaries. Expected: PASS.
- [ ] **Step 5: Commit** `feat(core): list forgotten big files`.

### Task 5: Big-file threshold in Settings

**Files:**
- Modify: `App/Settings/SettingsView.swift`, `App/Scan/ScanModel.swift`

**Interfaces:**
- Consumes: `Scanner.live(home:bigFileMinBytes:)`.
- Produces: `UserDefaults` key `"bigFileThresholdMB"` (Int, default 600, clamped 100…100_000).

- [ ] **Step 1: Implement.** Settings › General gets a new `Section("Big files")` with `LabeledContent("List files larger than")` holding a `TextField` (number format, `@AppStorage("bigFileThresholdMB")`) and the suffix "MB"; footer "Takes effect on the next scan." `ScanModel.consume` reads the clamped value and passes `Int64(mb) * 1_048_576`.
- [ ] **Step 2: Verify** `xcodegen generate && xcodebuild -scheme Clearly -destination 'platform=macOS' build` → BUILD SUCCEEDED; launch the app, open Settings, set 1000, quit and relaunch, value persists.
- [ ] **Step 3: Commit** `feat(app): big-file threshold setting`.

### Task 6: Toolchain rules and `~/.cache` catch-all

**Files:**
- Create: `Packages/Clearly/Sources/ClearlyCore/Resources/Rules/toolchains.json`
- Modify: `Packages/Clearly/Sources/ClearlyCore/Resources/Rules/caches.json` (catch-all)
- Test: `Packages/Clearly/Tests/ClearlyCoreTests/RuleCatalogTests.swift`

**Interfaces:**
- Consumes: rule format in `docs/rules.md`.
- Produces: rule `caches.dot-cache`: `paths ["~/.cache/*"]`, `granularity each`, `catchAll true`, `minSizeMB 50`, `safety safe`, `regrowth regenerates`, `action delete`, title "Other tool caches", group "Command-line tools", category `caches`, explanation "Temporary files a command-line tool keeps so it runs faster.", ifDeleted "The tool makes them again when it needs them.", `references` one source describing `~/.cache` as the XDG cache directory.

Candidate rules. For each, confirm the macOS path and the "if deleted" claim from the cited source; drop any that can't be confirmed and list it in the report:

| Group | Paths to confirm | Safety | Note |
|---|---|---|---|
| Rust | `~/.cargo/registry/cache`, `~/.cargo/registry/src`, `~/.cargo/git/db`, `~/.cargo/git/checkouts` | safe | Cargo home docs |
| Go | `~/Library/Caches/go-build` | safe | not the module cache (parked) |
| Maven | `~/.m2/repository` | review | holds the user's own `mvn install` output |
| Python | `~/.cache/uv`, `~/Library/Caches/pypoetry/cache`, `~/Library/Caches/pypoetry/artifacts` | safe | never `pypoetry/virtualenvs` |
| Bun | `~/.bun/install/cache` | safe | |
| Deno | `~/Library/Caches/deno` | safe | |
| Flutter | `~/.pub-cache/hosted` | safe | not `bin` / global packages |
| CocoaPods | `~/Library/Caches/CocoaPods` | safe | |
| SwiftPM | `~/Library/Caches/org.swift.swiftpm` | safe | |
| Carthage | `~/Library/Caches/org.carthage.CarthageKit` | safe | |
| VS Code | `~/Library/Application Support/Code/{Cache,CachedData,CachedExtensionVSIXs,Code Cache,GPUCache}` (list each; no brace globs) | safe | `inUse.apps ["com.microsoft.VSCode"]` |
| Cursor | same folder names under `Cursor` | safe | `inUse.apps` Cursor's bundle ID, confirmed |
| Composer | `~/Library/Caches/composer` | safe | |
| Hugging Face | `~/.cache/huggingface/hub` | review | regrowth `redownloads`; explanation says models can take long to download |

- [ ] **Step 1: Write failing test** `everyNewRuleHasReferences`: load bundled files; every rule from `toolchains.json` and `apps.json` (Task 7; skip if absent) has non-empty `references`; `RuleCatalog.issues` for all bundled files has no errors; ids are unique (already checked by the catalog).
- [ ] **Step 2: Write failing test** `dotCacheCatchAllYieldsToUv`: TempHome with `.cache/uv/a` (60 MB is too big for a test, so build a `RuleCatalog` from JSON strings with `minSizeMB 0`) and `.cache/tool/a`; scanning with a uv rule and the catch-all gives the uv rule `.cache/uv` and the catch-all only `.cache/tool`.
- [ ] **Step 3: Run** `swift test --filter RuleCatalogTests`. Expected: FAIL.
- [ ] **Step 4: Research and write the rules.** Each rule: plain `explanation` and `ifDeleted` naming the regrow command where one exists (e.g. "Cargo downloads them again on the next build."). Run `swift run clearly rules validate Sources/ClearlyCore/Resources/Rules/*.json` → exit 0, no warnings for new rules.
- [ ] **Step 5: Run** `swift test`. Expected: PASS.
- [ ] **Step 6: Commit** `feat(rules): toolchain caches and ~/.cache catch-all`.

### Task 7: Everyday app rules

**Files:**
- Create: `Packages/Clearly/Sources/ClearlyCore/Resources/Rules/apps.json`

Candidates, same sourcing rule as Task 6. Each chat/meeting app rule sets `inUse.apps` to its bundle ID(s) so it shows Keep while running:

| Group | What to confirm | Safety |
|---|---|---|
| Slack | Cache folders (App Store container and direct-download paths) | safe |
| Microsoft Teams | new Teams cache folders | safe |
| Zoom | cache folder (not `~/Documents/Zoom` recordings) | safe |
| Discord | `Cache`, `Code Cache`, `GPUCache` under its support folder | safe |
| WhatsApp, Telegram | only folders a source shows are pure caches; if none, drop and say so | safe |
| Adobe | Media Cache / Media Cache Files | safe |
| iPhone & iPad updates | `~/Library/iTunes/iPhone Software Updates`, `~/Library/iTunes/iPad Software Updates` | safe, regrowth `redownloads`, action `delete` |

- [ ] **Step 1: Research and write** `apps.json`. Run `swift run clearly rules validate Sources/ClearlyCore/Resources/Rules/apps.json` → exit 0.
- [ ] **Step 2: Run** `swift test` (Task 6's `everyNewRuleHasReferences` now covers `apps.json`). Expected: PASS.
- [ ] **Step 3: Commit** `feat(rules): caches of everyday apps`.

### Task 8: Docs

**Files:**
- Modify: `README.md` (what Clearly finds: add big files, project folders, the new groups)
- Modify: `docs/rules.md` (rules need `references`; how to add a project kind in `projects.json`)
- Modify: `CONTRIBUTING.md` only if it lists where to add coverage

- [ ] **Step 1: Edit** the docs to match Tasks 1–7 as built.
- [ ] **Step 2: Commit** `docs: big files, project folders and new rules`.
