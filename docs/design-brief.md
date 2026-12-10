# Clearly — Interface Design Brief

*"Clearly" is a working name.*

## What it is

A native macOS app that frees disk space and **tells you why** each thing is safe
to delete. Other cleaners show "System Junk: 12 GB [Clean]". Clearly shows
"Xcode test simulator copies — 42 GB — Safe — comes back on its own the next time
you run tests", and checks that nothing is using it first.

**Who it's for:** anyone whose Mac is full and who doesn't know what's safe to
delete. Developers first (they lose the most space, to tools like Xcode, Android
Studio, Docker and package caches), but the interface must make sense to people
who've never opened Terminal.

**The feeling we want:** calm, honest, in control. Like a careful friend going
through your disk with you.

**Avoid:**
- alarm: red warnings, "Your Mac is in danger", scare numbers
- gamification: confetti, scores, "Mac health 62%"
- upsell banners

## Platform and style

- **Platform:** macOS 14+, built in SwiftUI. Design with native macOS patterns:
  - sidebar or single window, toolbar, disclosure groups, sheets
  - SF Symbols and SF Pro
  - system accent colour
- **Appearance:** light and dark mode both required.
- **Window size:** default about 900 × 640 pt; it must work down to 720 × 520.
- **Accessibility:**
  - Badges must not rely on colour alone: they always carry a text label.
  - Full keyboard navigation.
  - VoiceOver labels on every control.

## Core vocabulary (show these consistently)

**Safety badge** on every item:

| Badge | Meaning | Selection |
|---|---|---|
| **SAFE** | Comes back by itself or downloads again | Pre-checked |
| **REVIEW** | Your data, or costly to recreate | Unchecked |
| **KEEP** | In use right now; cannot be selected | Disabled, with the reason shown (e.g. "Spotify is running") |

**Regrowth line** on every item, using this exact wording:
- "Comes back on its own"
- "Downloads again when needed"
- "Gone for good"

**Sizes** are approximate: "about 42 GB". If a folder couldn't be fully read, say
"at least 3 GB".

## Screens and states

1. **Welcome / Full Disk Access** (first launch)
   - Title: "Let Clearly see your whole disk"
   - Body: "Clearly needs Full Disk Access to find caches, app leftovers and
     backups in protected folders. It only reads file names and sizes, and never
     deletes anything without asking."
   - Privacy line: "Clearly only connects to the internet to check for updates.
     You can turn that off in Settings."
   - Buttons: **Open System Settings** (primary), **Continue without**.
   - Optional: a tiny illustration of the System Settings toggle to look for.
2. **Home, before a scan.** Disk usage (used / free / total), one primary **Scan**
   button, and the date of the last cleanup if there was one.
3. **Scanning.** Results appear while the scan is still running. Show which area
   is being checked ("Checking Xcode…"), a running total found so far, and
   **Cancel**.
4. **Results** (main screen; see the layout sketch below)
   - Header: disk used and free, plus **Scan again**.
   - Categories, in this order:
     - Developer tools
     - Caches
     - Apps you don't use
     - Leftovers from deleted apps
     - Downloads & installers
     - What's in "System Data" (info only, no checkboxes)
   - Each category: title, total size, expand/collapse. Sorted by size within.
   - Each row: checkbox · title · size · badge · regrowth line.
   - A row expands to show:
     - the explanation sentence
     - "If you delete it: …"
     - the KEEP reason, when there is one
     - the paths, each with **Reveal in Finder**
   - Footer: "Selected: about 99 GB" and **Review & clean…**
5. **Partial access.** The user skipped Full Disk Access. Results still show, with a
   persistent but gentle banner: "Some folders are hidden from Clearly. Grant Full
   Disk Access to see everything." It includes a button to fix it.
6. **Nothing found.** "Your Mac looks tidy. Nothing worth cleaning right now."
7. **Info-only cards** (System Data, Docker not running):
   - Docker: "Open Docker to measure its disk use."
   - System Data: explains local Time Machine snapshots and swap, and says Clearly
     can't remove those yet.
