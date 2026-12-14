# Release-readiness audit (initial static pass, 2026-12-14)

**Current release status: V stable (owner-approved, scoped Ubuntu 24.04 x86_64); remaining 29 languages pending.** See [LANGUAGE_QUEUE.md](LANGUAGE_QUEUE.md) and [STABILITY_TRACKER.md](STABILITY_TRACKER.md).

Baseline: main cced1d70e3381d5afcca813af4f6dd39cb14849d, 30 implementations. PR #7 passed 32 Linux CI jobs; this does not establish production readiness. This review covers the source-level transport, option parsing, timing, resource and dependency patterns of all 30 ports, not exhaustive line-by-line verification, dynamic fuzzing or a CVE certification. The initial hardening changes are candidates until CI and the relevant regression tests pass.

## Threat model

A user or embedding service may supply malformed options or an untrusted endpoint; a remote HTTP server or proxy may return oversized, malformed, delayed or misleading responses. A local user may observe command arguments or environment. A speed test intentionally performs outbound traffic and may consume substantial bandwidth. Do not expose arbitrary endpoint/proxy options to untrusted web users without SSRF controls, egress policy, authentication and rate limits. Direct tests are not anonymity tools.

## Findings and disposition

| ID | Priority | Confirmed observation / risk | Candidate action or remaining gate |
|---|---|---|---|
| S01 | High | Go invalid proxy URL could fall back to direct traffic; parse error embedded raw credential-bearing URL. | Reject invalid/explicit empty proxy in SDK and CLI; redact errors. Verify HTTP, HTTPS and SOCKS routes positively. |
| S02 | High | Python SOCKS handler never installed its socket on HTTP connection; default urllib proxy handler can bypass explicit HTTP proxy using NO_PROXY. | Remove ineffective handler, reject SOCKS/HTTPS-to-proxy until implemented, direct by default, explicit HTTP handler ignores environment bypass. Positive CONNECT/auth tests pending. |
| S03 | High | Python resp.read() and Go discovery io.ReadAll unbounded; Swift dataTask and PowerShell default SendAsync buffer full response; Kotlin discovery ofString unbounded. | Go/Python bounded/streamed candidate fixes. Swift, PowerShell and Kotlin still require streaming and resource regression tests. |
| S04 | High | Go allocated upload per worker and Python generated payload per iteration. Rust clones Vec for each POST. Many buffered ports allow up to ~2 GiB per payload and 64 streams. | Share immutable payload in Go/Python, cap their upload at 256 MiB. Rust and other ports need aggregate resource budgets, limits and stress tests. |
| S05 | Medium | Go/Python counted failed status and permitted redirects; Go discovery fell back to 1.1.1.1 even for alternate endpoint; Python phase statistics used configured duration. | Candidate 2xx-only, no redirects, no fallback, actual phase time; Go median absolute deviation and overflow checks. |
| S06 | Medium | curl CLI defaults to URL globbing, allowing unintended expansion of bracket/brace expressions in supplied endpoints. Bash accepted explicit empty proxy. | Disable globbing in all 16 subprocess ports; reject empty Bash proxy. Confirm exact endpoint traffic. |
| S07 | Medium | Python 3.10 EOL (2026-10-01), Go 1.22 outside upstream supported releases, .NET 8 EOL (2026-11-10), Node 20 EOL (2026-03-24). | Move CI to Python 3.11/3.14, Go 1.27, C# .NET 10; require maintained Node 22+. Verify migration and docs. |
| S08 | Medium | Cargo lockfile absent from baseline; Julia Manifest ignored; Dependabot tracked Actions only; apt/runtime package versions vary. | Add dependency audits and update configuration, capture Rust resolved lockfile. Commit reviewed locks and record resolved runtime/OS dependency inventories before release. |
| S09 | Medium | Existing shared fixture validates happy path and one 503 test, but not redirect target, no-network invalid inputs, genuine proxy traffic, TLS failures, slow/truncated bodies, early successful POST acknowledgment or cancellation. | Add redirect and no-network validation checks now; expand negative fixture and SDK tests in follow-up. |
| S10 | Medium | Several curl proxy-capable CLIs pass credentials in child arguments; any CLI proxy argument is locally observable. | Redact diagnostic output; design secret-file/stdin/env configuration with documented local threat model. |
| S11 | Medium | Python socket inactivity timeout is not a hard overall deadline; Java trace InputStream read may outlive request timeout; Swift cancels then waits without bound; Bash wall clock; R phase entry wall clock. | Add slow-drip, stuck DNS, cancellation and clock-jump tests; make deadlines monotonic and join workers. |
| S12 | Medium | Upload success status alone does not prove full request payload received; HTTP peer may send early 2xx. Download partial/truncation behavior differs by transport. | Validate completed upload counts/response, add early-response and truncated-body fixtures. |
| S13 | Medium | CLI argument validation varies; signed/overflowing values, zero, NaN, huge durations, empty URLs and repeated options can diverge. | Extend common boundary tests and implement common safe ranges without silently changing published API defaults. |
| S14 | Medium | Discovery fields are untrusted remote text, some human output prints them without sanitizing terminal control codes. | Normalize length/character set; test malformed UTF-8 and ANSI/control characters; preserve valid JSON. |
| S15 | Medium | Temp files, subprocess and thread cleanup need abnormal termination coverage; D temp dir permissions depend on umask, V inert handles allocated, Bash may kill worker shell without killing curl descendant. | Test SIGINT/SIGTERM, child reaping, private permissions, cleanup under disk-full and spawn failure. |

