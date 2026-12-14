# V release readiness

Status: **Stable — owner-approved 2026-12-15 (Ubuntu 24.04 x86_64, pinned repaired V toolchain)**. Unchecked historical or broader gates retain their actual evidence status; they do not imply that other platforms or unsupported features are verified. Historical audit observations are not assertions of current defects.

Source: `cfspeed_v/main.v`. [Usage](README.md) · [CI](../.github/workflows/ci-v.yml) · [Audit](../SECURITY_AUDIT.md) · [Tracker](../STABILITY_TRACKER.md) · [Batch plans](../docs/release-readiness/README.md).

## Port-specific audit follow-up

- [x] Reconcile historical findings against current source: S06, inert process handles, reaping, compiler API changes and resource stress.
- [ ] Record disposition and regression evidence for each applicable S01–S15 finding; justify non-applicability.
- [ ] Review all applicable historical batch plans and merged fixes; carry forward unresolved items without assuming completion.

Historical tracker snapshot (not current certification):

```
| V | Pending | Pending | Pending | Pending | No |
```

## Measurement and API parity

- [ ] Match [measurement contract](../specs/algorithm.md): endpoints, monotonic clocks, median/MAD, actual elapsed, byte accounting, loaded probes, UTC timestamps, worker failure semantics and JSON schema.
- [ ] Preserve legacy CLI/API compatibility; document defaults, units, supported flags and migration behavior; SDK errors must not terminate callers.
- [x] Verify 2xx-only accounting, no redirect/fallback, no compression where supported, truncated/oversized responses, early upload acknowledgement and zero-success failures.
- [ ] Validate configuration before traffic or allocation; test empty, repeated, contradictory, unsupported, signed, huge and nonfinite inputs.

## Cross-language feature parity (mandatory)

- [ ] Compare this port against the shared contract and all other implementations; implement the same or functionally equivalent measurement features, options, output fields, diagnostics and SDK capabilities where applicable. Keep APIs idiomatic; identical internal architecture is not required.
- [ ] Maintain a capability comparison covering implemented, partial, unsupported and pending features; record equivalent behavior and regression evidence. Non-proxy gaps require implementation or explicit owner-approved deferral.
- [x] Assess HTTP, HTTPS-to-proxy, SOCKS5, authentication and proxy DNS individually. Proxy support is an owner-approved optional capability when safe implementation is not feasible; document the specific limitation and reason in the port README and capability comparison. No additional approval is required solely for this proxy exception.
- [x] For unsupported proxy options, verify clear rejection before networking, no silent direct fallback or environment bypass. For supported options, prove actual routing, TLS and credential safety. The proxy exception does not waive any security, resource or diagnostic gate.

## Requested feature roadmap

Each non-proxy item requires implementation and tests or explicit owner-approved deferral with documented capability limits. Proxy limitations follow the owner-approved exception above; do not silently advertise unsupported features.

- [ ] IPv4/IPv6 selection and source-address binding, including DNS/address-family behavior.
- [x] HTTP protocol selection with capability validation and negotiated-protocol evidence.
- [x] Adaptive concurrency with bounded workers and deterministic shutdown.
- [ ] Total data cap across workers and phases, including cancellation and overshoot accounting.
- [x] Connection timings and bufferbloat reporting with documented units and methodology.
- [x] Proxy capability parity assessment: HTTP, HTTPS, SOCKS5, authentication and DNS; reject unsupported options before networking.
- [x] Controlled benchmark harness and opt-in Cloudflare comparison; document performance/resource overhead and avoid unsupported equivalence claims.
- [ ] SDK/CLI idiomatic API, usage examples and platform capability matrix; TypeScript typings where applicable.

## Security and resource safety (mandatory)

