# Per-port stability evidence tracker

Retroactive owner requirement: all 30 ports must meet the same diagnostic contract and three-pass review, including all previously merged implementations. Candidate/previous test results are not stable approval. Current status: **V stable (owner-approved); all other 29 ports pending.** Historical test outcomes are retained and do not imply promotion.

| Port | Resource fixture | Fatal diagnostic fixture | Warning/output fault tests | Three-pass review | Stable |
|---|---|---|---|---|---|
| Go | Prior run passed | Candidate, CI pending | Pending | Pending | Pending |
| Python | Prior run passed | Candidate, CI pending | Pending | Pending | Pending |
| JavaScript | Prior run passed | Candidate, CI pending | Pending | Pending | Pending |
| Rust | Prior run passed | Pending | Pending | Pending | Pending |
| C# | Prior run passed | Pending | Pending | Pending | Pending |
| Bash | Pending | Pending | Pending | Pending | Pending |
| C++ | Prior run passed | Pending | Pending | Pending | Pending |
| Zig | Pending | Pending | Pending | Pending | Pending |
| PHP | Prior run passed | Prior #17 run passed | Pending | Pending | Pending |
| Java | Prior run passed | Prior #17 run passed | Pending | Pending | Pending |
| PowerShell | Prior run passed | Pending | Pending | Pending | Pending |
| Kotlin | Prior run passed | Pending | Pending | Pending | Pending |
| Swift | Prior run passed | Pending | Pending | Pending | Pending |
| Dart | Pending | Pending | Pending | Pending | Pending |
| Ruby | Pending | Pending | Pending | Pending | Pending |
| C | Prior run passed | Pending | Pending | Pending | Pending |
| Nim | Pending | Pending | Pending | Pending | Pending |
| D | Pending | Pending | Pending | Pending | Pending |
| Crystal | Pending | Pending | Pending | Pending | Pending |
| Lua | Pending | Pending | Pending | Pending | Pending |
| V | Both runners passed (a199e50) | Both runners passed (a199e50) | Partial-worker/discovery/output passed | Source re-review + dynamic + clean CI passed; independent human review not performed | **Stable** (Ubuntu 24.04 x86_64; owner-approved) |
| Odin | Pending | Pending | Pending | Pending | Pending |
| Free Pascal | Pending | Pending | Pending | Pending | Pending |
| OCaml | Pending | Pending | Pending | Pending | Pending |
| Haskell | Pending | Pending | Pending | Pending | Pending |
| Elixir | Pending | Pending | Pending | Pending | Pending |
| Erlang | Pending | Pending | Pending | Pending | Pending |
| Julia | Pending | Pending | Pending | Pending | Pending |
| Perl | Pending | Pending | Pending | Pending | Pending |
| R | Pending | Pending | Pending | Pending | Pending |

Update only from actual source review and raw CI evidence, with commit, platform, tools, limitations and any unresolved findings. All existing smoke tests remain mandatory. Nonfatal warning diagnostics, internal anomaly injection, output I/O failure and redaction tests are separate gates. Legacy runtime compatibility does not imply vendor security maintenance.

Individual work queues: [all 30 release-readiness checklists](docs/release-readiness/README.md). Keep this summary evidence-based.

V promotion evidence: [CI 49339110401](https://github.com/techroy23/cfspeed/actions/runs/49339110401), [dependency security 49339110199](https://github.com/techroy23/cfspeed/actions/runs/49339110199), [live comparison 49337063584](https://github.com/techroy23/cfspeed/actions/runs/49337063584). Owner approved stable classification on 2026-12-15; no publication authorized. See [V readiness](cfspeed_v/RELEASE_READINESS.md) for the scoped toolchain repair, sanitizer and platform limitations.
