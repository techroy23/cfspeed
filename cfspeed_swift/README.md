# Swift (experimental)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
Swift 6 compiler, Swift 5 language mode. Foundation / FoundationNetworking only.
    swiftc -swift-version 5 -O cfspeed_swift/main.swift -o cfspeed-swift
    ./cfspeed-swift --duration 5 --json
Concurrent URLSession CLI. Buffers completed responses in memory; use modest payloads. Explicit proxies and TLS bypass are rejected. Platform proxy behavior and caller cancellation require testing. Linux CI only; no published Swift package.

## Resource safety (candidate)

Upload payloads are capped at 256 MiB, download requests at 2,147,483,647 bytes, duration and timeout at 24 hours, and idle probes at 10,000. Response data is counted incrementally; download bodies cannot exceed the requested size and upload/discovery bodies are limited to 64 KiB. Unsafe discovery identifiers are ignored. Resource limits are per run, not a complete memory or bandwidth quota. Proxy/TLS, cancellation/cleanup and early upload acknowledgement gates remain open.