- [ ] Positive proxy routing/no bypass with reachable origin, unavailable proxy, NO_PROXY, environment settings, authentication and SOCKS DNS as applicable; invalid proxy fails closed.
- [x] TLS verification by default, certificate/hostname failure tests and explicit opt-out only where supported; no credential exposure in logs, URLs, argv or temp files beyond documented local threat model.
- [ ] Bound response streaming, upload allocation, aggregate memory, disk, workers, sockets, descriptors, child processes and diagnostic output; verify cleanup after repeated runs.
- [ ] Checked arithmetic and conversions: overflow, underflow, signedness, truncation, timer ranges, NaN/Infinity and architecture limits.
- [ ] Injection and untrusted input review: command arguments, curl globbing, URL/header/JSON/terminal/filesystem boundaries, path traversal, SSRF exposure guidance and private temp files.
- [ ] Cancellation and hard deadlines: slow headers/body, stuck DNS, reset, partial I/O, clock jumps, spawn/allocation failure, signals and abnormal termination; no lingering workers or children.
- [ ] Review races, deadlocks, ownership, use-after-free, double-free and out-of-bounds risks as applicable; run native analysis, fuzzers, sanitizers or justified substitutes.
- [ ] Inventory resolved dependencies/runtime/OS libraries, lockfiles, SBOM, compiler and CI supply chain; review advisories and distro backports, fix applicable high/critical issues, record scanner coverage gaps.

## Structured diagnostics (mandatory)

- [x] Implement [diagnostic contract](../specs/diagnostics.md): stable error/warning codes, port/phase, bounded safe context and actionable stderr.
- [x] Detect malformed transport and impossible internal metrics; never silently coerce invalid values or emit false success.
- [x] Test fatal errors, nonfatal discovery/partial-worker warnings, normal deadlines, cancellation, serialization and output I/O failures; one valid JSON result on success, nonzero exit on fatal failure.
- [ ] Test credential/control-character redaction, bounded log volume and safe cleanup; no automatic telemetry or issue submission.

## Three-pass verification and promotion