## Port-by-port review register

All rows are pending release promotion. Common checks apply even where no separate defect was identified in this static pass.

| Port | Source | Main remaining review focus |
|---|---|---|
| Go | cfspeed_go/cfspeed.go, cmd/cfspeed/main.go | Candidate S01/S03/S04/S05 fixes, validate proxy/TLS, slow response and cancellation regressions, API compatibility. |
| Python | cfspeed_py/src/cfspeed/client.py, cli.py | Candidate S02–S05 fixes, authenticated CONNECT routing, truncated reads, hard deadline, optional SOCKS reimplementation. |
| JavaScript | cfspeed_js/index.js, cli.js | AbortSignal timer range, huge payload/sample counts, cancellation and environment proxy tests. |
| Rust | cfspeed_rs/src/lib.rs, main.rs | Per-request Vec clone, unchecked huge duration/allocations, worker panics, resolved dependencies. |
| C# | cfspeed_cs/SpeedClient.cs, Program.cs | .NET 10 migration, timer/payload bounds, cancellation cleanup, WebProxy routing. |
| Bash | cfspeed_sh/cfspeed.sh | S06, wall clock, subprocess cancellation, trace HTTP status, proxy secret argv, integer bounds. |
| C++ | cfspeed_cpp/main.cpp | Prefix-only proxy/base validation, unchecked libcurl option failures, size/timeout bounds, sanitizer tests. |
| Zig | cfspeed_zig/main.zig | S06, child reaping/output bounds, proxy credentials, compiler lifecycle; private exclusive payload file present. |
| PHP | cfspeed_php/cfspeed.php | curl_multi status/cleanup, shared payload copies, TLS and proxy routing, PHP/libcurl lifecycle. |
| Java | cfspeed_java/Main.java | Discovery InputStream read deadline; payload heap budget and executor cancellation. |
| PowerShell | cfspeed_ps/cfspeed.ps1 | Full response buffering up to 2 GiB, async cleanup, runtime/HTTP proxy capability. |
| Kotlin | cfspeed_kt/Main.kt | Discovery ofString unbounded, signed/overflow input, cancellation, heap limits. |
| Swift | cfspeed_swift/main.swift | URLSession dataTask buffering, cancel-then-unbounded semaphore wait, environment proxy routing. |
| Dart | cfspeed_dart/main.dart | Payload allocation, Future.timeout cleanup, direct/explicit proxy and TLS, per-request connection cost. |
| Ruby | cfspeed_rb/cfspeed.rb | Request-wide Timeout interruption, proxy auth behavior, payload bounds, thread cleanup. |
| C | cfspeed_c/main.c | libcurl setopt errors and proxy parsing, sanitizers, integer conversion and aggregate limits. |
| Nim | cfspeed_nim/main.nim | S06, process scheduler and private files, watchdog/kill/reap and curl 8.3+ runtime. |
| D | cfspeed_d/main.d | S06, thread and subprocess cleanup, private directory permissions, stdout bound. |
| Crystal | cfspeed_cr/main.cr | S06, fiber exceptions and subprocess startup, tempfile/disk budgets, cleanup. |
| Lua | cfspeed_lua/main.lua | S06, uv child/pipe error and close ordering, coroutine exceptions, output limits. |
| V | cfspeed_v/main.v | S06, inert process handles, reaping, compiler API changes and resource stress. |
| Odin | cfspeed_odin/main.odin | S06, process error vs timeout cleanup, private result files and allocator paths. |
| Free Pascal | cfspeed_pas/main.pas | S06, process status/kill cleanup, temp directory collision handling, integer limits. |
| OCaml | cfspeed_ml/main.ml | S06, thread spawn failure, timeout subprocess and private files, bounded reads. |
| Haskell | cfspeed_hs/Main.hs | S06, async exception cleanup, subprocess output and payload bounds, GHC/package consistency. |
| Elixir | cfspeed_ex/main.exs | S06, linked Task failure and cleanup, System.cmd output, BEAM/OTP/jiffy versions. |
| Erlang | cfspeed_erl/main.escript | S06, monitored workers and port mailbox cleanup, deadline and jiffy version. |
| Julia | cfspeed_jl/main.jl, Project.toml | S06, task cancellation and output caps, dependency lock and runtime support. |
| Perl | cfspeed_pl/main.pl | S06, fork/child cleanup, pipe output cap checked after read, worker result files. |
| R | cfspeed_r/main.R | S06, wall-clock phase entry, fork failure/cleanup, shell quoting and dependency versions. |

