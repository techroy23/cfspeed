# V (stable CLI and SDK)

**Release status: Stable — owner-approved 2026-12-15.** Verified Ubuntu 24.04 x86_64, pinned V 0.5.3 c5e0272 with the documented GC repair, updated runtime packages; [final CI](https://github.com/techroy23/cfspeed/actions/runs/49339110401). Other platforms and leak certification are outside this claim. No published release binaries implied.

Linux, pinned V compiler, curl 8.3+ and GNU coreutils. Prepare the dedicated repaired compiler as described below before building with `v -prod -o cfspeed-v cfspeed_v/main.v`. Direct HTTP(S) only; explicit proxy options rejected, environment proxies bypassed intentionally. TLS verification remains enabled.

`--ipv4`, `--ipv6`, `--source-ip IP`, `--http-version 1.1|2`, `--adaptive`, `--data-cap SIZE`, `--json` are supported on the verified configuration. Adaptive mode starts at one worker and adjusts the worker limit every 500 ms using completed payload and failure feedback. Data cap reserves full requested transfer payloads before launch, including failed requests; leaves one upload payload available during download. It is a conservative payload budget, not a wire-byte cap (headers, discovery, probes, retransmissions and unexpected server bytes are excluded). Current size parser limits cap to 2 GiB minus one byte. JSON timing fields are median cumulative curl timings from request start in milliseconds; bufferbloat is nonnegative loaded-minus-idle median, zero if no loaded sample. Protocol is observed on idle probes; explicit requested protocol is checked on each successful request. Subprocess overhead included. SIGINT/SIGTERM cancellation uses cooperative cleanup; SDK callers use a shared synchronous measurement engine and may supply a nonblocking cancellation callback. Stable on the verified Ubuntu 24.04 x86_64 configuration only; no cross-platform claim.

## Capability limits

| Capability | Current status |
|---|---|
| IPv4 / IPv6 / source binding | Explicit selection; observed local and remote addresses checked |
| HTTP/1.1 / HTTP/2 | Explicit negotiation checked; HTTP/2 positive negotiation and downgrade rejection passed on both CI runners |
| HTTP / HTTPS proxy, SOCKS5, authentication, proxy DNS | Unsupported; all explicit proxy options fail before networking |
| TLS | curl default certificate and hostname verification; no insecure option |
| Cancellation | SIGINT/SIGTERM; forced termination cannot guarantee cleanup |
| Platform | Linux with GNU coreutils and compatible curl; other platforms unverified |

Run `python cfspeed_v/tests/test_config.py ./cfspeed-v` after building for offline regression coverage. Do not expose arbitrary base URLs to untrusted callers without an application-level destination allowlist.

Offline benchmark: `python cfspeed_v/benchmarks/benchmark.py ./cfspeed-v`. Results include subprocess and loopback fixture overhead, not internet capacity.

TLS trust, hostname rejection and trusted HTTPS regression: `python cfspeed_v/tests/test_tls.py ./cfspeed-v` (requires OpenSSL). The V CI runs the offline benchmark and TLS regression.

## Native V SDK (stable)

Import the local `cfspeed` module from a project with this `v.mod` as its module anchor. See [SDK example](examples/sdk_smoke.v). The SDK returns typed results or bounded errors without exiting the process or installing signal handlers. `measure_with_cancel(options, callback)` polls a nonblocking `fn () bool` callback; the caller owns synchronization. The CLI separately handles signals and stdout failures. The engine still uses curl and GNU coreutils, not a pure-V transport.

CI adds offline HTTP/2 negotiation (Go standard library fixture), native V tests, SDK integration, output I/O errors and 64-worker cancellation stress. Runtime SPDX inventory is generated from actual Linux binaries and package owners, not a complete CVE scan. Stable classification is owner-approved for the documented configuration.

The candidate CI job must pass before a separate clean-runner verification job repeats the full suite. Both passed at final code head `a199e50` ([CI evidence](https://github.com/techroy23/cfspeed/actions/runs/49339110401)), including both sanitizer variants without a vendor ignorelist and Ubuntu OSV scans of 24 resolved source packages with zero high/critical or unclassified findings. This is scoped evidence, not full supply-chain clearance; see the final approved scope below.

Upload uses curl file streaming rather than per-child buffered `--data-binary`. Success requires a complete client-side upload byte count and HTTP 2xx; this cannot prove that a malicious peer consumed or persisted all bytes without an application-level receipt. The early-ACK fixture tests a final response before the body is sent. `tests/test_adversarial.py` and `tests/test_sustained.py` exercise additional local fault and aggregate resource cases. Optional public benchmark: `python cfspeed_v/benchmarks/benchmark_live.py ./cfspeed-v --reference ./other-cli --allow-network`; never invoked by CI, both CLIs must support the same payload cap. Wire bytes can exceed the payload budget.

Linux resource preflight requires at least 32 available soft-limit file descriptors and executable curl and dd. A CI-only shared-library shim injects DNS delay, ENOSPC and spawn EAGAIN; it is never part of the deployed SDK or CLI. These are simulated syscall failures, not a full disk or physical DNS outage.

Ubuntu CI additionally queries Canonical's published OSV source-package advisories for the resolved runtime versions. A known vulnerable curl revision is a positive control. High/critical and unclassified findings require review; the report is included in dependency evidence even if the scan fails. This does not certify V compiler, build tooling or other platforms.

## Directory layout

- `main.v`: CLI entry point.
- `cfspeed/`: native SDK, shared engine and native V unit tests (kept beside the module to test private helpers).
- `tests/`: offline integration and adversarial tests; `tests/fixtures/` holds test-only native fault injection.
- `benchmarks/`: offline and explicitly opt-in live comparisons.
- `tools/`: dependency inventory and vulnerability audit scripts.
- `examples/`: SDK usage and integration smoke executable.

Private workspace creation uses `mkdtemp` directly; random upload setup uses a separately owned `posix_spawn` child with bounded polling, cancellation and exit/file validation. Sanitizer CI instruments the production build configuration.

Pinned V runtime repair: the default warning callback passed an incompatible integer width to Boehm GC. After verifying the compiler archive, CI applies `tools/repair_pinned_gc.py` to its dedicated V extraction and uses the correct native callback ABI. Run `python cfspeed_v/tools/repair_pinned_gc.py /path/to/dedicated/v/v` before reproducing the pinned build; do not patch a shared compiler installation. The vendor sanitizer ignorelist has been removed. Upstream's public custom warning callback API is not changed; the local default-callback repair passed both verification jobs. An upstream release fix remains outstanding.

Transfer workers use integer child PID ownership and bounded direct argv spawning, avoiding nullable V process handles. The sanitizer gate continues to instrument application code.

On Ubuntu 24.04, install current security updates before use. V CI refreshes known affected runtime packages before compilation and checks the fixed revisions, then independently scans resolved source-package versions. Curl statistics are captured through a dedicated private child stdout file; response bodies still go to bounded files or /dev/null.

Sanitizer CI uses two blocking variants: the normal production GC with ASan fake stacks disabled per Boehm upstream compatibility guidance, and a short GC-free ASan/UBSan test with stack-use-after-return enabled and no GC exception list. Both retain heap/other UB checks; neither establishes leak clearance. Normal production builds continue using the default V GC.

Live comparison can be explicitly requested with the V CI manual `live_benchmark` input, using the pinned previously green V baseline. Ordinary CI does not contact Cloudflare for benchmarking; the one-time PR #35 opt-in has completed and been removed. This is a V regression comparison, not cross-language performance certification. Both executions must obey their 64 MiB reserved payload cap.

The one authorized live benchmark completed in CI run 49337063584. Both versions respected their 64 MiB reservations, with zero failed workers. The candidate used almost the entire budget during download, so upload and download results are not a fair performance ranking; see readiness log. The manual opt-in remains available.