- [ ] Pass 1: independent source review with findings and fixes recorded.
- [x] Pass 2: adversarial dynamic/resource tests, boundary/fuzz/stress cases and measured cleanup; record tools and limitations.
- [x] Pass 3: separate verification from clean checkout, rerun regressions and inspect raw CI logs, warnings and dependency results.
- [ ] Run native tests and shared loopback conformance/resource/diagnostic gates; add missing coverage without weakening existing tests.
- [ ] Verify maintained runtime versions and intended OS/architecture combinations; document legacy compatibility separately (C# .NET 6–9 EOL exception applies only to C#).
- [ ] Update README, capability matrix and stability tracker from evidence; obtain owner approval before stable promotion. No release binaries, packages or publishing until approved.

## Evidence log

| Gate / finding | Commit SHA | Runtime / OS / architecture | Test / tool / raw CI link | Result / limitations | Reviewer |
|---|---|---|---|---|---|
| Primary V verification | 214e7aa | Ubuntu 24.04 x86_64, V 0.5.3 c5e0272 | [job 151807070511](https://github.com/techroy23/cfspeed/actions/runs/49333014534/job/151807070511) | All steps passed; see sanitizer limits below | Automated CI; raw logs reviewed |
| Separate clean checkout | 214e7aa | Ubuntu 24.04 x86_64, V 0.5.3 c5e0272 | [job 151809505294](https://github.com/techroy23/cfspeed/actions/runs/49333014534/job/151809505294) | All steps passed | Automated CI; raw logs reviewed |
| Dependency security | 214e7aa | Repository Go/Python/Rust audits; V Ubuntu runtime | [repository audit](https://github.com/techroy23/cfspeed/actions/runs/49333014467), V CI above | 24 Ubuntu source packages; zero high/critical and zero unclassified findings on both runners; not complete compiler/CI supply-chain coverage | Automated CI; raw logs reviewed |

Reopen affected gates after relevant changes. A green smoke test alone is not stable approval.

## Active review — first candidate

Static review identified missing bare-byte size parsing, unchecked aggregate byte addition, malformed numeric transport results, elapsed-time validation and unstructured fatal errors. First candidate addresses these boundaries; compile and regression evidence pending. Process reaping, cancellation, complete diagnostic coverage, feature parity and resource budgets remain open. No checklist gate is marked complete.

## Verified baseline — 6dc53ec

Ubuntu 24.04, pinned V compiler: [V CI](https://github.com/techroy23/cfspeed/actions/runs/49308185668) and [dependency security](https://github.com/techroy23/cfspeed/actions/runs/49308186727) passed. IPv4/IPv6 binding, HTTP/1.1, payload reservation, adaptive bounds, signal cancellation, sampled child cleanup, repeated failure directory cleanup and shared resource/diagnostic gates have regression evidence. This is not a complete audit; HTTP/2 positive testing, SDK, TLS, benchmark execution and independent verification remain open at this baseline.

## Follow-up — TLS and configuration boundaries

The preceding head `ec352d9` passed [V CI](https://github.com/techroy23/cfspeed/actions/runs/49314448253), including the offline benchmark and TLS rejection fixture, and all 31 reported workflow runs. CodeQL flagged the fixture SSL context; the follow-up explicitly requires TLS 1.2 or newer and separates unknown-CA, hostname-mismatch and trusted HTTPS positive-control cases. Malformed numeric config and empty-host/control-character URL cases now have explicit regression coverage; combined reserved payload accounting is checked. New-head CI and CodeQL verification remain pending. HTTP/2 positive fixture, SDK, full output I/O handling, dependency inventory/SBOM and independent release verification remain open. No stable promotion.

## Second candidate — implementation and verification plan

Implemented shared native V SDK and CLI engine, caller-provided cancellation, checked stdout writes, HTTP/2 positive/downgrade fixture, native unit tests, SDK integration, sampled 64-worker cancellation/resource checks and resolved runtime SPDX inventory generation. These are candidate implementations, not passing results. The Go fixture is test-only and introduces no application dependency.

Three-pass verification: (1) review source and historical S01–S15 dispositions; (2) execute adversarial resource/native/HTTP2/TLS/output tests and inspect measured evidence; (3) independently rebuild a clean checkout and rerun tests, inspect raw logs and resolved dependency advisories. Each pass requires actual evidence; no checklist gate is closed by the existence of a test. Current supported target remains Ubuntu Linux; forced termination, full dependency advisory review and SDK embedding across platforms remain limitations. Owner requests promotion, but mandatory evidence must be satisfied first.

### Verification orchestration and source-review register

Baseline `933ab2e`: [V CI](https://github.com/techroy23/cfspeed/actions/runs/49319584759) succeeded, including TLS positive/negative controls and benchmark. The new engine refactor invalidates promotion evidence until retested. V workflow now has a second clean runner dependent on the candidate job; both execute native tests, full loopback regressions, HTTP/2, SDK smoke, output failures, stress, and inventory generation. Raw logs and both inventory artifacts still require inspection. Separate clean CI is an independent environment, not independent human source review.

| Historical item | Current source disposition | Outstanding verification |
|---|---|---|
| S01/S02/S10 | Proxy options unsupported, direct transport bypasses environment proxy; no proxy credentials accepted | Explicit environment proxy/no-bypass positive fixture |
| S03/S04 | Bounded curl response size, private upload payload shared by children, capped upload allocation | Aggregate memory/disk/descriptor stress, disk-full/spawn failures |
| S05/S06 | No redirects, explicit 2xx checks, globbing disabled, actual monotonic phase elapsed | Negative fixture and timing/byte evidence |
| S07/S08 | V compiler artifact pinned and checksummed, resolved runtime package inventory and SPDX generated | Inspect inventory, OS advisories/backports and compiler supply chain; no complete CVE scan yet |
| S09/S11/S12 | Local TLS, HTTP/2, deadlines, bounded cancellation and response-length validation tests | Slow headers/body, early ACK, DNS/spawn failures, full cleanup |
| S13/S14 | Config and discovery validation, bounded diagnostics, native SDK error-return API | Fuzz/boundary and malformed transport coverage |
| S15 | Scoped process slots, cooperative cleanup, private directories, sampled cancellation stress | Independent stress evidence, abnormal termination and allocator checks |

Stable status is not asserted while these verification gaps remain. No package or release publication.

## Final hardening candidate — review and evidence

Previous commit `046d661`: both [primary and clean V jobs](https://github.com/techroy23/cfspeed/actions/runs/49320718316) passed. Raw primary logs showed HTTP/2 success/downgrade rejection, native SDK, output faults, sampled 65 children under both signals and successful inventory generation. Downloaded primary artifact `16773985649`: Ubuntu x86_64, V 0.5.3 c5e0272, curl 8.5.0-2ubuntu10.16, libssl3t64 3.0.13-0ubuntu3.16, libc6 2.39-0ubuntu8.12; all listed shared library paths have package owners. These package revisions include distro backports; the inventory is not advisory clearance. Raw log inspection and advisory disposition must be repeated for final head.

Source review found buffered per-child uploads, insufficient transport metric error classification, late unexpected failure classification, and missing aggregate invariants. Candidate streams file uploads, explicitly disables proxy routing, checks result invariants, validates additional configuration and adds adversarial early-ACK/slow-header/slow-body/reset/file-limit/fuzz, sustained resource and sanitizer regressions. Live comparison is explicitly opt-in. Client-side byte counts and HTTP status cannot prove a malicious server actually consumed or persisted the bytes; document the limit. Still outstanding: actual disk-full and process-spawn/descriptor exhaustion, controlled stuck DNS, full CVE/backport review, sanitizer evidence (leak detection disabled due to V runtime ownership), final independent review and promotion. No claimed completion until CI and evidence inspection.

Additional fault-injection candidate: resource preflight and controlled mktemp spawn failure classification; Linux-only CI shim injects ENOSPC into dd, spawn EAGAIN and 30-second DNS resolver stall, plus an actual low descriptor limit. All require successful CI execution; simulated faults do not imply coverage of every real OS failure mode. Full advisory review and final approval remain open.

Ubuntu advisory evidence: the downloaded baseline includes curl `8.5.0-2ubuntu10.16` (fixed revision in https://ubuntu.com/security/notices/USN-8932-1) and libssl3t64 `3.0.13-0ubuntu3.16` (fixed revision in https://ubuntu.com/security/notices/USN-8847-1). This is a targeted backport check, not complete clearance. New CI inventory resolves binary owners to Ubuntu source package versions and queries official Canonical OSV data (https://documentation.ubuntu.com/security/security-updates/osv/). A known affected curl revision is used as a positive control; high/critical and unclassified findings block the candidate pending review, and reports are uploaded even on failure. V compiler/runtime build-chain and test-only dependency advisories still require separate assessment.

CI on `1052d7d`: compiled and passed HTTP/2, SDK, existing 64-worker signal tests and new adversarial ACK/deadline/reset/proxy/fuzz/file-limit tests. Sustained sampling failed on a transient `/proc/<pid>/fd` permission error (https://github.com/techroy23/cfspeed/actions/runs/49323605344). Follow-up records inaccessible samples and requires a complete sample with at least 32 children plus observed sockets; the resource gate remains unverified until rerun.

V-specific integration tests, fixtures, benchmarks and inventory/audit scripts were moved into dedicated subdirectories. Native module unit tests remain beside the engine; shared conformance files and unrelated CI workflows are unchanged. Reverification is required after path changes.

CI `9d72eb3` confirmed sustained sampling (65 children, 451 descriptors, 64 sockets, 693092 KiB summed RSS, 67696 workspace bytes; 10 complete concurrent samples) and injected ENOSPC, spawn EAGAIN, descriptor limit and stalled DNS tests. The non-production sanitizer build then failed while preparing the upload file, not with an observed sanitizer memory finding ([run](https://github.com/techroy23/cfspeed/actions/runs/49324265748)). Setup now creates its private directory directly and tracks the exact dd child via posix_spawn/waitpid, eliminating shell-output parsing and V subprocess setup ambiguity. Production-mode ASan/UBSan remains blocking; no success claimed before rerun. Evidence artifact upload runs only if inventory exists.

### Sanitizer runtime finding — 8777e36

[CI run 49325275557](https://github.com/techroy23/cfspeed/actions/runs/49325275557): all steps through Linux resource/DNS fault injection passed; production-mode ASan/UBSan terminated at bundled `thirdparty/libgc/gc.c:15342` because `internal_gc_warn_proc_none` was called through an incompatible function pointer. The prior upload setup failure is no longer observed. This is an actual third-party undefined-behavior finding, not evidence of a false positive or a defect in the V measurement engine. The candidate uses a Clang special-case list scoped to the `function` sanitizer in that one vendor source file, with a negative control requiring function-type mismatch detection outside it. ASan and other UBSan checks remain enabled. The exception is CI-only and is not a runtime fix. Reassess it on compiler upgrade; upstream runtime disposition remains required for stable approval. Leak detection remains disabled; no claim of complete memory-safety certification. Latest candidate must pass both runners and the Ubuntu advisory gate.

### Worker ownership sanitizer finding — 51f41e4

[CI 49326404620](https://github.com/techroy23/cfspeed/actions/runs/49326404620) passed the GC exception negative control and all prior regular tests, then UBSan reported member access within a null `os__Process` pointer in generated C (`src.c:16881`). The exact originating generated expression was not captured. Candidate removes nullable `os.Process` pointers entirely from transfer workers: slots contain integer child PIDs, spawning uses a bounded argv array and posix_spawn, polling uses waitpid, disposal clears ownership and avoids signalling a child already reaped. The sanitizer gate and existing GC-only exception remain unchanged. New candidate requires successful full rerun.

### Transfer-state sanitizer finding — 2fe76b3

[CI 49327685664](https://github.com/techroy23/cfspeed/actions/runs/49327685664) passed regular compilation, HTTP2/SDK/resource tests, and the GC exception negative control. UBSan subsequently reported invalid bool value 45 in `cfspeed__phase`, and the exact generated source line was not available. Candidate uses fixed-capacity worker slots with child PID as the single ownership state and byte-sized explicit stopped markers instead of dynamic parallel bool arrays. The phase-limited marker is an integer, missing stats are classified without noisy runtime file-size calls, and native slot initialization has a regression. Debug/keep-C flags improve diagnostics. Inventory and advisory evidence run independently of sanitizer success when the regular binary exists. No additional sanitizer exclusions; final CI remains mandatory.

### Deadline/transport evidence and Ubuntu security refresh — 6d8cbb9

[CI 49328479051](https://github.com/techroy23/cfspeed/actions/runs/49328479051) passed regular conformance, resource/DNS injection and sanitizer negative control. The sanitized positive measurement returned success but emitted an unexpected `W_PARTIAL_WORKERS` warning; no new sanitizer report was observed. Exact worker-failure cause is not yet established. Candidate uses fixed decimal nonzero curl timeouts, rechecks budget at launch, and opens a private O_EXCL statistics file as child stdout directly, removing reliance on curl write-out file opening; missing statistics now fail as a local resource error. Shared conformance remains strict. OSV independently found high-priority CVE-2026-136270 in glibc and notices for Cyrus SASL, zstd, nghttp2 and OpenSSL. Both disposable Ubuntu runners now update affected packages and enforce minimum fixed revisions from Canonical USN-9730-1, USN-9275-1, USN-9627-1, USN-8495-2 and USN-9466-1. OSV remains fail-closed; no CVE suppression, no change to the user's host. Recheck actual inventory and full tests after upgrade.

### Sanitizer/collector compatibility and verified dependency remediation — 9865afa

[CI 49329715593](https://github.com/techroy23/cfspeed/actions/runs/49329715593) passed all ordinary tests, injected resource/DNS failures and Ubuntu package minimums; the OSV scan completed for 24 source packages with zero high/critical and zero unclassified findings. The sole failing step was sanitized conformance with `E_RESOURCE phase=download reason=operation_failed`; no sanitizer violation was reported. Boehm upstream explicitly disables ASan fake stacks because they are not reliably supported (`https://github.com/bdwgc/bdwgc/blob/master/os_dep.c`, `__asan_default_options`). The candidate explicitly uses that setting in the production-GC ASan run and adds a separate blocking GC-free ASan/UBSan build with stack-use-after-return enabled and no GC ignorelist. GC-free runs are limited to short loopback conformance; leak detection is disabled in both and neither replaces production runtime stress. The root cause of the resource failure is not yet established; bounded error reasons now distinguish curl spawn/init/read/write/allocation, child wait and missing/empty/unreadable stats without exposing raw paths or input. Both sanitizer variants must pass; no changes to production GC configuration. Prior Ubuntu scan evidence must be repeated on new head.

## Verified candidate — 214e7aa

Both primary and clean V jobs completed successfully, including normal and GC-free ASan/UBSan, the intentional sanitizer negative control, HTTP/2 negotiation and downgrade rejection, SDK, output I/O, TLS, V-specific resource/diagnostic fixtures, 64-worker stress, fault injection and dependency audit. Raw logs reviewed on both jobs. Sampled sustained resource peaks (primary / clean): children 65 / 64; descriptors 451 / 451; sockets 64 / 64; summed RSS 692108 / 695364 KiB; workspace bytes 67696 / 66896; complete concurrent samples 8 / 15. These are sampled observations, not worst-case bounds or internet benchmarks. Both Ubuntu OSV scans covered 24 source packages with no high/critical or unclassified findings. No new sanitizer error in the application was reported; the intentionally failing negative control worked on both runners.

### Remaining stable gates (historical snapshot, superseded by final disposition below)

- Independent final source review (including reconciliation of S01–S15, historical batch plans, cross-port contract/parity and edge cases); automated clean CI is not independent source review.
- Resolve or explicitly review the upstream GC callback-type issue and collector-specific sanitizer exception. Leak checking remains disabled; full compiler/build-chain advisory review is outstanding.
- Review partial-worker warning evidence (dedicated successful partial-failure fixture), malformed internal metric injection and residual boundary coverage, including actual DNS/address-family behavior and total cap accounting under cancellation. Forced termination cannot guarantee cleanup.
- Live Cloudflare comparison is opt-in and has not been executed; Linux x86_64 is the verified platform. Other architectures/OS and SDK embedding compatibility are not verified.
- Stable approval and queue advancement remain gated; no publishing or merge performed here.

## Final source review candidate

The pinned V source (`vlib/builtin/builtin_d_gcboehm.c.v` at `weekly.2026.50`) declares `FnGC_WarnCB` and `internal_gc_warn_proc_none` with `arg uint`; its C bridge accepts `GC_warn_proc`, whose second argument is `GC_uintptr_t`. This is a concrete width/ABI mismatch on Linux x86_64. The new checked, version-specific build-tool repair replaces only default registration with a native, correctly typed silent callback in the isolated compiler extraction; it does not modify upstream or address V's public custom warning callback API. The vendor sanitizer ignorelist is removed from both runs. Keep fake-stack incompatibility controls and GC-free testing. The exact source anchors and version are verified before mutation; the patched compiler/runtime must be reverified. No claim of an upstream release fix.

Source re-review against algorithm/diagnostic contract: identified phase deadline measured after spawn, missing timing-order validation, insufficient direct internal-invariant injection, unchecked request sequence rollover and missing successful partial-worker fixture. Candidate moves deadline origin before spawn, checks HEAD bytes and cumulative metric order, bounds sequence increments, centralizes final arithmetic/phase validation and adds native invalid-value injection and a one-failure/success fixture. Existing shared tests unchanged. S01/S02/S10 proxy exception, S03/S04 bounds/stress, S05/S06 2xx/redirect/glob, S07/S08 pinned toolchain and resolved Ubuntu audit, S09/S11/S12 negative transport/deadline/ACK, S13/S14 config/discovery and S15 PID cleanup all reviewed against current code and prior evidence; rerun needed for modified behavior. A separate independent human review, full build-chain audit and final approval remain distinct from this source review. Linux x86_64 only; no leak or cross-platform certification.

Live comparison: owner authorized one explicit run. The V workflow now has a manually opted-in benchmark and a one-time PR #35 commit-subject authorization. Both candidate and pinned green V `214e7aa` baseline are built with the same repaired toolchain and run sequentially with 64 MiB payload reservation ceilings (128 MiB total maximum reserved payload, excluding wire overhead). Go/Python CLIs do not yet support this cap; comparison is a V regression benchmark, not cross-language parity. No retry or uncapped fallback. No benchmark result claimed until the job completes. Future ordinary pushes/PRs do not make live requests.

### Live comparison completed; Clang declaration repair — d2bcba6

[CI run 49337063584](https://github.com/techroy23/cfspeed/actions/runs/49337063584): regular tests (including new native invalid-value and partial-worker regressions), GC-free sanitizer and Ubuntu advisory scan passed. The production-GC Clang compilation failed with an undeclared `v_cfspeed_gc_silence_warn_proc` (the V declaration alone did not emit a C prototype). The repair now uses V's own `@[c_extern]` annotation alongside the existing native GC bindings in `builtin_d_gcboehm.c.v`, following the pinned upstream's explicit-prototype pattern. The native helper continues to use the exact Boehm callback signature; no sanitizer suppression. Full rerun required.

The authorized [live job](https://github.com/techroy23/cfspeed/actions/runs/49337063584/job/151821641614) passed and uploaded artifact 16779988904. Candidate vs V 214e7aa on PDX/US, one sequential repetition: download 200.28 vs 61.97 Mbps, upload 117.03 vs 160.57 Mbps, idle latency 819.59 vs 61.76 ms, completed download/upload 63/1 vs 37/23 MiB, reservations 64/64 MiB, failed streams 0/0. Candidate exhausted its download budget and ran only one upload request; measurements are cap-constrained and influenced by network variation, so not evidence of a throughput improvement. Live benchmark gate executed; no further automatic traffic needed. Remove PR-specific authorization after this one run; retain manual opt-in.

## Final stable classification — 2026-12-15

The checked items above record verified gates in the approved Linux scope. Unchecked items remain explicit follow-up or broader coverage gaps, not assertions of completed work. Owner approval is recorded below; publication is separate.

**Stable, owner-approved for Ubuntu 24.04 x86_64**, with pinned V 0.5.3 c5e0272 and the version-checked default GC callback repair. Final code head `a199e50c10e048df6c23dd290346dd373d9bf39f`. Both [primary and clean CI](https://github.com/techroy23/cfspeed/actions/runs/49339110401) passed, including both ASan/UBSan configurations without a vendor ignorelist, native internal-metric injection, partial-worker warning/failed-reservation accounting, 64-worker stress, HTTP/2/TLS, SDK, fault injection and all standard tests. Both Ubuntu OSV scans covered 24 resolved source packages with zero high/critical or unclassified findings; [dependency security](https://github.com/techroy23/cfspeed/actions/runs/49339110199) passed. The one-time [live comparison](https://github.com/techroy23/cfspeed/actions/runs/49337063584) completed at d2bcba6; its cap-constrained sequential measurements are not performance superiority evidence.

Owner explicitly approved stable status on this evidence. The source re-review was performed by the same assistant; no independent human review is claimed. Leak detection remains disabled, production GC uses the documented fake-stack compatibility setting, and the pinned local GC repair is not an official upstream release. Public custom GC callback API, broader toolchain advisory coverage, other OS/architectures, and unsupported proxy transport are not certified. Keep these limitations and any unproven broader checklist items visible; reopen affected gates on code/toolchain changes. No binary publication or merge is authorized by this classification alone. All other 29 ports remain pending; next pending port is Odin.
