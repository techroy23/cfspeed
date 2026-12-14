# Release readiness by language

**V is stable; all other 29 ports are pending.** Individual checklists are canonical work queues; historical batch plans and the stability tracker remain evidence/history. Optional roadmap features require implementation or explicit owner-approved deferral with documented capability limits; mandatory security gates cannot be waived by a green smoke test.

| Language | Release status | Checklist | CI |
|---|---|---|---|
| Go | Pending | [Checklist](../../cfspeed_go/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-go.yml) |
| Python | Pending | [Checklist](../../cfspeed_py/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-python.yml) |
| JavaScript | Pending | [Checklist](../../cfspeed_js/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-node.yml) |
| Rust | Pending | [Checklist](../../cfspeed_rs/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-rust.yml) |
| C# | Pending | [Checklist](../../cfspeed_cs/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-dotnet.yml) |
| Bash | Pending | [Checklist](../../cfspeed_sh/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-bash.yml) |
| C++ | Pending | [Checklist](../../cfspeed_cpp/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-cpp.yml) |
| Zig | Pending | [Checklist](../../cfspeed_zig/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-zig.yml) |
| PHP | Pending | [Checklist](../../cfspeed_php/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-php.yml) |
| Java | Pending | [Checklist](../../cfspeed_java/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-java.yml) |
| PowerShell | Pending | [Checklist](../../cfspeed_ps/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-powershell.yml) |
| Kotlin | Pending | [Checklist](../../cfspeed_kt/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-kotlin.yml) |
| Swift | Pending | [Checklist](../../cfspeed_swift/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-swift.yml) |
| Dart | Pending | [Checklist](../../cfspeed_dart/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-dart.yml) |
| Ruby | Pending | [Checklist](../../cfspeed_rb/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-ruby.yml) |
| C | Pending | [Checklist](../../cfspeed_c/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-c.yml) |
| Nim | Pending | [Checklist](../../cfspeed_nim/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-nim.yml) |
| D | Pending | [Checklist](../../cfspeed_d/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-d.yml) |
| Crystal | Pending | [Checklist](../../cfspeed_cr/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-crystal.yml) |
| Lua | Pending | [Checklist](../../cfspeed_lua/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-lua.yml) |
| V | **Stable** | [Checklist](../../cfspeed_v/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-v.yml) |
| Odin | Pending | [Checklist](../../cfspeed_odin/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-odin.yml) |
| Free Pascal | Pending | [Checklist](../../cfspeed_pas/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-pascal.yml) |
| OCaml | Pending | [Checklist](../../cfspeed_ml/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-ocaml.yml) |
| Haskell | Pending | [Checklist](../../cfspeed_hs/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-haskell.yml) |
| Elixir | Pending | [Checklist](../../cfspeed_ex/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-elixir.yml) |
| Erlang | Pending | [Checklist](../../cfspeed_erl/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-erlang.yml) |
| Julia | Pending | [Checklist](../../cfspeed_jl/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-julia.yml) |
| Perl | Pending | [Checklist](../../cfspeed_pl/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-perl.yml) |
| R | Pending | [Checklist](../../cfspeed_r/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-r.yml) |

See [security audit](../../SECURITY_AUDIT.md), [stability tracker](../../STABILITY_TRACKER.md), [roadmap](../../PROJECT.md) and [diagnostics](../../specs/diagnostics.md). Batch plans retain historical evidence and link to the current individual checklists.

## Feature parity policy

All ports must offer the same or functionally equivalent features with idiomatic APIs. Document capability gaps and evidence. Proxy protocols are optional where safe implementation is infeasible; document each unsupported capability and reject explicit unsupported proxy requests before networking, never fall back to direct access. Supported proxy routes must be verified. Other feature deferrals require owner approval; security gates remain mandatory.
