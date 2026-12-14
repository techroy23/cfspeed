# Nim, D, Crystal and Lua: Resource safety and structured diagnostics

**Current release status: Pending for every port in this batch.** V is the only stable port; see the [current language queue](../../LANGUAGE_QUEUE.md). Prior plans and evidence below are historical and remain intact.

Status: **planning only — implementation pending**. Work on this batch individually after #18 and earlier approved batches. Refresh from main before coding; preserve all existing safety fixes. This document is not evidence of passing tests or stable promotion.

## Scope

- [ ] Nim — `cfspeed_nim/main.nim`: bound responses, worker/subprocess lifetimes, numeric validation and structured errors.
- [ ] D — `cfspeed_d/main.d`: checked counters, memory and worker ownership, safe subprocess output and cleanup.
- [ ] Crystal — `cfspeed_cr/main.cr`: bounded response handling, fiber/channel cleanup, finite metrics and redacted diagnostics.
- [ ] Lua — `cfspeed_lua/main.lua`: strict command construction and quoting, bounded parsing, numeric precision and subprocess status checks.

## Acceptance criteria

- [ ] Implement the shared [diagnostic contract](../../specs/diagnostics.md): stable code/phase, safe descriptive context, redacted bounded stderr; clean stdout and no success result on fatal failure. SDK callers get structured errors, not process termination.
- [ ] Preserve existing API/CLI behavior and tests; verify unsupported configurations fail before networking and bound streaming and upload allocations.
- [ ] Add tests for unexpected internal values, malformed transport/output, numeric underflow/overflow, memory and resource leaks, injection, cancellation and output I/O failures. Cover nonfatal warnings and partial workers without noisy deadline logs.
- [ ] Record source review, adversarial dynamic/stress testing and independent verification in the per-port stability tracker once available. Use appropriate native sanitizers/fuzzers/race/leak tools, documenting limitations.
- [ ] Run relevant unit tests and shared resource/diagnostic fixtures, all existing CI and security gates; inspect raw logs and record exact commit/runtime/platform evidence. Do not weaken tests.
- [ ] Leave experimental status unchanged until all remaining promotion gates pass; no release binaries, new languages, or publication in this batch.

## Evidence

Pending. No implementation, tests, or stability claims are included in this planning commit.
