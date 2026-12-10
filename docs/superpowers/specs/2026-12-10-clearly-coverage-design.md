# Clearly — Wider coverage: more toolchains, big files, project folders

Status: draft for approval. Date: 2026-12-10. Builds on
`2026-12-10-clearly-v1-design.md` (the v1 spec); everything there still holds
unless this document says otherwise.

## 1. Intent

Clearly v1 was shaped by one developer Mac (.NET, Xcode, Android, JetBrains).
People who use it will differ: a Rust developer, a Python data scientist, a
web developer, someone who never opened Terminal. Each should find most of
their reclaimable space, explained, in one scan.

The promise stays the same: **every item says why**. We widen coverage by
adding things we can explain, not by listing folders we can't.

Why a non-developer would open Clearly instead of Apple's free Storage
settings: one scan covers caches, leftovers and forgotten files together;
big files are ordered by how *forgotten* they are, not only by size; and every
item says what it is in plain words.

## 2. Goals, non-goals, anti-goals

**Goals**
1. **More rules.** Cover the ~15 developer toolchains that hold the most
   space, plus the everyday apps non-developers use most (chat, video calls,
   Creative Cloud, iPhone/iPad update files). Every new rule carries at least
   one reference that backs its path and its "if deleted" line.
2. **`~/.cache` catch-all.** Same shape as the existing `caches.other-apps`
   catch-all for `~/Library/Caches/*`, so command-line tools we have no rule
   for still show up as "Other caches".
3. **Big files.** Single files at or above a size threshold (default
   600 MB, changeable in Settings) anywhere in the home folder outside
   `~/Library`, ordered so the most forgotten come first.
4. **Project build folders.** Folders like `node_modules` or Rust `target/`
   inside projects the user hasn't touched for 30 days, recognised by a
   marker file next to them.

**Non-goals**
- Listing unknown folders with no explanation ("Unknown, review").
- A rules feed downloaded at run time (breaks "no network except updates").
- Duplicates, disk treemap, Photos library, deleting Messages attachments
  from disk (Messages has its own "Review large attachments").
- Big files inside `~/Library` or inside any package (`.app`,
  `.photoslibrary`, `.pvm`, …).
- Every toolchain that exists. The long tail is covered by the two catch-alls.

**Anti-goals**
- Breaking the project someone is working on (deleting its `node_modules`
  mid-week).
- Downloading cloud files to measure them: an iCloud Drive / Dropbox /
  OneDrive placeholder must never be read in a way that fetches it.
- Flooding the list: a big file that was opened last week isn't forgotten,
  and a folder named `build` that is someone's real work isn't build output.
- Calling a person's own file "safe".

## 3. Approaches

| | Approach | Trade-off |
|---|---|---|
| **A (chosen)** | Rules as JSON in the app bundle (as today); big files and project folders found by detectors that share **one walk** of the home folder; project kinds are data (marker → build folder). | Reuses the rule engine untouched; one extra walk per scan; new project kinds need no code. |
| B | Extend the rule format with recursive globs and "sibling file" conditions so project folders and big files become rules. | One mechanism, but the rule engine grows a recursive matcher, each such rule walks the tree on its own (slower), and the format gets harder to review. |
| C | Download a rules catalog from a server so it grows without app releases. | Fastest growth, but breaks the "no network except updates" anti-goal from v1. |

Chosen: **A**. Rules stay as easy to review as today, and the expensive part
(walking the home folder) happens once.

Catalog vs. discovery: we also weighed finding *unknown* large folders and
showing them unexplained. Rejected: it contradicts "tells you why". The
`~/.cache` catch-all is the only concession, and those items are still
explained as "temporary files a tool keeps".

## 4. Decisions

### 4.1 New rules

- Plain JSON rules in `Packages/Clearly/Sources/ClearlyCore/Resources/Rules/`,
  following `docs/rules.md`. No schema change is expected; if one is needed
  it is a builder call recorded in the plan.
