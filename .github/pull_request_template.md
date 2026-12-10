## Summary

<!-- What changed and why. -->

## Testing

<!-- What you ran, e.g. swift test, clearly rules validate, clearly scan --json. -->

## Rule checklist

Skip this if the PR does not touch a rule.

- [ ] `clearly rules validate` passes on the changed files
- [ ] `references` links to a source, or the PR says why none exists
- [ ] The safety level is justified (`safe` regrows or downloads again; anything with user data is `review`)
- [ ] No `com.apple` paths, unless the rule names them on purpose
