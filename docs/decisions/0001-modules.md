# 0001: Split the code into SwiftPM modules

## Context
"Every delete passes the safety guard" is the product's core promise. One big
module (A) or layered clean architecture (C) cannot make the compiler help.

## Decision
One package, `Packages/Clearly`, with `ClearlySystem` (asks macOS),
`ClearlyCore` (read-only model, rules, scanner), `ClearlyCleaning` (the only
module that removes or trashes), a `clearly` CLI and `ClearlyTestSupport`.
`SafetyGuard` and raw delete helpers are not public. Commands are closed enums,
never free-form strings.

## Consequences
- The app and CLI reach deletion only through `Cleaner`.
- `scripts/check-boundaries.sh` (run in CI) fails on `removeItem`, `trashItem`,
  `unlink`, `rmdir` outside ClearlyCleaning, and `Process`/`ProcessRunner`/
  `ProcessRunning` outside ClearlySystem and ClearlyCleaning (test helpers excepted).
- About an hour more setup than one module; ClearlyCleaning can later move into
  an admin helper.