- **Every new rule has at least one entry in `references`** (official docs
  or the tool's source) that supports the path and the regrowth claim.
  A rule whose path can't be sourced doesn't ship.
- Starting list (paths to be confirmed against sources; group in parentheses):
  - Rust (`Rust`): Cargo registry and git caches under `~/.cargo`.
    Old `~/.rustup` toolchains are *not* a rule (removing one is
    `rustup toolchain uninstall`); park for a detector later.
  - Go (`Go`): build cache only. The module cache is stored read-only and
    deleting it would need a chmod step in the cleaner; parked *(my call)*.
  - Java (`Maven`): `~/.m2/repository`.
  - Python (`Python`): uv, Poetry, conda package cache (`pkgs`).
    Not `pyenv` versions or conda environments (installed software).
  - JavaScript extras: Bun, Deno.
  - Dart/Flutter (`Flutter`): pub cache (dropped, no source).
  - Apple: CocoaPods cache, SwiftPM cache, Carthage.
  - Editors (dropped, no source): VS Code and Cursor caches (`CachedData`,
    `CachedExtensionVSIXs`, `Cache`), not extensions themselves.
  - PHP (`Composer`), Unity cache, Hugging Face cache (`~/.cache/huggingface`,
    **Review**: models can be many GB and slow to download again).
  - Everyday apps: Slack, Microsoft Teams, Zoom, WhatsApp, Telegram, Discord
    caches; Adobe/Creative Cloud media caches; iPhone/iPad software update
    files (`.ipsw`). For chat apps, only folders a source shows are pure
    caches; a folder that may hold the only copy of received media doesn't
    ship *(my call)*.
    **As shipped:** Microsoft Teams and Zoom dropped (the paths reset the
    app instead of cleaning a cache); WhatsApp and Telegram dropped (no
    source for a pure-cache folder).
  - Not Mail attachment downloads: they sit under a `com.apple.*` path, which
    `SafetyGuard` rejects, and the guard is not loosened *(my call)*.
- Order of work: biggest typical size first. If time runs short, the
  long tail is cut, not the references.
- Many of these live under `~/Library/Caches/*` and today appear as
  "Other app caches". A named rule replaces that with a real explanation;
  the existing precedence (specific rule beats catch-all) already handles it.

### 4.2 `~/.cache` catch-all

- One rule, `caches.dot-cache` (name is the builder's), `paths: ["~/.cache/*"]`,
  `granularity: each`, `catchAll: true`, `minSizeMB: 50`, safety `safe`,
  regrowth `regenerates`, action `delete`.
- Title "Other tool caches", group "Command-line tools".
- Specific rules (uv, Hugging Face, …) win over it, as they do today.

### 4.3 Big files

- New category **Big files** (`Category.bigFiles`), its own section.
- Scope: regular files under the home folder, at or above the threshold,
  **excluding** `~/Library`, the Trash, hidden folders (`~/.cache`,
  `~/.ollama`, … belong to tools), anything inside a package (any
  directory the system treats as a package), symlinks, other volumes
  mounted under home, and paths already claimed by a rule, detector or
  project folder *(hidden folders and mounts: my call)*.
- Files opened within the last **30 days** aren't listed; they aren't
  forgotten. No cap on the count *(my call)*.
- Threshold: default **600 MB**, changeable in Settings (a number in MB).
  Allocated size, as elsewhere.
- Cloud placeholders: a file with no local data (dataless / evicted) is
  skipped. Measuring must never trigger a download.
- Each item shows: file name, the folder it's in, kind (video, disk image,
  archive, installer, other — from the file's type), size, and **last
  opened** ("Last opened 14 months ago", or "Never opened" when the system
  has no record).
- Order: most forgotten first. Within the section, sort by last-opened
  date, oldest first; files with no record go first; ties by size.
- Explanation per kind, e.g. video: "A video file. Clearly doesn't know
  what's in it." `ifDeleted`: "It goes to the Trash. You can put it back
  until you empty the Trash."
- Safety **review**, action **trash**, never preselected (the existing
  `Selection.addDefaults` already selects only `safe`).
- Synced folders: when the file is inside a folder that syncs (iCloud
  Desktop & Documents, a Dropbox / Google Drive / OneDrive / Box folder),
  `ifDeleted` adds "This folder syncs, so it's also removed from your other
  devices." Listed, not excluded *(my call)*.
- Files the scan also finds as installers in Downloads keep their existing
  rule (`downloads.old-installers`); claimed paths aren't listed twice.

### 4.4 Project build folders

- A data file (e.g. `Resources/projects.json`) lists project kinds:
  marker file name(s), build folder name, title, regrowth command.
  Starting set:

  | Kind | Marker next to it | Folder | Rebuilt by |
  |---|---|---|---|
  | Node.js | `package.json` | `node_modules` | `npm install` (or the project's package manager) |
  | Rust | `Cargo.toml` | `target` | `cargo build` |
  | Python | `pyproject.toml` or `requirements.txt` | `.venv` | the project's install step |
  | Flutter | `pubspec.yaml` | `build` | `flutter build` |
  | Gradle | `build.gradle` or `build.gradle.kts` | `build` | `gradle build` |
  | .NET | a `*.csproj` / `*.fsproj` | `bin`, `obj` | `dotnet build` |

- A folder counts only when its marker sits **in the same parent folder**.
- The project is "untouched" when no file in the project folder, outside
  the build folder and `.git`, has a modification date in the last
  **30 days** (file dates, not folder dates). The age is fixed in this
  version (not a setting) *(`.git` and file dates: my call)*.
- Nested build folders (a `node_modules` inside a `node_modules`) are not
  listed separately; the outermost one wins and the walk doesn't descend
  into a found build folder.
- Category **developer**, group by kind ("Rust projects"), one item per
  project: title is the project folder name, detail shows its path and
  "Last changed 3 months ago".
- Safety **review**, action **delete** (it regenerates), regrowth
  `regenerates`, never preselected.
- `ifDeleted` names the command, e.g. "Run `cargo build` in the project to
  get it back."

### 4.5 The shared walk

- One walk of the home folder serves big files and project folders. It
  skips `~/Library`, the Trash, packages, symlinks, and the inside of any
  build folder it has already matched.
- It runs in the detector phase of the scanner (buffered, admitted deepest
  first, as v1 §8 requires) so overlap with rules is decided the same way
  as today. Project folders take precedence over big files inside them.
- It stops promptly on cancel, like the other walks.
- It doesn't descend into hidden folders, except to recognise a hidden
  build folder (`.venv`) next to its marker.
- Folders it can't read (no Full Disk Access) are skipped and counted
  toward the existing "couldn't see everything" banner; no extra prompts
  *(my call)*.

### 4.6 Model change

- `Finding` gets optional fields for a detail line (folder, "Last opened …")
  and a sort date, and the Results view sorts Big files by that date instead
  of size. Optional, so rules, history and the CLI JSON stay compatible
  *(my call)*.

## 5. Constraints (from v1, still binding)

- Swift 6, macOS 14+, no third-party dependencies in ClearlyCore.
- ClearlyCore stays read-only; only ClearlyCleaning deletes
  (`scripts/check-boundaries.sh` must keep passing).
- Operates only inside the home folder.
- No network traffic. Scan results never leave the Mac.
- Rule copy is plain, short, and says what happens if deleted.

## 6. Left to the builder

- How "last opened" is read (Spotlight's last-used date is the obvious
  source; the fallback when Spotlight has nothing is "Never opened").
- How the threshold reaches the scanner (Settings → scan options) and
  whether the CLI gets a flag for it.
- Exact rule IDs, titles, and which everyday apps make the first cut,
  ranked by typical size.
- Whether the shared walk is one detector producing both kinds or two
  detectors sharing a walk result.
- Kind detection for big files (UTType conformance is the obvious route).
