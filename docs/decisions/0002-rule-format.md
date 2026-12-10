# 0002: Cleanup knowledge lives in JSON rule files

## Context
New toolchains should be data, not code, so contributors can add them by PR.
Cases that must read what they matched need logic.

## Decision
Rules are JSON (`{ "schemaVersion": 1, "rules": [...] }`), bundled in v1.
Anything reading a config, process arguments or companion file is a detector.
`RuleCatalog` rejects unknown keys or versions, duplicate IDs, paths not under
`~/`, `..`, `command` actions, and `trash` rules unless regrowth is `gone`.

## Consequences
- One test checks every bundled rule; adding a rule needs no test code.
- Rule PRs are safety changes, reviewed like ClearlyCleaning code.
- Optional keys are minor within schema 1; else bump the version.
