# Language development queue

Canonical hardest-to-easiest execution order for cfspeed release readiness. Ranking is an engineering estimate based on historical audit findings, transport ecosystem, concurrency, memory safety and runtime maturity, not measured effort or a ranking of language quality.

**Current marker: #1 V — CI verified; final release gates pending.**

| Rank | Language / readiness checklist | Difficulty | Main risk | Queue status |
|---:|---|---|---|---|
| 1 | [V](cfspeed_v/RELEASE_READINESS.md) | Very hard | Compiler/API churn and process lifecycle | CI verified; final review pending |
| 2 | [Odin](cfspeed_odin/RELEASE_READINESS.md) | Very hard | Allocator and process cleanup | Pending |
| 3 | [Zig](cfspeed_zig/RELEASE_READINESS.md) | Very hard | Compiler lifecycle, child reaping and bounds | Pending |
| 4 | [C](cfspeed_c/RELEASE_READINESS.md) | Very hard | Manual memory, libcurl and integer safety | Pending |
| 5 | [C++](cfspeed_cpp/RELEASE_READINESS.md) | Very hard | Native ownership, libcurl and sanitizer coverage | Pending |
| 6 | [R](cfspeed_r/RELEASE_READINESS.md) | Very hard | Fork cleanup, clocks and transport integration | Pending |
| 7 | [Free Pascal](cfspeed_pas/RELEASE_READINESS.md) | Hard | Process lifecycle and integer limits | Pending |
| 8 | [Haskell](cfspeed_hs/RELEASE_READINESS.md) | Hard | Async exceptions and subprocess bounds | Pending |
| 9 | [OCaml](cfspeed_ml/RELEASE_READINESS.md) | Hard | Thread and subprocess cleanup | Pending |
| 10 | [Erlang](cfspeed_erl/RELEASE_READINESS.md) | Hard | Port mailbox and monitored workers | Pending |
| 11 | [Lua](cfspeed_lua/RELEASE_READINESS.md) | Hard | Event loop and child pipe lifecycle | Pending |
| 12 | [Bash](cfspeed_sh/RELEASE_READINESS.md) | Hard | Shell subprocesses, clocks and secret handling | Pending |
| 13 | [D](cfspeed_d/RELEASE_READINESS.md) | Hard | Thread and subprocess resource safety | Pending |
| 14 | [Nim](cfspeed_nim/RELEASE_READINESS.md) | Hard | Process scheduler and watchdog | Pending |
| 15 | [Julia](cfspeed_jl/RELEASE_READINESS.md) | Hard | Task cancellation and dependency consistency | Pending |
| 16 | [Crystal](cfspeed_cr/RELEASE_READINESS.md) | Moderate–hard | Fiber and subprocess cleanup | Pending |
| 17 | [Perl](cfspeed_pl/RELEASE_READINESS.md) | Moderate–hard | Fork and pipe bounds | Pending |
| 18 | [PowerShell](cfspeed_ps/RELEASE_READINESS.md) | Moderate–hard | Async transport and runtime compatibility | Pending |
| 19 | [Swift](cfspeed_swift/RELEASE_READINESS.md) | Moderate–hard | URLSession cancellation and buffering | Pending |
| 20 | [Elixir](cfspeed_ex/RELEASE_READINESS.md) | Moderate | Task lifecycle and BEAM transport | Pending |
| 21 | [Rust](cfspeed_rs/RELEASE_READINESS.md) | Moderate | Allocation, deadlines and dependency review | Pending |
| 22 | [Dart](cfspeed_dart/RELEASE_READINESS.md) | Moderate | Future cancellation and connection overhead | Pending |
| 23 | [Ruby](cfspeed_rb/RELEASE_READINESS.md) | Moderate | Thread cleanup and proxy behavior | Pending |
| 24 | [Kotlin](cfspeed_kt/RELEASE_READINESS.md) | Moderate | Heap bounds and cancellation | Pending |
| 25 | [Java](cfspeed_java/RELEASE_READINESS.md) | Moderate | Stream deadlines and executor cleanup | Pending |
| 26 | [PHP](cfspeed_php/RELEASE_READINESS.md) | Moderate | curl_multi cleanup and TLS | Pending |
| 27 | [C#](cfspeed_cs/RELEASE_READINESS.md) | Easier | Mature HTTP stack; runtime and cancellation review | Pending |
| 28 | [JavaScript](cfspeed_js/RELEASE_READINESS.md) | Easier | AbortSignal bounds and proxy tests | Pending |
| 29 | [Python](cfspeed_py/RELEASE_READINESS.md) | Easier | Existing SDK; CONNECT and deadline regressions | Pending |
| 30 | [Go](cfspeed_go/RELEASE_READINESS.md) | Easier | Existing SDK; routing and cancellation regressions | Pending |

## Execution rules

1. Work in ascending rank order, one active language at a time. Start with V. Use one scoped branch/PR per language or sequential follow-up PRs for the same language when needed.
2. Read the port readiness checklist, shared specifications, security audit and current source before changing code. Historical findings require current verification.
3. Update the current marker and row status when starting, blocking or completing work. Record PR links, commit SHA and evidence in the port checklist. Pending means not yet processed in this queue, not absent source or tests.
4. Do not advance until mandatory gates are verified and the owner approves stable promotion. If blocked, document the blocker and remain on that language unless the owner explicitly approves a skip or reorder. No silent jumping.
5. Feature parity is required; documented infeasible proxy support is optional. Unsupported proxy requests must fail closed. Security gates are mandatory.
6. Do not publish binaries or packages without separate approval. Keep this queue current in each language PR.
