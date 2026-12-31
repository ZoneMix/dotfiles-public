# Design for people working alongside automation

A person may be watching progress, taking over one step, or acting directly. Design around the
handoff. When an agent or a CLI shares the flow, its API and CLI carry the interactive steps, so
the screen holds less (`process.agent-cli`). Keep the CLI's useful paths.

## Map responsibility

Choose 1 representative record and trace how it changes. Name the person or service that
can read each field, propose a change, carry it out and reverse it. The service enforces the
actual permissions. A hidden button cannot enforce them.

| Situation | What people need to see | What to check |
| --- | --- | --- |
| Background work | State, relevant scope and when it last changed | A disconnected feed cannot imply work stopped |
| Agent proposes a choice | Ask, reason, recommendation and consequence | A suggestion cannot approve itself |
| Person steers | The instruction and who acts next | Another suggestion cannot erase the instruction |
| Person takes over | Selected record, current draft and target | A late result cannot replace their edits |
| Outside action completes | Outcome, actor and source | Repeated events update the same item once |
| Outcome unknown | Last known state and how to reconcile | A retry cannot silently duplicate an effect |

Use the product's actual terms for the same action in the UI, the CLI, help and history.
A human-only step can be visible to automation as a pending state without giving it the power
to act. Record the minimum context needed to explain a change. Keep secrets and sensitive
message bodies out of logs, URLs, screenshots and analytics.

## Keep the workspace coherent

- Keep navigation, selection, filters and scroll position when the user starts acting.
  In a compact layout, open the same record with a reliable path back.
- Put controls at the point where the user needs them. A queue can show only the work
  awaiting that user and link to other activity. Keep the underlying work discoverable.
- Group repeated notices by stable record and reason. Show age and urgency separately.
  A new event cannot move a button under someone's pointer.
- Put a clear status on pending work. Distinguish waiting for an agent from waiting for
  a person. Carry the result back to the original record and update counts together.
- When pause or stop exists, name its scope. If stopping waits for a safe point, show
  the request as pending until acknowledged.
- Offer Undo when the service actually supports it. Explain any time limit and handle
  another actor changing the same item before reversal.

## Commands and optional views

If a dedicated monitoring view is useful, keep navigation and inspection available.
Explain how to take over. Read-only access must remain read-only at the service boundary.

1. Offer a command only when it exists, fits the current user's permissions and is safe
   to display. Use the actual CLI syntax and current scope. Never interpolate untrusted
   labels into executable text. Omit credentials and machine-specific secrets.
2. Keep commands readable at narrow widths. Use a visible, user-initiated copy control.
   Browsing, receiving suggestions and inspecting a record must leave the clipboard alone.
3. When a command and button perform the same operation, check both outcomes and errors
   against the same fixture. A refusal should give the same recovery advice in both.
4. If the product already offers a command pane, preserve its focus, history and keyboard
   behavior. A natural-language request or suggested command is distinct from execution.
5. For machine consumers, prefer structured results, stable identifiers and explicit errors.
   Never infer success from an empty response or a vanished row.

## Designing a draft handoff

Keep suggestions, personal edits and committed messages distinct. A draft shows where it
will go and which conversation it answers. Changing recipients or receiving a new question
may invalidate a suggestion. Keep the typed text and show what changed.

An elaboration request should show the relevant evidence or explain what is unknown.
A model can propose a follow-up question. Let the person review the final recipient and
content before sending. Avoid sending unrelated thread history to another service.

If the product only knows that someone copied text, it cannot report delivery. If the user
marks an external message sent, preserve that distinction from a confirmed in-app send.

## Prove the handoff

Use synthetic data and a test transport. Try the same record in 2 sessions.

1. Start an edit, receive an agent update and check that the edit survives.
2. Submit once, simulate a timeout, replay the event and reconcile the outcome.
3. Remove permission mid-edit. Verify the service denies the write and the UI explains it.
4. Complete a record elsewhere. Check that the original view updates without jumping focus.
5. Try a stale decision and confirm it cannot silently supersede a newer one.
6. Check that navigation, generation and retry never send messages or copy text by themselves.
7. Inspect the visible history. Verify attribution and recovery without exposing private data.

When a service cannot support the intended behavior, name the missing capability. Keep
unsupported controls out of the live interface. A mockup may show a labelled proposal.
