# 0001: Split the code into SwiftPM modules

## Context
"Every delete passes the safety guard" is the core promise; one module or
layered architecture can't make the compiler enforce it.

## Decision
One package with `ClearlySystem`, `ClearlyCore` (read-only), `ClearlyCleaning`
(the only module that removes or trashes), a `clearly` CLI and `ClearlyTestSupport`.
`SafetyGuard` and raw delete helpers are not public; commands are closed enums.

## Consequences
- App and CLI reach deletion only through `Cleaner`.
- `scripts/check-boundaries.sh` in CI bans delete calls and `Process` outside the allowed modules.
- About an hour more setup; ClearlyCleaning can later move into an admin helper.