## Dependency and CVE evidence

Sources checked 2026-12-14:
- https://go.dev/doc/security/ and https://go.dev/doc/devel/release — supported Go releases, security fixes.
- https://devguide.python.org/versions/ and https://www.python.org/downloads/release/python-31022/ — Python lifecycle.
- https://dotnet.microsoft.com/en-us/platform/support/policy — .NET lifecycle.
- https://nodejs.org/en/about/eol — Node lifecycle.
- https://curl.se/docs/security.html and https://ubuntu.com/security/notices — upstream advisories and distribution backports. Do not classify by upstream version string alone.
- https://rustsec.org/ — Rust dependency advisories.
- https://curl.se/docs/manpage.html#-g — URL expansion.

The connected GitHub interface rejected Dependabot/code-scanning/secret-scanning alert endpoints, so their status is UNKNOWN, not clean. No cfspeed-specific CVE is established by this review. The new workflow runs govulncheck, cargo-audit and pip-audit; results pending. They do not cover all OS packages, runtime binaries, native libraries or Julia/R dependencies. Before release, collect per-port version inventories and SBOMs, scan resolved versions and distro package revisions, and review reachability. Do not suppress advisories without documented evidence. Audit tooling itself and CI dependencies are part of supply-chain review.

## Mandatory promotion checklist (per port)

- [ ] Confirm source findings fixed and regressions pass (including invalid input without network).
- [ ] Confirm proxy routing and no bypass with reachable origin, unavailable proxy, NO_PROXY, authenticated proxy where supported, and DNS behavior for SOCKS.
- [ ] Confirm TLS verification and opt-in bypass; no redirect or fallback to another origin.
- [ ] Validate 2xx, 3xx, 4xx, 5xx, truncation, early upload response, oversized discovery, slow headers/body, DNS failure, reset, deadline and cancellation.
- [ ] Verify bounded allocations/disk/process counts, no lingering workers/children or temp files after failures, and exact byte/MAD/elapsed math.
- [ ] Run language-native unit tests, shared fixtures, fuzzing or sanitizer checks appropriate to runtime.
- [ ] Record maintained runtime/dependencies, review advisory results and SBOM; close applicable high/critical findings.
- [ ] Review all raw CI logs, repeat flaky tests, and verify intended supported OSes before claiming those platforms.
- [ ] Document unsupported capabilities and stable API/CLI expectations. Promote a port only after evidence is recorded.

Do not claim stable status until the evidence exists. A supported capability matrix can honestly exclude unsupported protocols; stable does not mean every optional feature is implemented. No binary-release work until the release gate is satisfied.

## First hardening CI follow-up