8. **Confirm sheet**
   - Body: "Delete 9 items (about 118 GB)."
   - If anything goes to the Trash, add: "3 items (about 4 GB) go to Trash —
     empty them from Trash to get that space back."
   - List of the selected items, then **Clean** / **Cancel**.
9. **Cleaning.** Progress through the items; cannot be cancelled midway (or show
   what's done so far).
10. **Done**
    - Headline: "Freed about 118 GB".
    - A list of anything skipped or failed, with the reason ("Now in use: Spotify
      is running", "Already gone").
    - **Empty these from Trash**, shown only if something went to the Trash.
    - If an app was removed, add: "Scan again to find what Postman left behind."
11. **History.** Past cleanups, newest first. Each shows the date, total freed and
    the items (title, size, result), and can be expanded.
12. **Settings.** A "Check for updates automatically" toggle and a "Check for
    Updates…" button.
13. **App icon.** Something that suggests clarity or space, never a broom or a
    trash can.

## Layout sketch (results — a starting point, not a spec)

```
┌ Clearly ─────────────────────────────────────────────────────────────┐
│ Disk: 405 GB used · 11 GB free                     [ Scan again ]    │
│                                                                      │
│ Developer tools                                   148 GB  ▾          │
│  ☑ NuGet package cache          57 GB  SAFE   Downloads again when   │
│                                                needed                │
│  ☑ Xcode test simulator copies  42 GB  SAFE   Comes back on its own  │
│  ☐ Android emulator "Pixel_7a"  24 GB  REVIEW Gone for good          │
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

## Sample data (sizes from a real developer Mac at 98% full; dates and the installer row are illustrative)

| Item | Size | Badge | Regrowth | Explanation |
|---|---|---|---|---|
| NuGet package cache | 57 GB | SAFE | Downloads again when needed | Packages .NET projects downloaded. Restores fetch them again. |
| Xcode test simulator copies | 42 GB | SAFE | Comes back on its own | Copies Xcode makes when it runs tests in parallel. |
| Android emulator "Pixel_7a" | 24 GB | REVIEW | Gone for good | Apps and data installed on this emulator are lost. |
| Android emulator "Pixel_8_API37" | 3.2 GB | KEEP | Gone for good | The emulator is running. |
| JetBrains caches | 8.1 GB | SAFE | Comes back on its own | IDE indexes; rebuilt next time Rider opens. |
| Old JetBrains settings: Rider 2025.3 | 2.8 GB | REVIEW | Gone for good | Settings of a Rider version you no longer use. |
| Claude desktop VM bundle | 10 GB | SAFE | Downloads again when needed | Only re-downloaded if you use its VM features. |
| Spotify cache | 5.1 GB | KEEP | Comes back on its own | Spotify is running. |
| Brave cache | 2.2 GB | SAFE | Comes back on its own | Pages load slightly slower for a day. |
| Docker images & build cache | 3.0 GB | REVIEW | Downloads again when needed | Images pull again when a project needs them. Volumes are never touched. |
| Postman (not installed) | 343 MB | REVIEW | Gone for good | Settings and data left behind by a deleted app. |
| Discord (not installed) | 794 MB | REVIEW | Gone for good | Cache and settings left behind by a deleted app. |
| Unused app: ZAP | 661 MB | REVIEW | Gone for good | Last opened 9 months ago. |
| Old installer: Docker.dmg | 610 MB | REVIEW | Gone for good | Downloaded 4 months ago. |
| Local Time Machine snapshots | — | info | — | macOS removes these automatically when space runs low. |

## Deliverables

1. Results screen: light and dark, at default size, with one row expanded.
2. Welcome / Full Disk Access screen.
3. Confirm sheet and Done screen.
4. The states: scanning, partial access, nothing found, info cards.
5. History and Settings: simple versions are fine.
6. App icon: 2–3 directions.
7. A short component sheet: the badge, the regrowth line, a row (collapsed and
   expanded), a category header and the footer.
