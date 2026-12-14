# Per-port stability evidence tracker

Retroactive owner requirement: all 30 ports must meet the same diagnostic contract and three-pass review, including all previously merged implementations. Candidate/previous test results are not stable approval. Every row remains blocked until all evidence is recorded.

| Port | Resource fixture | Fatal diagnostic fixture | Warning/output fault tests | Three-pass review | Stable |
|---|---|---|---|---|---|
| Go | Prior run passed | Candidate, CI pending | Pending | Pending | No |
| Python | Prior run passed | Candidate, CI pending | Pending | Pending | No |
| JavaScript | Prior run passed | Candidate, CI pending | Pending | Pending | No |
| Rust | Prior run passed | Pending | Pending | Pending | No |
| C# | Prior run passed | Pending | Pending | Pending | No |
| Bash | Pending | Pending | Pending | Pending | No |
| C++ | Prior run passed | Pending | Pending | Pending | No |
| Zig | Pending | Pending | Pending | Pending | No |
| PHP | Prior run passed | Prior #17 run passed | Pending | Pending | No |
| Java | Prior run passed | Prior #17 run passed | Pending | Pending | No |
| PowerShell | Prior run passed | Pending | Pending | Pending | No |
| Kotlin | Prior run passed | Pending | Pending | Pending | No |
| Swift | Prior run passed | Pending | Pending | Pending | No |
| Dart | Pending | Pending | Pending | Pending | No |
| Ruby | Pending | Pending | Pending | Pending | No |
| C | Prior run passed | Pending | Pending | Pending | No |
| Nim | Pending | Pending | Pending | Pending | No |
| D | Pending | Pending | Pending | Pending | No |
| Crystal | Pending | Pending | Pending | Pending | No |
| Lua | Pending | Pending | Pending | Pending | No |
| V | Both runners passed (214e7aa) | Both runners passed (214e7aa) | Discovery/output passed; partial-worker fixture pending | Dynamic + clean verification passed; final independent source review pending | No |
| Odin | Pending | Pending | Pending | Pending | No |
| Free Pascal | Pending | Pending | Pending | Pending | No |
| OCaml | Pending | Pending | Pending | Pending | No |
| Haskell | Pending | Pending | Pending | Pending | No |
| Elixir | Pending | Pending | Pending | Pending | No |
| Erlang | Pending | Pending | Pending | Pending | No |
| Julia | Pending | Pending | Pending | Pending | No |
| Perl | Pending | Pending | Pending | Pending | No |
| R | Pending | Pending | Pending | Pending | No |

Update only from actual source review and raw CI evidence, with commit, platform, tools, limitations and any unresolved findings. All existing smoke tests remain mandatory. Nonfatal warning diagnostics, internal anomaly injection, output I/O failure and redaction tests are separate gates. Legacy runtime compatibility does not imply vendor security maintenance.

Individual work queues: [all 30 release-readiness checklists](docs/release-readiness/README.md). Keep this summary evidence-based.