PR #8 initial run: 31/32 application jobs passed. The Go fixture TestColoEndpointFailure attempted to write beyond its declared Content-Length, causing unexpected EOF under the corrected strict accounting. Fix the fixture to write its exact declared bytes and add a separate truncated-response rejection regression. Always serialize failed_streams even when zero. Go source scanner v1.1.4 panicked in x/tools v0.29.0 on Go 1.27.4 (unexpected expr: *ast.KeyValueExpr); update to the tagged v1.11.0 from https://go.googlesource.com/vuln/+/v1.11.0 while retaining source-mode scanning and failure enforcement. Rust and Python dependency checks passed the initial run; Python's editable distribution was skipped and this is not a full CVE clearance. New results pending.

Rust audit follow-up: initial cargo-audit scanned 152 crate dependencies and emitted RUSTSEC-2026-0543 (chrono 0.4.46 is unmaintained), not a CVE. Replace the direct chrono dependency with time 0.3 and preserve RFC3339 UTC timestamps. Treat unmaintained dependency warnings as errors going forward. The cargo-audit installation itself also emitted yanked-version warnings for its locked dependencies; these concern the scanner toolchain, not necessarily cfspeed's resolved dependency graph. Review updated scan and lockfile before promotion. https://rustsec.org/advisories/RUSTSEC-2026-0543.html

## .NET legacy compatibility exception

The owner explicitly requests .NET 6–11 compatibility even for EOL versions. Retain .NET 6–9 as legacy compatibility targets with vendor-support warnings visible, not a resolution of S07 for those runtimes. Recommend supported .NET 10 LTS and .NET 11 STS. All six require conformance tests; security-maintained classification is limited to supported, patched runtimes after the release gate. HTTPS-to-proxy transport is unavailable on .NET 6/7 and rejected before network access. No release binary work in this change.

## Go security scan follow-up (2026-12-14)

The upgraded govulncheck successfully ran and reported four symbol-level standard-library findings against the runner's cached Go 1.27.4: GO-2026-7052, GO-2026-7051, GO-2026-7049 and GO-2026-7038. All report Go 1.27.5 as the fixed release. Official release history: https://go.dev/doc/devel/release#go1.27.5 (2026-12-08). Pin both application and security workflows to the verified patched Go 1.27.5 toolchain, enable check-latest, and keep scanner failures blocking. Future security patches require updating both pins. Do not reuse artifacts built with the vulnerable toolchain for release. No advisory is ignored; rerun and review the scan before promotion.

.NET 6/7 compatibility follow-up: Ubuntu 22.04 used system jsonschema 3.2.0, which lacks Draft202012Validator. Install managed Python 3.14 and jsonschema >=4.18,<5 in every .NET job and assert validator availability before running the same conformance checks. No legacy runtime warning suppression.

## Second hardening batch: resource and response gates

PR #8 merged after 35/35 jobs passed; PR #9 merged after 40/40 jobs passed. Go 1.27.5 scan reported no vulnerabilities, Rust scanned 146 crates without an advisory, and Python dependency scan found none (editable distribution skipped). Known warnings remain: Zig action Node 20, cargo-audit's own yanked lock dependencies and explicitly accepted EOL .NET targets. These results do not clear all native dependencies or ports.

Next batch targets JavaScript, Rust and C# (including all six .NET targets): validate duration/timeout/sample/payload ceilings before networking; cap download body at requested size and upload/trace response at 64 KiB; discard oversized discovery rather than trusting a prefix; restrict discovery values to safe ASCII identifiers up to 64 characters. Rust uses shared immutable upload data via Arc and per-request readers rather than copying a full Vec per worker/request. Node measures elapsed before loaded-probe teardown and checks completed response/local write. C# loaded probe also handles IOException. Existing smoke tests retained; targeted resource gates test oversized/truncated downloads, oversized upload response, unsafe/oversized discovery and over-limit options without traffic. These are candidate changes until CI passes. Early successful upload acknowledgments remain unresolved: a local write completion does not prove peer consumption. Bounds are per run, not a whole-process memory guarantee.

Do not promote any port yet. Continue with proxy/TLS proof, deadline/cancellation and abnormal termination, remaining ports' resource bounds, lockfiles/runtime inventory and cross-platform verification. Legacy .NET compatibility is not a maintained-security claim.

