# Testing Requirements

## Minimum Test Coverage: 80%

Test Types (ALL required):
1. **Unit Tests** - Individual functions, utilities, components
2. **Integration Tests** - API endpoints, database operations
3. **E2E Tests** - Critical user flows (framework chosen per language)

## Test-Driven Development

MANDATORY workflow:
1. Write test first (RED)
2. Run test - it should FAIL
3. Write minimal implementation (GREEN)
4. Run test - it should PASS
5. Refactor (IMPROVE)
6. Verify coverage (80%+)

## Test Value Gate (with the coverage target, not instead of it)

Every new or changed test passes the authoring gate in eng-mode's tests playbook
(`~/.agents/skills/eng-mode/playbooks/tests.md`):

- It names the observable behavior it protects and the regression that fails it.
- It is the one owner of that contract at the strongest boundary; no replays at every layer.
- No source greps, copied inventories, self-generated expected values, or mocks that
  supply the asserted behavior.
- No test-only production seams (exports, flags, env switches only tests use).

Coverage is reached with tests that pass this gate, never by padding.
