# cfspeed measurement contract (v1, target)

This is the target for independent implementations, not a claim that every existing port already conforms. Preserve published APIs while fixing measurement differences. The [roadmap](../PROJECT.md) records gaps.

## Defaults and options

- Endpoint: https://speed.cloudflare.com; local HTTP(S) override for testing.
- Parallel workers: 4, clamped to 1–64. Positive finite phase duration: 10 seconds. Positive finite request timeout: 30 seconds. Idle samples: 20.
- Download and upload payload: 10 MiB (10,485,760 bytes) per request. Accept positive integer byte counts. Size suffixes B, KB, MB, GB (decimal) and KiB, MiB, GiB (binary).
- TLS verification enabled; explicit opt-out only. Explicit unsupported/invalid proxy configurations must fail closed, never fall back to direct access. No silent environment proxy behavior for new ports.
- No external dependencies when practical; optional transport dependencies are allowed and documented.

## Measurement

1. Discovery: GET /cdn-cgi/trace. Extract colo and loc (country code); discovery failure is nonfatal. No fallback to a different origin in new ports.
2. Idle latency: sequential HEAD /__down?bytes=0; time successful requests with a monotonic clock. Latency is median; jitter is **median absolute deviation from that median**. If all fail, return an error.
3. Download: parallel repeated GET /__down?bytes=N&nocache=unique. Drain response incrementally, counting successful HTTP 2xx payload bytes, never error pages. Disable compression where the transport permits. Use a common phase deadline.
4. Upload: parallel repeated POST /__up?nocache=unique with incompressible random payload. Count acknowledged successful payload bytes; do not count rejected or unacknowledged requests. Reuse generated random buffers when safe. Prepare buffers before starting the phase clock.
5. During each transfer phase, run separate HEAD probes at approximately 500 ms intervals and report their median. No samples => 0 (legacy sentinel).
6. Throughput = counted bytes × 8 / actual elapsed seconds / 1,000,000. Measure elapsed from worker launch to completion, not configured duration. Stop launching requests at deadline; cancel in-flight work where transport supports it. Partial download accounting must be documented. Deadline cancellation is normal, not a failed worker. A worker failing unexpectedly stops and contributes one failed_streams count per phase. Zero successful transfer bytes in a phase is an error.
7. Propagate caller cancellation, clean up resources, and stop all workers and probes before returning. JSON output on stdout, diagnostics on stderr; nonzero exit on fatal errors.
8. Timestamp is UTC RFC3339; all metrics finite and nonnegative. See result.schema.json. Output may omit the five legacy optional fields; new ports should include them.

## Conformance

Use a controlled loopback fixture, not a public speed test, for automated tests. Exercise HTTP status errors, timeouts, cancellation, counts, statistical formulas, and JSON shape. Compare real Cloudflare throughput only in explicit opt-in benchmarks, sequentially across implementations. Never assume measured application goodput is NIC line rate. Proxy credentials must not appear in output.

## Diagnostic and output validation

Before stable promotion, implement the [shared diagnostic contract](diagnostics.md): check unexpected internal values, malformed external data and output invariants; preserve stdout for results and use bounded redacted stderr for diagnostics. Fatal invalid results must not be emitted as successes. Optional discovery failure and normal phase-deadline cancellation remain nonfatal. The contract is a target for all ports, with per-port evidence tracked in SECURITY_AUDIT.md.
