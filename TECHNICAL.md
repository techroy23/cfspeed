# Technical architecture

**Current release status: V stable (owner-approved, scoped Ubuntu 24.04 x86_64); remaining 29 languages pending.** See [LANGUAGE_QUEUE.md](LANGUAGE_QUEUE.md) and [STABILITY_TRACKER.md](STABILITY_TRACKER.md).

cfspeed is a multi-language Cloudflare connection diagnostics SDK/CLI with 30 independent implementations. Each port owns its runtime, transport and idiomatic API; no port is the privileged reference implementation.

## Shared contracts

- [Measurement algorithm](specs/algorithm.md): endpoints, timing, byte accounting, statistical aggregation and result schema.
- [Diagnostics](specs/diagnostics.md): structured errors and warnings, safe context and failure semantics.
- [Language inventory](PROJECT.md#language-inventory): source paths and historical verification.

## Transport and feature parity

Implement equivalent measurement behavior, configuration, output and diagnostics across languages. Validate address family, source binding, HTTP protocol, adaptive concurrency, aggregate data limits and connection timing against the shared contract and port checklist. Proxy protocols are optional when safe implementation is infeasible; document each unsupported capability and reject explicit unsupported requests before networking. Never silently bypass a proxy. Other feature deferrals require owner approval.

## Resource and security boundaries

Validate configuration before allocating or sending traffic. Bound workers, buffers, response bodies, sockets and deadlines; verify cancellation and cleanup. Preserve TLS verification, redact credentials, and test malformed input and transport failures. See [security audit](SECURITY_AUDIT.md) for historical findings and regression obligations.

## Verification and CI

Each language has an independent workflow in `.github/workflows/`. Language source changes trigger its workflow; shared tests, specifications and actions trigger all affected workflows. Language Markdown-only changes are excluded from automatic language CI. Dependency security is separate. Manual dispatch remains available. Use native tests and shared conformance fixtures; record raw evidence in the [readiness checklists](docs/release-readiness/README.md) and [stability tracker](STABILITY_TRACKER.md). Stable promotion requires three-pass verification and owner approval. Binary publishing remains deferred.

This document describes the target architecture and verification policy, not a certification that every feature is already implemented.