## Go and Python SDK conformance follow-up (stacked on #12)

Go and Python now run the same resource gates as Node, Rust and C#. Go adds response caps and safe discovery identifiers, exposes shared CLI flags while preserving legacy durations, --size and defaults; Python filters discovery fields and checks cancellation after latency and before discovery. Go's old colo-failure fixture is corrected to respect the requested size. The shared test permits the existing Python unknown sentinel but still rejects all untrusted discovery values. All changes require CI verification. Not a stable promotion: proxy/TLS proof, early upload acknowledgement, strict Python network cancellation and remaining ports still require work.

## Swift and Kotlin bounded transport follow-up

Candidate changes: Swift replaces completion-handler full-body buffering with a serial URLSession data delegate and per-task bounded counters; only trace data is collected, response length is checked where known, and a timed-out worker cancels without an unbounded semaphore wait. Kotlin replaces unbounded trace ofString and unbounded response counting with a bounded Flow body subscriber and shared streaming path. Both enforce upload limits and safe discovery identifiers. Enable the same targeted resource fixture for these ports. These changes do not yet prove all cancellation/cleanup or proxy/TLS behavior. PowerShell buffering remains open and needs an independent async-streaming patch to preserve worker concurrency. Await CI before promotion.

## PowerShell asynchronous response streaming follow-up

Replace the original full-body SendAsync/ReadAsByteArrayAsync buffering path with an in-process compiled C# asynchronous helper using ResponseHeadersRead, bounded incremental reads, cancellation through body completion and deterministic disposal. Preserve the PowerShell worker-slot scheduler and loaded latency slot; no synchronous per-worker stream draining. Shared upload buffer is capped at 256 MiB. Reject oversized/truncated responses, sanitize discovery fields, validate proxy path/query/fragment and enable targeted resource gates. Add-Type uses the PowerShell runtime compiler and does not add a package dependency. Candidate until CI passes; throughput impact, process cancellation, early upload acknowledgement and proxy/TLS proof remain outstanding.

## Mandatory three-pass edge-case review

Owner requirement: triple-check all 30 implementations, including their SDKs, CLIs, helper processes and supported runtime/architecture combinations, before declaring stable. Record distinct evidence for each pass; three repetitions of the same smoke test are not sufficient.

- [ ] **Pass 1 — Source review:** inspect allocation and ownership, object/socket/descriptor/thread/process lifetimes, error and cancellation paths; integer and floating-point arithmetic, signed/unsigned conversions, truncation, wraparound, counter accumulation, size multiplication, timer conversion, zero/negative/NaN/infinity and architecture-dependent limits; every untrusted input crossing a command, URL, header, filesystem, JSON/log/terminal or other interpreter boundary. Include race conditions, use-after-free, double-free, out-of-bounds access, deadlocks and path traversal where applicable.
- [ ] **Pass 2 — Adversarial dynamic testing:** exercise boundary values around each limit, malformed and oversized inputs, repeated runs, high concurrency, disconnects, cancellation, timeout, partial I/O, failed allocation/spawn and abnormal termination. Measure resource retention after cleanup (heap/RSS, sockets, file descriptors, threads, child processes and temp files). Use appropriate language-native fuzzers, sanitizers, race detectors, leak detectors and static analysis; document unsupported tools and substitute evidence. Verify injection test strings stay data and cannot trigger unintended commands, requests, files or terminal effects.
- [ ] **Pass 3 — Independent verification:** re-review the corrected code and test assumptions separately from the initial implementation, rerun relevant regression/stress tests from a clean checkout, inspect raw CI logs and compare resource behavior. Record commit SHA, runtime/platform, tools, tests, results, unresolved findings and explicit limitations for each port. Reopen the gate when relevant code changes.

All confirmed high-risk issues must be fixed and regression-tested before promotion. A green CI badge alone is not proof of leak-free or injection-free behavior. Do not claim exhaustive absence of defects, and do not waive unresolved checks by changing status labels.

PowerShell #15 CI follow-up: the discovery regex source edit accidentally expanded JavaScript replacement-string special tokens, duplicating the script tail and producing a PowerShell ParserError before any network request. Rebuild the affected section literally, verify the single scheduler and cleanup block, and add an explicit PowerShell AST parse check in CI before the unchanged integration suite. This is an editing defect, not a verified transport failure. Revalidation required.

