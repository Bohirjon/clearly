# Clearly

[![CI](https://github.com/Bohirjon/clearly/actions/workflows/ci.yml/badge.svg)](https://github.com/Bohirjon/clearly/actions/workflows/ci.yml)

Clearly is the Mac storage cleaner that tells you why. Every item it finds says what it is, what happens if you delete it, and whether it is safe. Where an item belongs to an app or tool Clearly can check, it makes sure that app or tool is not running before it deletes anything. It starts with developer tools (Xcode, NuGet, Gradle, JetBrains, Android emulators, Docker, and the caches of Rust, Python, Maven, PHP, Bun, Deno, CocoaPods, SwiftPM and Carthage) and also covers app caches (Slack, Discord, Adobe), leftovers from deleted apps, unused apps, old downloads, iPhone backups and iPhone and iPad update files, machine-learning model caches, big files and build folders of old projects, and the Trash.

## What it does

- Finds space you can get back and shows a plain-language explanation for each item.
- Labels each item Safe, Review or Keep, and says whether it comes back on its own, downloads again when needed, or is gone for good.
- For browser and app caches, apps, emulators and other items with a known owner, checks that the owner is not running, at scan time and again right before deleting. Most developer caches have no such check yet.
- Sends files you made or installed to the Trash. Deletes caches that regenerate.
- Lists big files you have not opened or changed in 30 days (600 MB or more by default; change it in Settings, General, Big files). They go to the Trash. Files in Dropbox, Google Drive, OneDrive or Box get a warning, because deleting them removes them from every device.
- Lists build folders of projects you have not touched in 30 days (`node_modules`, Rust `target`, Python `.venv`, Flutter and Gradle `build`, .NET `bin` and `obj`).
- Keeps a history of everything it removed.

## What it does not do

- No "speed up your Mac", RAM freeing, malware scanning or upsell nags.
- No inflated numbers. Sizes are allocated sizes, shown as "about 4.2 GB".
- No background monitoring, menu bar item or low-space alerts.
- No duplicate finder or disk treemap.
- Nothing that needs admin rights.

## Privacy

Scan results, paths and history never leave your Mac. The only network use is a daily update check (Sparkle), which you can turn off in Settings.

## Install

1. Download `Clearly-<version>.zip` from the [latest release](https://github.com/Bohirjon/clearly/releases/latest), unzip it and move Clearly to Applications.
2. Open it. The first time, macOS blocks it, because it is signed with its own certificate rather than a paid Apple one. Close the message.
3. Open System Settings › Privacy & Security, scroll down and click Open Anyway next to Clearly, then confirm.

You only do this once. Updates install from inside the app and keep Full Disk Access.

## Build

Requires macOS 14 or later and Xcode with Swift 6.

```sh
brew install xcodegen
xcodegen generate
open Clearly.xcodeproj
```

Debug builds are signed ad hoc, so macOS forgets Full Disk Access after every rebuild. To keep it, create `Config/Local.xcconfig` (git-ignored) with your own certificate:

```
CODE_SIGN_STYLE = Manual
CODE_SIGN_IDENTITY = Apple Development: you@example.com
DEVELOPMENT_TEAM = YOURTEAMID
```

## Test and scan

```sh
swift test --package-path Packages/Clearly
swift run --package-path Packages/Clearly clearly scan
```

`clearly scan` runs the real scanner on your Mac and prints what it finds. Add `--json` for machine-readable output. It never deletes anything.

## Contributing

New cleanup rules are the easiest way to help. See [CONTRIBUTING.md](CONTRIBUTING.md) and the [rule guide](docs/rules.md). To report a safety bug, see [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
