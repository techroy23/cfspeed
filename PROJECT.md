# Project roadmap

cfspeed is a multi-language SDK and CLI for Cloudflare connection diagnostics. Go and Python are the original implementations; all ports require the release-readiness gate before stable classification.

- [x] Define shared target measurement contract and backwards-compatible JSON schema.
- [ ] Reconcile Go/Python defaults, statistics, cancellation, byte accounting and proxy behavior; add cross-language conformance checks.
- [x] Experimental Rust SDK/CLI (blocking reqwest, phase timeouts; cancellation pending).
- [ ] TypeScript typings and full proxy/transport parity for Node.js.
- [x] Experimental Bash/curl and C# implementations.
- [x] Thirty-language CI matrix and build artifacts; shared loopback CLI smoke tests for new ports.
- [x] Experimental C++, Zig, PHP, Java and PowerShell ports; add shared loopback checks.
- [x] Experimental Kotlin, Swift, Dart and Ruby ports; shared loopback checks.
- [x] Experimental C, Nim, D, Crystal and Lua CLI source implementations and CI jobs.
- [x] Reserve placeholder directories for all ten remaining planned languages.
- [x] Add experimental V, Odin, Free Pascal, OCaml and Haskell source and CI (batch 2); passed PR #6 CI audit.
- [x] Add experimental Elixir, Erlang, Julia, Perl and R source and CI (batch 3); passed PR #7 smoke-test log audit.
- [ ] Complete the [security and correctness release gate](SECURITY_AUDIT.md) before binary release work.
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
| C | [`cfspeed_c/`](cfspeed_c/README.md) | Experimental — passed PR #5 CI audit |
| Nim | [`cfspeed_nim/`](cfspeed_nim/README.md) | Experimental — passed PR #5 CI audit |
| D | [`cfspeed_d/`](cfspeed_d/README.md) | Experimental — passed PR #5 CI audit |
| Crystal | [`cfspeed_cr/`](cfspeed_cr/README.md) | Experimental — passed PR #5 CI audit |
| Lua | [`cfspeed_lua/`](cfspeed_lua/README.md) | Experimental — passed PR #5 CI audit |
| V | [`cfspeed_v/`](cfspeed_v/README.md) | Experimental — passed PR #6 CI audit |
| Odin | [`cfspeed_odin/`](cfspeed_odin/README.md) | Experimental — passed PR #6 CI audit |
| Free Pascal | [`cfspeed_pas/`](cfspeed_pas/README.md) | Experimental — passed PR #6 CI audit |
| OCaml | [`cfspeed_ml/`](cfspeed_ml/README.md) | Experimental — passed PR #6 CI audit |
| Haskell | [`cfspeed_hs/`](cfspeed_hs/README.md) | Experimental — passed PR #6 CI audit |
| Elixir | [`cfspeed_ex/`](cfspeed_ex/README.md) | Experimental — passed PR #7 smoke tests; release audit pending |
| Erlang | [`cfspeed_erl/`](cfspeed_erl/README.md) | Experimental — passed PR #7 smoke tests; release audit pending |
| Julia | [`cfspeed_jl/`](cfspeed_jl/README.md) | Experimental — passed PR #7 smoke tests; release audit pending |
| Perl | [`cfspeed_pl/`](cfspeed_pl/README.md) | Experimental — passed PR #7 smoke tests; release audit pending |
| R | [`cfspeed_r/`](cfspeed_r/README.md) | Experimental — passed PR #7 smoke tests; release audit pending |

Target: 30 languages. Current source implementations: 30. Placeholders: 0. Cross-platform builds and binary releases are separate milestones, not additional languages.

## Existing gaps found by source inspection

Historical pre-audit baseline. See [SECURITY_AUDIT.md](SECURITY_AUDIT.md) for candidate fixes and remaining blockers.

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

### .NET runtime compatibility

One C# implementation targets .NET 6, 7, 8, 9, 10 and 11; each gets a Linux conformance job using the matching runtime. .NET 6–9 are explicitly legacy/EOL; .NET 10/11 are supported runtime targets. This is not a stable-port promotion. No Windows/macOS binaries or releases yet.

## Stable promotion work

- [x] First hardening batch and .NET 6–11 compatibility merged (#8, #9).
- [ ] Resource/response hardening for JavaScript, Rust, C# and targeted negative tests (next candidate PR).
- [ ] Apply equivalent limits/streaming and cleanup to remaining ports.
- [ ] Positive proxy/TLS tests; deadline/cancellation, truncated/early response and process cleanup tests.
- [ ] Dependency inventories, lockfiles, advisory review, supported-platform verification and recorded per-port promotion evidence.
- [ ] Mandatory triple-check of every port for memory/resource leaks, numeric underflow/overflow, injection and related edge cases; complete the three-pass evidence checklist in [SECURITY_AUDIT.md](SECURITY_AUDIT.md#mandatory-three-pass-edge-case-review) before stable promotion.
- [ ] Implement and verify the [diagnostic contract](specs/diagnostics.md) across all 30 ports: detect unexpected inputs, internal values, transport results and malformed output, report actionable redacted console diagnostics, and link users to the GitHub bug-report workflow. Do not promote a port until negative-output and diagnostic tests pass.

Do not remove experimental labels based on green smoke tests alone. Binary release work remains deferred.

Resource-hardening follow-up: #12 and #13 merged; Swift/Kotlin streaming #14 awaiting final CI; PowerShell async streaming is the next candidate. Keep remaining ports and promotion gates open until evidence exists.

The diagnostic and triple-check gates apply retroactively to every port, including original and previously merged implementations. See [per-port stability tracker](STABILITY_TRACKER.md); no grandfathering.

## Individual release-readiness work queues

See the [30 per-language checklists](docs/release-readiness/README.md) for feature, security, diagnostic and verification gates. Historical findings and tracker entries are retained; no stable promotion is implied.
