## Why

Agents wrote dashes and semicolons into every PR body, and nothing caught them.

## What changed

- A `gh` shim lints the body before an issue, PR or comment write.
- The vault gets a warn-only `commit-msg` hook.

> [!NOTE]
> The shim never touches `gh api` or `gh pr view`.

## Tested

```sh
bash system/tests/prose-lint/run.sh   # 0 failures; a; b — fine inside code
```
