# cfspeed

[GitHub Actions CI](https://github.com/techroy23/cfspeed/actions)
[![MIT license](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A Cloudflare-based network speed test with **30 independent language implementations**. Choose a CLI or library that fits your environment; you do not need to install every language.

Measure download and upload throughput, idle latency, jitter, latency under load, and Cloudflare edge information using `speed.cloudflare.com`. Results can be printed for humans or returned as JSON for automation.

> **Release status: 1/30 stable — V; 29/30 pending.** V is owner-approved stable on Ubuntu 24.04 x86_64 with the verified pinned toolchain and documented limitations. All other implementations are pending release-readiness review. See the [per-language readiness checklists](docs/release-readiness/README.md).

## Quick start

Clone once:

```bash
git clone https://github.com/techroy23/cfspeed.git
cd cfspeed
```

Pick **one** of the commands below. Install its required runtime/compiler first. The examples assume a Linux shell and run from the repository root unless a subshell changes directory. The per-language guides cover additional requirements, options, SDK usage where available and limitations.

| Language | Release status | Requirements | Run a test from source |
|---|---|---|---|
| [Go](cfspeed_go/README.md) | Pending | Go 1.26+ (supported toolchain) | `(cd cfspeed_go && go run ./cmd/cfspeed --duration 5s --json)` |
| [Python](cfspeed_py/README.md) | Pending | Python 3.11+ | `python -m pip install -e ./cfspeed_py`, then `cfspeed --duration 5 --json` |
| [JavaScript](cfspeed_js/README.md) | Pending | Node.js 22+ | `node cfspeed_js/cli.js --duration 5 --json` |
| [Rust](cfspeed_rs/README.md) | Pending | Stable Rust + Cargo | `cargo run --release --manifest-path cfspeed_rs/Cargo.toml -- --duration 5 --json` |
| [C#](cfspeed_cs/README.md) | Pending |  .NET 6–11 (10/11 recommended) | `dotnet run --project cfspeed_cs -f net10.0 -p:TargetFrameworks=net10.0 -- --duration 5 --json` |
| [Bash](cfspeed_sh/README.md) | Pending | Bash 4+, curl, jq, GNU coreutils, awk | `bash cfspeed_sh/cfspeed.sh --duration 5 --json` |
| [C++](cfspeed_cpp/README.md) | Pending | C++20 compiler, libcurl, nlohmann/json | [Build instructions](#compiled-ports) |
| [Zig](cfspeed_zig/README.md) | Pending | Zig 0.14.1, curl, GNU date | [Build instructions](#compiled-ports) |
| [PHP](cfspeed_php/README.md) | Pending | PHP 8.1+ with curl extension | `php cfspeed_php/cfspeed.php --duration 5 --json` |
| [Java](cfspeed_java/README.md) | Pending | JDK 21 | [Build instructions](#compiled-ports) |
| [PowerShell](cfspeed_ps/README.md) | Pending | PowerShell 7.4+ | `pwsh -NoProfile -File cfspeed_ps/cfspeed.ps1 --duration 5 --json` |
| [Kotlin](cfspeed_kt/README.md) | Pending | Kotlin 2.x + JDK 21 | [Build instructions](#compiled-ports) |
| [Swift](cfspeed_swift/README.md) | Pending | Swift 6 compiler | [Build instructions](#compiled-ports) |
| [Dart](cfspeed_dart/README.md) | Pending | Dart 3.x SDK | `dart run cfspeed_dart/main.dart --duration 5 --json` |
| [Ruby](cfspeed_rb/README.md) | Pending | Ruby 3.2+ | `ruby cfspeed_rb/cfspeed.rb --duration 5 --json` |
| [C](cfspeed_c/README.md) | Pending | C11, pthreads, libcurl | [Build instructions](#compiled-ports) |
| [Nim](cfspeed_nim/README.md) | Pending | Nim 1.6+ with ORC, curl 8.3+ | [Build instructions](#compiled-ports) |
| [D](cfspeed_d/README.md) | Pending | LDC, curl | [Build instructions](#compiled-ports) |
| [Crystal](cfspeed_cr/README.md) | Pending | Crystal 1.x, curl | [Build instructions](#compiled-ports) |
| [Lua](cfspeed_lua/README.md) | Pending | Lua 5.4, luv, lua-cjson, curl | `lua5.4 cfspeed_lua/main.lua --duration 5 --json` |
| [V](cfspeed_v/README.md) | **Stable** | V compiler, curl 8.3+ | [Build instructions](#compiled-ports) |
| [Odin](cfspeed_odin/README.md) | Pending | Odin compiler, curl 8.3+ | [Build instructions](#compiled-ports) |
| [Free Pascal](cfspeed_pas/README.md) | Pending | FPC 3.2+, FCL, curl 8.3+ | [Build instructions](#compiled-ports) |
| [OCaml](cfspeed_ml/README.md) | Pending | OCaml, findlib, yojson, mtime, curl | [Build instructions](#compiled-ports) |
| [Haskell](cfspeed_hs/README.md) | Pending | GHC, aeson, curl | [Build instructions](#compiled-ports) |
| [Elixir](cfspeed_ex/README.md) | Pending | Elixir, Erlang/OTP, jiffy, curl | `elixir cfspeed_ex/main.exs --duration 5 --json` |
| [Erlang](cfspeed_erl/README.md) | Pending | Erlang/OTP, jiffy, curl | `escript cfspeed_erl/main.escript --duration 5 --json` |
| [Julia](cfspeed_jl/README.md) | Pending | Julia 1.10+, JSON, curl | `julia --project=cfspeed_jl cfspeed_jl/main.jl --duration 5 --json` (instantiate first) |
| [Perl](cfspeed_pl/README.md) | Pending | Perl 5, curl | `perl cfspeed_pl/main.pl --duration 5 --json` |
| [R](cfspeed_r/README.md) | Pending | R 4.x, jsonlite, curl | `Rscript --vanilla cfspeed_r/main.R --duration 5 --json` |

For Python, use a virtual environment if your OS restricts system-wide pip installs. For example: `python -m venv .venv`, then `source .venv/bin/activate`.

### Compiled ports

Build only the language you want. On Debian/Ubuntu, install `g++ libcurl4-openssl-dev nlohmann-json3-dev` for C++.

```bash
mkdir -p dist

# C++
g++ -std=c++20 -O2 -pthread cfspeed_cpp/main.cpp -lcurl -o dist/cfspeed-cpp
./dist/cfspeed-cpp --duration 5 --json

# Zig
zig build-exe cfspeed_zig/main.zig -O ReleaseFast -femit-bin=dist/cfspeed-zig
./dist/cfspeed-zig --duration 5 --json

# Java
mkdir -p dist/java
javac -d dist/java cfspeed_java/Main.java
java -cp dist/java Main --duration 5 --json

# Kotlin
kotlinc cfspeed_kt/Main.kt -include-runtime -d dist/cfspeed-kotlin.jar
java -jar dist/cfspeed-kotlin.jar --duration 5 --json

# Swift
swiftc -swift-version 5 -O cfspeed_swift/main.swift -o dist/cfspeed-swift
./dist/cfspeed-swift --duration 5 --json

# C
cc -std=c11 -O2 -pthread cfspeed_c/main.c -lcurl -lm -o dist/cfspeed-c
./dist/cfspeed-c --duration 5 --json

# Nim
nim c --mm:orc -d:release -o:dist/cfspeed-nim cfspeed_nim/main.nim
./dist/cfspeed-nim --duration 5 --json

# D
ldc2 -O -release cfspeed_d/main.d -of=dist/cfspeed-d
./dist/cfspeed-d --duration 5 --json

# Crystal
crystal build --release cfspeed_cr/main.cr -o dist/cfspeed-cr
./dist/cfspeed-cr --duration 5 --json

# V — first prepare the verified dedicated V toolchain per cfspeed_v/README.md
v -prod -o dist/cfspeed-v cfspeed_v/main.v
./dist/cfspeed-v --duration 5 --json

# Odin
odin build cfspeed_odin -o:speed -out:dist/cfspeed-odin
./dist/cfspeed-odin --duration 5 --json

# Free Pascal
fpc -O2 -FE./dist -ocfspeed-pascal cfspeed_pas/main.pas
./dist/cfspeed-pascal --duration 5 --json

# OCaml
ocamlfind ocamlopt -thread -linkpkg -package unix,threads,yojson,mtime.clock.os cfspeed_ml/main.ml -o dist/cfspeed-ocaml
./dist/cfspeed-ocaml --duration 5 --json

# Haskell
ghc -threaded -O2 -package aeson cfspeed_hs/Main.hs -o dist/cfspeed-haskell
./dist/cfspeed-haskell --duration 5 --json

# Dart (optional standalone executable)
dart compile exe cfspeed_dart/main.dart -o dist/cfspeed-dart
./dist/cfspeed-dart --duration 5 --json
```

### Package installation

Package installation is currently available for Go and Python:

```bash
# Go CLI (requires Go toolchain)
go install github.com/techroy23/cfspeed/cfspeed_go/cmd/cfspeed@latest

# Python CLI/library (prefer a virtual environment)
python -m pip install cfspeed
```

Both install a command named `cfspeed`; choose one or use separate environments to avoid PATH conflicts. Published package versions may lag behind this repository. Other implementations are currently distributed as source, not published registry packages. See [Go SDK usage](cfspeed_go/README.md) and [Python API usage](cfspeed_py/README.md).

## Common options

These are long-form CLI options, not a promise that all shortcuts or APIs are identical. Append `--json` to get structured output; omit it for human-readable results.

| Option | Go CLI | Other CLIs |
|---|---|---|
| Parallel workers | `--parallel 4` | `--parallel 4` |
| Duration per transfer phase | `--duration 10s` | `--duration 10` |
| Download/upload payload | `--size 10MB` (both) | `--download-size 10MiB --upload-size 10MiB` |
| Idle latency probes | `--latency-samples 5` | `--latency-samples 20` |
| Request timeout | `--timeout 30s` | `--http-timeout 30` |
| JSON output | `--json` | `--json` |
| Alternate endpoint | SDK: `WithBaseURL` | `--base-url URL` |
| Proxy / TLS opt-out | See transport notes | See individual port guides |

The values above are defaults except for the explicitly configured endpoint and output format. Go accepts duration suffixes such as `5s` or numeric seconds, as do the shared CLI tests (other CLIs use numeric seconds). Go also accepts separate `--download-size`, `--upload-size`, `--base-url` and `--http-timeout` options; legacy flags and defaults remain. Decimal MB and binary MiB are different sizes. Python also exposes a legacy `--timeout` option whose actual scope differs from an overall deadline.

**Example: a shorter test using Node.js**

```bash
node cfspeed_js/cli.js --parallel 2 --duration 3 --download-size 1MiB --upload-size 1MiB --json
```

A speed test repeatedly transfers payloads throughout both phases; payload size is not a total bandwidth cap. Higher concurrency and longer durations can consume substantial data. Run only on networks you are authorized to test.

## Understanding results

Illustrative output, not a measured benchmark:

```json
{
  "download_mbps": 100.0,
  "upload_mbps": 50.0,
  "latency_ms": 12.0,
  "jitter_ms": 1.0,
  "loaded_latency_ms": 20.0,
  "upload_loaded_latency_ms": 25.0,
  "colo": "MNL",
  "server": "PH",
  "timestamp": "2026-07-28T14:51:46Z",
  "download_bytes": 125000000,
  "upload_bytes": 62500000,
  "parallel_streams": 4,
  "failed_streams": 0
}
```

| Field | Meaning |
|---|---|
| `download_mbps`, `upload_mbps` | Application throughput in decimal megabits per second |
| `latency_ms`, `jitter_ms` | Idle HTTP latency and its variation, in milliseconds |
| `loaded_latency_ms`, `upload_loaded_latency_ms` | HTTP latency under download and upload load |
| `colo`, `server` | Cloudflare edge code and location/country information, where available |
| `download_bytes`, `upload_bytes` | Counted transfer bytes; see each port's accounting rules |
| `parallel_streams`, `failed_streams` | Worker count and failure count; legacy failure semantics differ |
| `timestamp` | UTC test timestamp |

Higher loaded latency than idle latency can indicate queuing under load. Throughput is not necessarily your NIC's line rate, and results depend on transport, CPU, routing, endpoint limits and test settings.

The [JSON schema](specs/result.schema.json) defines the required and optional fields. The [measurement contract](specs/algorithm.md) describes target algorithms, HTTP endpoints, timing and byte accounting; it is not a claim of complete parity.

## Proxy and transport support

Feature parity is the goal across all languages. Proxy protocols are optional where safe implementation is infeasible; unsupported options must be documented and rejected without direct fallback.

Do not assume that supplying a proxy URL guarantees traffic traverses it. The following table describes implementation intent, **not verified proxy integration**.

| Ports | Configured transport capability |
|---|---|
| Go | HTTP(S)/SOCKS5 configuration; invalid or empty explicit proxies rejected |
| Python | Explicit HTTP proxy only; SOCKS5/HTTPS-to-proxy rejected; no implicit environment proxy |
| Rust, Bash, C, C++, Zig, PHP | HTTP(S)/SOCKS5 via their HTTP libraries or curl |
| C# | Unauthenticated HTTP/SOCKS5; HTTPS proxy transport on .NET 8+ |
| PowerShell | Unauthenticated HTTP(S)/SOCKS5 configuration |
| Java, Kotlin, Dart, Ruby | Unauthenticated HTTP proxy configuration |
| Node.js, Swift, Nim, D, Crystal, Lua, V, Odin, Free Pascal, OCaml, Haskell, Elixir, Erlang, Julia, Perl, R | Explicit proxy options unsupported/rejected |

TLS verification is enabled by default. Do not disable it unless intentionally testing a trusted local endpoint. Some ports do not offer TLS bypass. Check the relevant guide and [known issues](PROJECT.md) before using proxies, especially where direct traffic would be unacceptable. Do not include credentials in shared command lines or logs.

## Testing and builds

[GitHub Actions](https://github.com/techroy23/cfspeed/actions) runs the language-specific tests and local CLI conformance checks. The expanded workflow defines 37 jobs across 30 languages, including six .NET targets and multiple Python and Node.js versions. CI is Linux-based; Windows/macOS coverage is pending. .NET 6–9 are legacy compatibility targets, not vendor-maintained or security-supported runtimes. Prefer .NET 10 or 11.

- Language-native unit tests where available, including Go, Python, Node.js and Rust.
- Shared loopback fixture for language CLIs: successful transfer, JSON shape, byte accounting, HTTP errors, invalid proxy and unexpected exception checks.
- Build artifacts for selected compiled ports and Python distributions. Download them from successful workflow runs; artifacts are not public registry releases.
- Weekly Dependabot checks for GitHub Actions, Rust and Python dependency updates. Separate vulnerability checks run in the security workflow.

Run tests locally from the root:

```bash
(cd cfspeed_go && go test -short -race -count=1 ./...)
python -m pip install -e ./cfspeed_py pytest jsonschema
python -m pytest cfspeed_py/tests -q
(cd cfspeed_js && npm test)
cargo test --manifest-path cfspeed_rs/Cargo.toml

# Example shared test; uses a loopback HTTP server, not Cloudflare
python tests/conformance/cli_test.py -- node cfspeed_js/cli.js
```

Additional CLI test commands are in [per-language workflows](.github/workflows/). Automated tests are intended to avoid real speed-test traffic. Passing smoke tests does not establish production readiness, valid proxy routing, cross-platform compatibility or benchmark equivalence.

## FAQ

**Do I need a Cloudflare account?** No account is required for the public speed test endpoints.

**Can I use this behind NAT or CGNAT?** Generally yes; outbound HTTP(S) is sufficient, subject to network policy.

**Which implementation should I use?** Choose V for the currently stable, verified Linux implementation; other runtimes remain pending. All 30 ports are subject to the same release-readiness policy. Consult the per-language guide for supported capabilities. No cross-language performance winner has been established.

**Does it collect my IP address?** Requests go to the configured speed-test endpoint, whose operator can see your source IP. The project does not claim anonymity.

## Language support and roadmap

All 30 language implementations have source; V is stable and the remaining 29 are pending. See the [language inventory](PROJECT.md#language-inventory) for verification status. Cross-platform builds, proxy parity and binary releases are separate milestones.

## Reporting bugs or unusual results

If a measurement looks wrong or the program fails, please [open a GitHub issue](https://github.com/techroy23/cfspeed/issues/new?template=bug_report.md). Include the language/port, version or commit, OS/architecture, runtime version, redacted command, expected and actual behavior, exit status, and console diagnostics. If possible, attach the redacted JSON result and reproducible steps. Never share proxy credentials, tokens, private endpoints, IP addresses or other sensitive information. For suspected security vulnerabilities, use [SECURITY.md](SECURITY.md) instead of a public issue.

The [shared diagnostic contract](specs/diagnostics.md) is a release-readiness requirement verified for V and being rolled out to the remaining ports. Diagnostics are local; no automatic bug-report uploads are planned.

## Project documentation

- [Project roadmap and known gaps](PROJECT.md)
- [Release-readiness security audit](SECURITY_AUDIT.md)
- [Security policy](SECURITY.md)
- [Measurement specification](specs/algorithm.md)
- [JSON result schema](specs/result.schema.json)
- [Contributor / AI guide](AI.md)
- [GitHub Actions workflows](.github/workflows/)

Each language directory contains its own usage, transport notes and release-readiness checklist. Contributions should preserve independent implementations and test against the shared contract.

## License

[MIT](LICENSE) — © 2026 techroy23.

See the [per-language release-readiness checklists](docs/release-readiness/README.md) for pending features and security verification.
