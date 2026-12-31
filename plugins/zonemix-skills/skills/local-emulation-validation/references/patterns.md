# Local emulation patterns

Use these lists to set expectations before a batch and to word its results.

Expect some findings to reproduce in full, some at one layer only (the security filter, the data
layer or a single leg of the chain), and some not to be feasible locally at all.

## Common not-feasible reasons

1. Private artifacts that exist only on a private artifact server.
2. Logic that lives in the database and isn't in the repo, such as stored procedures.
3. Licensed or enterprise-only runtimes and middleware.
4. Identity-provider-dependent claims or LDAP behaviour that a mock can't stand in for.
5. Encrypted configuration or vault-backed secrets needed at startup (such as JNDI).
6. A timebox overrun on a huge Spring component scan or a multi-module build.

Record the reason and move on. "Not feasible" doesn't mean "not vulnerable".

## Stand-ins that worked

- An H2 or Postgres container in place of Oracle, with the schema rebuilt from the repo's DDL or
  entity classes. H2 `CREATE ALIAS` also proves SQL-injection-to-code paths safely.
- A small Python HTTP stub for upstream APIs, the identity provider's userinfo, or an OPA or policy
  endpoint.
- Header injection in place of an SSO front: set the identity headers the app trusts (`AUTH_USER`,
  `Remote-User`, `X-Forwarded-Email`) to test whether the app checks them itself.
- A local listener container for SSRF and callback proofs, never a public callback service.

## How severity can move

- **Stronger than rated:** the same input reaches more sinks than reported, or a second weakness in
  the lab build completes the chain.
- **Weaker than rated:** the vulnerable code isn't in the deployed revision, isn't reachable, or
  needs something an attacker wouldn't have.
- **PoC corrections:** a wrong route or header name. Fix the PoC and say so.

## Evidence checklist

- Commit id and the repo path the build came from.
- Build command, run command, image digest and resource caps.
- Stand-ins, each with one line on why.
- The proof: sanitized requests and responses, with markers only.
- Classification: reproduced, partial (which layer), built but not reproduced, or not feasible (why).
- Severity note: holds, stronger or weaker, with the reason.
- Secrets seen, by file and key name only.
