## Why

The scrub let a personal path into a PR body.

## What changed

The `gh` shim now refuses personal paths, account ids and credential values in `scripts/lint.sh` and elsewhere.

A placeholder such as `/Users/<name>/` or `[ACCOUNT_ID]` passes, and so does a bare `REDACTED`.

<!-- prose-lint allow personal-path: the docs quote the shape the rule refuses --> The rule refuses `/Users/jdoe/` as written.

## Tested

The prose-lint suite passed on the `2026-12-17T14:25:00Z` run.
