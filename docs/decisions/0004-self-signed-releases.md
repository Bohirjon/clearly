# 0004: Self-signed releases

## Context
Developer ID signing and notarization need the paid Apple Developer Program.
Ad-hoc builds change identity on every build, so macOS drops Full Disk Access
after each update.

## Decision
Sign releases with a self-signed "Clearly Self-Signed" certificate kept in the
author's keychain. No notarization. Releases and the Sparkle appcast are
GitHub Release assets; the app reads `releases/latest/download/appcast.xml`.

## Consequences
- First launch needs System Settings › Privacy & Security › Open Anyway.
- Full Disk Access survives updates while the certificate stays the same;
  losing it means everyone grants access again.
- Moving to Developer ID later also means everyone grants access once more.
