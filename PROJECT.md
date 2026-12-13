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
- [x] Reserve placeholder directories for all ten remaining planned languages.
- [ ] Implement V, Odin, Free Pascal, OCaml and Haskell (batch 2).
- [ ] Implement Elixir, Erlang, Julia, Perl and R (batch 3).
- [ ] Add verified cross-platform binary builds and release automation.
- [ ] Extend conformance coverage, verify proxy paths and cross-platform behavior.
- [ ] IPv4/IPv6, source bind, HTTP protocol selection, adaptive concurrency, data cap, connection timings and bufferbloat reporting.
- [ ] Controlled benchmark harness, optional Cloudflare benchmarks and package releases.
- [ ] Optional self-hosted dashboard: Go backend, port 3000, Docker default bridge, optional SQLite history.

## Language inventory

This is the canonical language tracker. Source availability is separate from CI verification; check the latest pull request and raw CI logs before claiming a port has passed. Original/experimental are implementation categories, not production guarantees. Placeholder directories do not count as implementations.

| Language | Directory | Status |
|---|---|---|
| Go | [`cfspeed_go/`](cfspeed_go/README.md) | Original — source available |
| Python | [`cfspeed_py/`](cfspeed_py/README.md) | Original — source available |
| JavaScript | [`cfspeed_js/`](cfspeed_js/README.md) | Experimental — source available |
| Rust | [`cfspeed_rs/`](cfspeed_rs/README.md) | Experimental — source available |
| C# | [`cfspeed_cs/`](cfspeed_cs/README.md) | Experimental — source available |
| Bash | [`cfspeed_sh/`](cfspeed_sh/README.md) | Experimental — source available |
| C++ | [`cfspeed_cpp/`](cfspeed_cpp/README.md) | Experimental — source available |
| Zig | [`cfspeed_zig/`](cfspeed_zig/README.md) | Experimental — source available |
| PHP | [`cfspeed_php/`](cfspeed_php/README.md) | Experimental — source available |
| Java | [`cfspeed_java/`](cfspeed_java/README.md) | Experimental — source available |
| PowerShell | [`cfspeed_ps/`](cfspeed_ps/README.md) | Experimental — source available |
| Kotlin | [`cfspeed_kt/`](cfspeed_kt/README.md) | Experimental — source available |
| Swift | [`cfspeed_swift/`](cfspeed_swift/README.md) | Experimental — source available |
| Dart | [`cfspeed_dart/`](cfspeed_dart/README.md) | Experimental — source available |
| Ruby | [`cfspeed_rb/`](cfspeed_rb/README.md) | Experimental — source available |
| C | [`cfspeed_c/`](cfspeed_c/README.md) | Experimental — source available; initial CI fixes pending verification |
| Nim | [`cfspeed_nim/`](cfspeed_nim/README.md) | Experimental — source available; initial CI fixes pending verification |
| D | [`cfspeed_d/`](cfspeed_d/README.md) | Experimental — source available; initial CI fixes pending verification |
| Crystal | [`cfspeed_cr/`](cfspeed_cr/README.md) | Experimental — source available; initial CI fixes pending verification |
| Lua | [`cfspeed_lua/`](cfspeed_lua/README.md) | Experimental — source available; initial CI fixes pending verification |
| V | [`cfspeed_v/`](cfspeed_v/README.md) | Planned — placeholder only |
| Odin | [`cfspeed_odin/`](cfspeed_odin/README.md) | Planned — placeholder only |
| Free Pascal | [`cfspeed_pas/`](cfspeed_pas/README.md) | Planned — placeholder only |
| OCaml | [`cfspeed_ml/`](cfspeed_ml/README.md) | Planned — placeholder only |
| Haskell | [`cfspeed_hs/`](cfspeed_hs/README.md) | Planned — placeholder only |
| Elixir | [`cfspeed_ex/`](cfspeed_ex/README.md) | Planned — placeholder only |
| Erlang | [`cfspeed_erl/`](cfspeed_erl/README.md) | Planned — placeholder only |
| Julia | [`cfspeed_jl/`](cfspeed_jl/README.md) | Planned — placeholder only |
| Perl | [`cfspeed_pl/`](cfspeed_pl/README.md) | Planned — placeholder only |
| R | [`cfspeed_r/`](cfspeed_r/README.md) | Planned — placeholder only |

Target: 30 languages. Current source implementations: 20. Placeholders: 10. Cross-platform builds and binary releases are separate milestones, not additional languages.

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
