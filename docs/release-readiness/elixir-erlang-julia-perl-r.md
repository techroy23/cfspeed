# Elixir, Erlang, Julia, Perl and R: Resource safety and structured diagnostics

**Current release status: Pending for every port in this batch.** V is the only stable port; see the [current language queue](../../LANGUAGE_QUEUE.md). Prior plans and evidence below are historical and remain intact.

Status: **planning only — implementation pending**. Work on this batch individually after #18 and earlier approved batches. Refresh from main before coding; preserve all existing safety fixes. This document is not evidence of passing tests or stable promotion.

## Scope

- [ ] Elixir — `cfspeed_ex/main.exs`: bounded process output, task supervision and failure handling, numeric validation and cleanup.
- [ ] Erlang — `cfspeed_erl/main.escript`: bound port output and mailbox accumulation, validate exit status, monitor and clean up processes, check numeric results.
- [ ] Julia — `cfspeed_jl/main.jl`: validate floating-point and integer results, bound subprocess data, task synchronization and failure cleanup.
- [ ] Perl — `cfspeed_pl/main.pl`: bound pipe reads before allocation, check child exit status and reap children, safe command arguments and numeric conversions.
- [ ] R — `cfspeed_r/main.R`: strict numeric parsing and finite results, safe shell quoting, bounded subprocess output, monotonic timing where available and worker cleanup.

## Acceptance criteria

- [ ] Implement the shared [diagnostic contract](../../specs/diagnostics.md): stable code/phase, safe descriptive context, redacted bounded stderr; clean stdout and no success result on fatal failure. SDK callers get structured errors, not process termination.
- [ ] Preserve existing API/CLI behavior and tests; verify unsupported configurations fail before networking and bound streaming and upload allocations.
- [ ] Add tests for unexpected internal values, malformed transport/output, numeric underflow/overflow, memory and resource leaks, injection, cancellation and output I/O failures. Cover nonfatal warnings and partial workers without noisy deadline logs.
- [ ] Record source review, adversarial dynamic/stress testing and independent verification in the per-port stability tracker once available. Use appropriate native sanitizers/fuzzers/race/leak tools, documenting limitations.
- [ ] Run relevant unit tests and shared resource/diagnostic fixtures, all existing CI and security gates; inspect raw logs and record exact commit/runtime/platform evidence. Do not weaken tests.
- [ ] Leave experimental status unchanged until all remaining promotion gates pass; no release binaries, new languages, or publication in this batch.

## Evidence

Pending. No implementation, tests, or stability claims are included in this planning commit.
