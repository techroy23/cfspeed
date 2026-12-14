# Release readiness by language

All 30 ports remain gated. Individual checklists are canonical work queues; historical batch plans and the stability tracker remain evidence/history. Optional roadmap features require implementation or explicit owner-approved deferral with documented capability limits; mandatory security gates cannot be waived by a green smoke test.

| Language | Checklist | CI |
|---|---|---|
| Go | [Checklist](../../cfspeed_go/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-go.yml) |
| Python | [Checklist](../../cfspeed_py/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-python.yml) |
| JavaScript | [Checklist](../../cfspeed_js/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-node.yml) |
| Rust | [Checklist](../../cfspeed_rs/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-rust.yml) |
| C# | [Checklist](../../cfspeed_cs/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-dotnet.yml) |
| Bash | [Checklist](../../cfspeed_sh/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-bash.yml) |
| C++ | [Checklist](../../cfspeed_cpp/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-cpp.yml) |
| Zig | [Checklist](../../cfspeed_zig/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-zig.yml) |
| PHP | [Checklist](../../cfspeed_php/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-php.yml) |
| Java | [Checklist](../../cfspeed_java/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-java.yml) |
| PowerShell | [Checklist](../../cfspeed_ps/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-powershell.yml) |
| Kotlin | [Checklist](../../cfspeed_kt/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-kotlin.yml) |
| Swift | [Checklist](../../cfspeed_swift/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-swift.yml) |
| Dart | [Checklist](../../cfspeed_dart/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-dart.yml) |
| Ruby | [Checklist](../../cfspeed_rb/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-ruby.yml) |
| C | [Checklist](../../cfspeed_c/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-c.yml) |
| Nim | [Checklist](../../cfspeed_nim/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-nim.yml) |
| D | [Checklist](../../cfspeed_d/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-d.yml) |
| Crystal | [Checklist](../../cfspeed_cr/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-crystal.yml) |
| Lua | [Checklist](../../cfspeed_lua/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-lua.yml) |
| V | [Checklist](../../cfspeed_v/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-v.yml) |
| Odin | [Checklist](../../cfspeed_odin/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-odin.yml) |
| Free Pascal | [Checklist](../../cfspeed_pas/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-pascal.yml) |
| OCaml | [Checklist](../../cfspeed_ml/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-ocaml.yml) |
| Haskell | [Checklist](../../cfspeed_hs/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-haskell.yml) |
| Elixir | [Checklist](../../cfspeed_ex/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-elixir.yml) |
| Erlang | [Checklist](../../cfspeed_erl/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-erlang.yml) |
| Julia | [Checklist](../../cfspeed_jl/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-julia.yml) |
| Perl | [Checklist](../../cfspeed_pl/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-perl.yml) |
| R | [Checklist](../../cfspeed_r/RELEASE_READINESS.md) | [Workflow](../../.github/workflows/ci-r.yml) |

See [security audit](../../SECURITY_AUDIT.md), [stability tracker](../../STABILITY_TRACKER.md), [roadmap](../../PROJECT.md) and [diagnostics](../../specs/diagnostics.md). Existing batch documents remain unchanged.

## Feature parity policy

All ports must offer the same or functionally equivalent features with idiomatic APIs. Document capability gaps and evidence. Proxy protocols are optional where safe implementation is infeasible; document each unsupported capability and reject explicit unsupported proxy requests before networking, never fall back to direct access. Supported proxy routes must be verified. Other feature deferrals require owner approval; security gates remain mandatory.