## C and C++ native resource hardening

Candidate fixes from source pass: overflow-safe callback multiplication and subtraction, per-response caps, checked worker/aggregate byte counters, upload allocation ceiling, full endpoint/proxy URL validation, strict C++ numeric parsing, safe discovery values and checked libcurl option/results. C++ callback exceptions are contained within the C ABI; C header-list cleanup covers all setup failures. Enable targeted resource fixtures for both release-mode and ASan/UBSan builds, with leak detection and fail-fast behavior. This is partial pass 1 and planned pass 2 evidence, not a completed triple-check. Thread sanitizers, stress testing, early-upload accounting, positive proxy/TLS paths and independent verification remain open. No promotion before evidence.

## Unexpected values, output and reportability gate

- [ ] Validate configuration, parsed transport data, counters, elapsed times, worker results, discovery values and serialized result invariants in every port, including non-finite, negative, overflowing, inconsistent and missing values.
- [ ] On fatal invalid results, return a controlled nonzero status, no success stdout, and bounded redacted stderr diagnostics with a stable code, phase and safe context; SDK callers receive a typed or structured error where practical. Preserve backward-compatible interfaces or document deliberate changes.
- [ ] Distinguish expected timeouts at the phase deadline and optional discovery failure from unexpected transport/worker failures; surface degraded results without inventing successful bytes. Do not reject merely unusual but internally consistent high/low speeds.
- [ ] Exercise malformed transport output, malformed/oversized metadata, invalid internal metrics, output serialization/I/O failures, mixed worker outcomes and diagnostic redaction. Test stdout/stderr separation and safe output in both JSON and human modes. Never weaken a test to hide an anomaly.
- [ ] Verify GitHub bug-report instructions and documented limitations; do not automatically upload telemetry. See [diagnostic contract](specs/diagnostics.md) and [bug report template](.github/ISSUE_TEMPLATE/bug_report.md).

Implementation remains pending per port. This gate supplements the mandatory three-pass edge-case review.

## Java/PHP resource and fatal diagnostic rollout

Candidate: Java bounded Flow response subscriber (also bounds trace completion by request deadline), PHP bounded libcurl callback and checked configuration, upload ceilings, safer proxy validation, discovery filtering, checked aggregate counters and final result invariants. Add stable redacted fatal codes/phase and output write checks. Shared opt-in diagnostic fixture checks invalid proxy credentials, oversized and truncated response failures, no success stdout, bounded ASCII stderr, stable codes and no endpoint/credential disclosure. Optional nonfatal warning diagnostics, synthetic internal metric faults, output I/O regression tests, broader cleanup tests and independent three-pass review remain open. No promotion until verified.

## Retroactive diagnostic rollout: Go, Python and JavaScript

Reopen previously hardened ports under the same diagnostic contract. Candidate changes add SDK final result validation, bounded safe CLI error codes and phases, response-limit classification and arithmetic guards where applicable, plus the shared fatal diagnostic test on all three ports. Java and PHP passed the new fatal fixture on #17 before its unrelated Haskell APT 403 failure. Other ports remain pending in STABILITY_TRACKER.md. Nonfatal warning diagnostics and output-I/O fault injection still open. At the time of this historical entry, no port had completed the mandatory three-pass review.

### #18 Node.js diagnostic compatibility fix

The Node 24 unit test rejected the code-only Error.message (E_TRANSPORT), which removed the historical descriptive zero-successful-bytes message. Preserve safe fixed SDK error messages separately from the structured code/phase. The CLI continues emitting only the redacted code and phase. Retain the original regression assertion and add explicit checks of both SDK fields and invalid-result invariants (NaN, infinity, negative metrics, invalid byte counts and worker counts). Await CI on Node 22 and 24; no existing test weakened.

## V stable disposition — 2026-12-15

Owner-approved V stable scope is Ubuntu 24.04 x86_64 using the pinned repaired V compiler, after both CI jobs and dependency checks passed at `a199e50`. See [V evidence](cfspeed_v/RELEASE_READINESS.md). Independent human review, leak detection, upstream GC repair and broader platform/build-chain clearance are not claimed. Other 29 ports remain pending; prior audit observations and historical batch results are retained.
