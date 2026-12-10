# 0003: Open source under the MIT license

## Context
A tool that deletes files earns trust by being readable, and contributors can
extend its rules.

## Decision
Public on GitHub, MIT license. CI on pull requests (including forks) runs
format lint, the boundary check, `swift test` and the app build, with no
secrets. Signing, notarization, the Sparkle EdDSA key and releases stay on the
author's machine.

## Consequences
- Needs README, CONTRIBUTING, SECURITY, `docs/rules.md` and issue/PR templates.
- No secret is ever stored in the repo or in CI.
- "Clearly deleted something it shouldn't" bugs go through private vulnerability reporting.
