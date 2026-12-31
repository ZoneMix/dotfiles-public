# Writing tests: boundaries and cost (shell, Go, Python and TypeScript)

## Prove behavior at the owning boundary

Prove a caller-visible contract through its production owner, with fixed
external I/O fixtures and independent expected values. Prefer focused
integration tests and independent unit contracts over mocked internal
decisions. Name the credible regression and what the test cannot prove.

Work in vertical slices: failing behavior, coherent repair, passing proof.
Regressions must fail on the original defect, not on fixture setup. Use
synthetic content and keep credentials out of fixtures and captures.

Too many private controls suggest fragmented ownership, not a need for
test-only exports.

## Boundaries by stack

- **Bash tools:** run the real script or sourced library function with stub
  binaries (`govc`, `ssh`, `security`, `curl`) first on `PATH`, under the stub
  rule in `audit.md`. Drive stub behavior with env
  vars; record calls to a file and assert on observable effects (exit code,
  output, files written), not on the exact stub argv unless the argv is the
  contract (for example a secret must never appear in it).
- **Go CLIs talking to vSphere:** use govmomi's simulator (`vcsim`) for the
  vCenter boundary; wrap it only for behavior it lacks (for example VM
  questions). Fake SSH runners at the guest boundary. Prefer table-driven tests.
- **Python (pytest):** run the real module, CLI or app through its entry, with stores and files
  under `tmp_path`, a real ASGI or WSGI test client, and external transports stubbed by a local
  server such as `http.server`. Use `monkeypatch` only at an external boundary, never on the
  module's own helpers. Property tests use Hypothesis, with each shrunk failing input kept as an
  `@example`. Parametrize 1 test over its cases instead of copying it.
- **TypeScript (vitest):** test library logic directly and components through the DOM a user
  sees, with `vi.useFakeTimers()` instead of real waits. Vitest strips types without checking
  them, so keep the typecheck (`tsc --noEmit` or `svelte-check`) and the production build in the
  gate beside it.
- **Terminal output:** test color and width detection through real TTY and
  pipe paths (`script -q /dev/null` on macOS), and assert no ANSI or `\r`
  reaches a piped log. Golden files need reviewed diffs.
- **Secrets:** assert the secret never appears in argv, output, logs or files,
  using an obvious fake value.

## Cost

- Keep a file's tests under about 5 seconds; explain anything over 30.
- Inject clocks and timeouts, and follow the sleep rule in `audit.md`.
- Isolate state per test (temp dirs, `t.TempDir()`, `mktemp -d`), and clean up.
- Reuse suite-level fixtures instead of rebuilding per test.

## Never

- Contact real infrastructure (vCenter, VMs, Keychain, the network) from tests.
- Add a production flag, export or env switch only so a test can reach in.
