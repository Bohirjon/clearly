# 0002: Cleanup knowledge lives in JSON rule files

## Context
New toolchains and caches should be data, not code, so contributors can add
them in a pull request. Cases that must read what they matched need logic.

## Decision
Rules are JSON (`{ "schemaVersion": 1, "rules": [ ... ] }`), bundled in v1.
Anything that reads a config, a process's arguments or a companion file is a
detector in code. `RuleCatalog` rejects unknown keys, unknown schema versions,
duplicate IDs, paths not starting with `~/`, `..` components, `command` actions,
and `trash` rules whose `regrowth` isn't `gone`. Rule IDs are `<group>.<name>`
and stable forever. Rules may carry `references` URLs.

## Consequences
- One test checks every bundled rule, so adding a rule needs no new test code.
- Rule PRs are safety changes: CI validates them and the author approves them.
- Adding an optional key is minor within schema 1; anything else bumps the version.
- Later rule sources (folder, remote pack) are additional `RuleCatalog` sources.
