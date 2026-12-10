# Contributing

## Setup

Requires macOS 14 or later, Xcode with Swift 6, and XcodeGen.

```sh
brew install xcodegen
xcodegen generate
open Clearly.xcodeproj
```

The code is one Swift package at `Packages/Clearly`. The app target in `App/` is generated from `project.yml`.

## Test

```sh
swift test --package-path Packages/Clearly
```

## Format

```sh
swift format lint --strict --recursive Packages App
swift format format --in-place --recursive Packages App   # fix
```

## Boundary check

```sh
scripts/check-boundaries.sh
```

It fails if `removeItem`, `trashItem`, `unlink` or `rmdir` appear outside `Sources/ClearlyCleaning`, or if `Process`, `ProcessRunner` or `ProcessRunning` appear outside `Sources/ClearlySystem` and `Sources/ClearlyCleaning`. Test helpers are excepted. CI runs it on every pull request.

## Commits

Use [Conventional Commits](https://www.conventionalcommits.org/), for example `feat(core): add gradle rule` or `docs: fix typo`.

## Module rules

| Module | Must not |
|---|---|
| `ClearlySystem` | Know about rules, findings or cleaning. |
| `ClearlyCore` | Remove, move or modify any file. Read-only. |
| `ClearlyCleaning` | Expose `SafetyGuard` or any raw delete helper publicly. The public entry points are `Cleaner.clean(_:onItem:)` and `Cleaner.emptyFromTrash(_:cleanupID:)`, which always run the guard. |
| `clearly` (CLI) | Depend on `ClearlyCleaning` or clean anything in v1. |
| App | Contain scanning or cleaning logic. |

Use `public` only for what the app and CLI call, and `package` for what sibling modules share.

## Rule pull requests

A new or changed rule is a safety change, reviewed like code in `ClearlyCleaning`.

- CI validates the rule files.
- The maintainer approves every rule change.
- A rule with `"safety": "safe"` needs a `references` link, or a reason in the PR description.

See the [rule guide](docs/rules.md) for the format and how to test a rule. To suggest a cleanup without writing the rule, open a "Suggest a cleanup" issue.
