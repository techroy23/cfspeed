# Project roadmap

cfspeed is a multi-language SDK and CLI for Cloudflare connection diagnostics. Go and Python remain supported independent implementations.

- [x] Define shared target measurement contract and backwards-compatible JSON schema.
- [ ] Reconcile Go/Python defaults, statistics, cancellation, byte accounting and proxy behavior; add cross-language conformance checks.
- [x] Experimental Rust SDK/CLI (blocking reqwest, phase timeouts; cancellation pending).
- [ ] TypeScript typings and full proxy/transport parity for Node.js.
- [x] Experimental Bash/curl and C# implementations.
- [x] Twenty-language CI matrix and build artifacts; shared loopback CLI smoke tests for new ports.
- [x] Experimental C++, Zig, PHP, Java and PowerShell ports; add shared loopback checks.
- [x] Experimental Kotlin, Swift, Dart and Ruby ports; shared loopback checks.
- [x] Experimental C, Nim, D, Crystal and Lua CLI source implementations and CI jobs.
- [ ] Evaluate V, Odin, Free Pascal, OCaml, Haskell, Elixir, Erlang, Julia, Perl and R as additional independent ports.
- [ ] Extend conformance coverage, verify proxy paths and cross-platform behavior.
- [ ] IPv4/IPv6, source bind, HTTP protocol selection, adaptive concurrency, data cap, connection timings and bufferbloat reporting.
- [ ] Controlled benchmark harness, optional Cloudflare benchmarks and package releases.
- [ ] Optional self-hosted dashboard: Go backend, port 3000, Docker default bridge, optional SQLite history.

## Existing gaps found by source inspection

| Area | Go | Python |
|---|---|---|
| Default payload | 10 MB | 10 MiB |
| Idle probes | 5 | 20 |
| Jitter | mean absolute deviation from median | median absolute deviation |
| Failed workers | counts request failures including some deadline cancellations | counts repeated failed requests |
| Throughput time | actual elapsed | configured duration even if work overruns |
| HTTP errors | status not checked during transfer | error bodies returned and counted |
| Proxy | malformed proxy may fall back to direct | SOCKS5 handler defines socket helper but never hooks connection creation |
| Timeout | context and request timeout | per-phase timeout, not overall |

Do not advertise cross-language benchmark equivalence until these gaps are addressed and tested. Do not silently change API behavior or release packages from pull requests.
