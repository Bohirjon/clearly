# Clearly

[![CI](https://github.com/Bohirjon/clearly/actions/workflows/ci.yml/badge.svg)](https://github.com/Bohirjon/clearly/actions/workflows/ci.yml)

Clearly is the Mac storage cleaner that tells you why. Every item it finds says what it is, what happens if you delete it, and whether it is safe. Where an item belongs to an app or tool Clearly can check, it makes sure that app or tool is not running before it deletes anything. It starts with developer tools (Xcode, NuGet, Gradle, JetBrains, Android emulators, Docker) and also covers app caches, leftovers from deleted apps, unused apps, old downloads, iPhone backups and the Trash.

## What it does

- Finds space you can get back and shows a plain-language explanation for each item.
- Labels each item Safe, Review or Keep, and says whether it comes back on its own, downloads again when needed, or is gone for good.
- For browser and app caches, apps, emulators and other items with a known owner, checks that the owner is not running, at scan time and again right before deleting. Most developer caches have no such check yet.
- Sends files you made or installed to the Trash. Deletes caches that regenerate.
- Keeps a history of everything it removed.

## What it does not do

- No "speed up your Mac", RAM freeing, malware scanning or upsell nags.
- No inflated numbers. Sizes are allocated sizes, shown as "about 4.2 GB".
- No background monitoring, menu bar item or low-space alerts.
- No duplicate finder, disk treemap or build-folder sweeper.
- Nothing that needs admin rights.

## Privacy

Scan results, paths and history never leave your Mac. The only network use is a daily update check (Sparkle), which you can turn off in Settings.

## Build

Requires macOS 14 or later and Xcode with Swift 6.

```sh
brew install xcodegen
xcodegen generate
open Clearly.xcodeproj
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
