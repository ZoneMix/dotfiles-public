## SAFETY

This project's work touches guards, networks or sandboxes.

- {{quote:references/integration.md|No test or agent sends any packet to a non-loopback address to prove a block, a guard or a sandbox, ever. The host's own LAN address and a container's address are not loopback. Proof comes only from a UDP `connect()` with no send, or from reading the rule. Nothing goes to a loopback port the agent does not hold, and there are no name lookups.}}
- {{quote:references/integration.md|Run tests where the network is off: `docker run --network none`, or the sandbox's network deny.}} {{quote:references/integration.md|Stubbing `ssh`, `curl`, `gh` and similar on `PATH` and clearing credentials from the environment is a tripwire on top, not the boundary.}}
- The 1 probe this slice may run, and where: <the probe, or none>
