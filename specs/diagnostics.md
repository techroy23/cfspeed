# Diagnostic contract (release-readiness target)

Applies to all 30 implementations and their SDKs. This specification is not a claim of existing support. Implementation and regression evidence are required before stable promotion.

## Validate at boundaries

- Configuration: reject missing, malformed, out-of-range, non-finite, unsupported or contradictory options before networking or large allocations.
- Transport: reject malformed protocol status, invalid length, truncated/oversized bodies and invalid subprocess output. Treat remote text as untrusted. Validate discovery identifiers rather than printing raw response bodies.
- Internal results: check finite nonnegative latency/jitter/throughput, positive finite elapsed time, positive successful transfer byte counts, valid worker/failure counts, checked arithmetic and consistency with byte/time accounting. Never invent values or silently clamp impossible metrics to make output valid. Do not reject a result merely because its speed seems unusual.
- Final output: validate required fields, units and timestamp; JSON must be exactly one valid result on success with no NaN/Infinity or trailing diagnostic text. Prepare and validate the result before emitting it. If output writing fails or is interrupted, report it where possible and return failure; already-written bytes cannot be retracted.

## Console behavior

Emit concise, single-line, bounded diagnostics to stderr, with stable codes and safe structured context. Human-readable results also belong on stdout. A fatal invalid measurement produces no success result, exits nonzero, and provides a useful error. SDKs return errors to the caller and must not unconditionally terminate the host process. Preserve normal phase deadline behavior without spurious errors. Optional discovery and individual worker failures may produce a warning when the remaining result is valid; report failed worker counts accurately. Avoid per-request log floods; aggregate repeated events.

Candidate stable format (not yet implemented everywhere):

    cfspeed ERROR E_INVALID_RESULT port=go phase=download field=elapsed reason=non_positive
    cfspeed WARN W_DISCOVERY_INVALID port=rust phase=discovery reason=invalid_identifier
    cfspeed ERROR E_RESPONSE_LIMIT port=c phase=upload limit_bytes=65536
    cfspeed ERROR E_OUTPUT_WRITE port=python phase=output reason=io_error

Candidate codes:

| Code | Meaning |
|---|---|
| E_INVALID_CONFIG | Invalid or unsupported configuration |
| E_TRANSPORT | Network/protocol failure |
| E_RESPONSE_LIMIT | Response exceeded configured limit |
| E_RESPONSE_INVALID | Malformed, incomplete or inconsistent response |
| E_ARITHMETIC | Numeric overflow, underflow or invalid calculation |
| E_INVALID_RESULT | Result invariant failed |
| E_WORKER_FAILURE | Unexpected worker/task/process failure |
| E_CANCELLED | Explicit caller/user cancellation |
| E_RESOURCE | Allocation, spawn or resource failure |
| E_OUTPUT_WRITE | Serialization or output I/O failure |
| E_UNEXPECTED | Unclassified unexpected internal failure |
| W_DISCOVERY_INVALID | Optional discovery unavailable or malformed |
| W_PARTIAL_WORKERS | Valid result with unexpectedly failed workers |

Include port, phase, code and safe explanation; add bounded numeric context (expected/observed limits, counts, elapsed, status) where meaningful. Include version/build identifier when available. Never fabricate context. Do not print credentials, raw proxy or endpoint URLs, authorization headers, request/response bodies, arbitrary exception messages, environment variables or untrusted terminal control characters. Escape or omit unsafe text and cap all diagnostics. Detailed debug mode may be introduced separately with the same redaction rules. Do not claim that crashes or out-of-memory conditions always allow logging; perform safe best-effort cleanup and reporting.

## Regression gate

Test malformed input and transport output, impossible internal metrics, serialization and output I/O failures, partial worker outcomes, cancellation and normal deadlines. Verify controlled failure, meaningful diagnostic code, safe stderr, clean stdout and bounded log volume. Exercise credential/control-character redaction with synthetic inputs. Run tests locally or via loopback CI, record per-port evidence and do not weaken existing tests. No automatic telemetry or issue submission. Users may voluntarily submit redacted console output via the [bug report template](../.github/ISSUE_TEMPLATE/bug_report.md). Security-sensitive findings follow [SECURITY.md](../SECURITY.md).
