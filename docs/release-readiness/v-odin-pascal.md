# V, Odin and Pascal: Resource safety and structured diagnostics

**Current release status: V stable; Odin and Free Pascal pending.** See the [current language queue](../../LANGUAGE_QUEUE.md). The plan below is retained as historical context.

Historical status: **planning only — implementation pending**. Work on this batch individually after #18 and earlier approved batches. Refresh from main before coding; preserve all existing safety fixes. This document is not evidence of passing tests or stable promotion.

## Scope

- [x] V — `cfspeed_v/main.v`: bound subprocess output and response accounting, validate numeric inputs, handle process failures and cleanup.
- [ ] Odin — `cfspeed_odin/main.odin`: verify process creation and exit status, allocator ownership, bounded output, private temporary files and checked arithmetic.
- [ ] Free Pascal — `cfspeed_pas/main.pas`: strict integer conversions and overflow checks, safe argument handling, temporary file collision prevention and process cleanup.

## Acceptance criteria

- [ ] Implement the shared [diagnostic contract](../../specs/diagnostics.md): stable code/phase, safe descriptive context, redacted bounded stderr; clean stdout and no success result on fatal failure. SDK callers get structured errors, not process termination.
- [ ] Preserve existing API/CLI behavior and tests; verify unsupported configurations fail before networking and bound streaming and upload allocations.
- [ ] Add tests for unexpected internal values, malformed transport/output, numeric underflow/overflow, memory and resource leaks, injection, cancellation and output I/O failures. Cover nonfatal warnings and partial workers without noisy deadline logs.
- [ ] Record source review, adversarial dynamic/stress testing and independent verification in the per-port stability tracker once available. Use appropriate native sanitizers/fuzzers/race/leak tools, documenting limitations.
- [ ] Run relevant unit tests and shared resource/diagnostic fixtures, all existing CI and security gates; inspect raw logs and record exact commit/runtime/platform evidence. Do not weaken tests.
- [ ] Leave experimental status unchanged until all remaining promotion gates pass; no release binaries, new languages, or publication in this batch.

## Evidence

V: [final verification](https://github.com/techroy23/cfspeed/actions/runs/49339110401) passed; see [V stable scope](../../cfspeed_v/RELEASE_READINESS.md). Odin and Free Pascal: pending.
