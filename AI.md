# Contributor / AI guide

**Current release status: V stable (owner-approved, scoped Ubuntu 24.04 x86_64); remaining 29 languages pending.** See [LANGUAGE_QUEUE.md](LANGUAGE_QUEUE.md) and [STABILITY_TRACKER.md](STABILITY_TRACKER.md).

Read [specs/algorithm.md](specs/algorithm.md) and [PROJECT.md](PROJECT.md) before touching any port. Keep implementations independent and APIs idiomatic, with shared units, JSON keys, and behavior. Prefer standard libraries. Explicitly document capability gaps instead of pretending unsupported transports work. Test with loopback servers by default; real Cloudflare load tests are opt-in. Keep CLI stdout machine-readable in JSON mode; never log proxy credentials. Do not publish packages or merge changes automatically. Update tests and documentation alongside implementation changes.

## GitHub Actions maintenance

Pin Linux CI runners to `ubuntu-24.04` instead of `ubuntu-latest` to avoid unexpected operating-system upgrades. Retain explicit legacy compatibility exceptions (currently .NET 6/7 on `ubuntu-22.04`) unless the owner approves changing those targets.

Use the latest stable upstream major tag for every action, verified against official releases and action metadata. Do not confuse action versions with language/compiler versions; retain the tested language matrix unless intentionally changing it. Check raw job logs as well as conclusions, including expected disconnect counts, unexpected exceptions and deprecation warnings. Dependabot checks Actions updates weekly; review and test its PRs before merging. If the newest upstream action still uses a deprecated runner runtime, document the limitation rather than inventing a newer tag or suppressing warnings.

The project contains 30 independent language implementations; apply the same release-readiness gate to every port. Do not use wrappers around another cfspeed implementation. Document subprocess transport overhead and continue compatibility, transport correctness and benchmark work alongside new ports. Kotlin and Swift use the documented Ubuntu runner tools; Dart and Ruby setup actions follow the stable-major update policy.

## Language inventory and expansion policy

Use the canonical [language inventory](PROJECT.md#language-inventory) before proposing or implementing another language. All 30 language directories contain source; use the existing port path instead of creating a duplicate. If expanding beyond 30, reserve and track new paths before implementation. Do not count placeholders as working ports, add them to CI, or advertise binaries/packages until source and tests exist. When implementing a placeholder, update its README, root README, inventory and CI together. Mark verification status only after reviewing the actual CI logs. Binary targets are separate from the language count.

V and Odin CI downloads are pinned to upstream compiler releases and verified using published SHA-256 digests. Review compiler upgrades separately from Actions major updates.

Julia uses the latest verified setup-julia major (v3, Node24) with Julia 1.10 and its own Project.toml. Elixir and Erlang use matching Ubuntu packages and jiffy; Perl uses core modules and R uses jsonlite. All five reject explicit proxy configurations.

## Release-readiness policy

Do not mark a port stable merely because smoke tests pass. Follow SECURITY_AUDIT.md. All confirmed high-risk defects must be closed, proxy and TLS tests must prove routing, malformed inputs must not initiate traffic, and memory/deadline/cancellation tests must pass. Maintain supported runtime versions. Review vulnerability scan results and dependency inventories; do not invent CVE assignments or silently suppress warnings. Do not build release binaries until this gate is passed.

Owner-approved exception: C# legacy compatibility targets net6.0–net9.0 may remain in CI, with their EOL warnings retained and documented. Do not recommend them as security-maintained. net10.0 and net11.0 are maintained targets. Keep a single C# implementation and a separate matching-runtime CI job for every target.

## Mandatory triple-check before stable promotion

Apply the owner-requested [three-pass edge-case review](SECURITY_AUDIT.md#mandatory-three-pass-edge-case-review) to every port: independent source review, adversarial dynamic/resource testing, and separate verification after fixes. Explicitly check memory and other resource leaks, numeric underflow/overflow, injection, unsafe conversions, concurrency and cleanup. Record per-port evidence and limitations; keep this release gate open until verified. Do not treat three identical smoke runs as three reviews.

## Unexpected values and diagnostic output

Implement the shared [diagnostic contract](specs/diagnostics.md) in every port before stable promotion. Do not silently coerce impossible values to zero, accept malformed JSON, swallow unexpected exceptions or report success after an invalid measurement. Validate at boundaries and before serialization, distinguish expected deadlines from unexpected failures, preserve clean stdout, and report stable error codes with safe actionable context on stderr. Keep raw secrets, proxy URLs/credentials, untrusted bodies, stack traces and terminal control characters out of default diagnostics. Do not log from signal-unsafe contexts; clean up safely first. Add loopback negative tests and record results per port. The contract is a pending implementation gate, not evidence that all ports already support it.

## Per-language release-readiness checklists

Before changing a port, read its `RELEASE_READINESS.md` via the [checklist index](docs/release-readiness/README.md). Update evidence only after verification; keep mandatory gates open until proven. Use per-language CI workflows; shared tests/specifications trigger all affected languages. Documentation-only changes do not require language CI unless they alter shared test/spec inputs.

## Feature parity policy

All ports must offer the same or functionally equivalent features with idiomatic APIs. Document capability gaps and evidence. Proxy protocols are optional where safe implementation is infeasible; document each unsupported capability and reject explicit unsupported proxy requests before networking, never fall back to direct access. Supported proxy routes must be verified. Other feature deferrals require owner approval; security gates remain mandatory.

## Ordered language execution

Follow [LANGUAGE_QUEUE.md](LANGUAGE_QUEUE.md) as the canonical execution order and current progress marker. Do not skip or reorder languages without owner approval; update the marker and evidence as work progresses.
