# Cold review: <ticket>, round <n>

Goal: <what the change must do, from the ticket, and what landing it enables>

You have no prior context about this change, on purpose. You get the change and the raw evidence, never the author's reasoning.

- The change: `git -C <scratch copy> diff <base>..<tip>`, a branch of `{{REPO}}` that lands on `{{TARGET}}`.
- Read only: change no file in `{{REPO}}` or any of its worktrees, and commit, push or comment nothing.
- Your copy: <a writable scratch copy>. {{quote:references/integration.md|**Reviewers** run what they need in a writable scratch copy, never in the builder's worktree.}}
- The boundary: <path>. {{quote:scripts/review-round.sh|A class is an ID from the "- <id>: <text>" lines under "## Checklist" in the ticket's newest boundary file, or other:<text>}}.
- Look hardest at: <the lenses, each with a concrete way it could fail>
- The bar: <what must hold to pass>. Already accepted: <the residual risks the owner accepted>.

## Findings

Give each finding in {{quote:references/coordinating.md|the finding shape (file and line, failure scenario, severity, fix)}}, with its class. Give a high with its proof: save the command as you ran it, on a line that starts with `$ `, and what it printed under it, and name that file. A high you could not run is a medium.

{{quote:references/coordinating.md|A high is a failure inside the change's boundary that does serious harm, and any high makes the verdict FAIL. Severity follows the harm, never who triggers it. A failure only an attacker or an operator would hit rates as high as one a user would hit. A medium is a real gap short of serious harm. It fails the verdict only when the ticket touches a guard, gate, sandbox or data handling and the medium is a defect in behaviour. A doc or operator message that misstates a security property counts as one. A test gap passes where a mutation gate runs at landing, and lands with a follow-up where none runs. Every other medium lands with a filed follow-up, named in the review record under the verdict header on a line `Follow-up: <class> <1 line>`. A low is a hardening or a nit.}}

## Runs

{{RUNS}}

## The review file

Write it from `{{COORD}}/reviews/review-template.md`. {{quote:scripts/merge-reviewed.sh|The review file's first VERDICT: line must read "VERDICT: PASS", and it must hold a line "Reviewed-tip: <full commit ID>" equal to the branch tip.}} The `Ticket:` and `Round:` lines are the ones `review-round.sh open` printed.
