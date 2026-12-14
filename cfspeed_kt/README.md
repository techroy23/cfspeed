# Kotlin (experimental)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
JDK 21 and Kotlin compiler 2.x. No third-party runtime dependencies beyond Kotlin.
    kotlinc cfspeed_kt/Main.kt -include-runtime -d cfspeed-kotlin.jar
    java -jar cfspeed-kotlin.jar --duration 5 --json
Independent JVM implementation using HttpClient and streamed transfer counting. Explicit unauthenticated HTTP proxy supported; SOCKS5, TLS bypass and caller cancellation pending. Trace discovery buffers its response. Proxy paths not integration-tested.

## Resource safety (candidate)

Upload payloads are capped at 256 MiB, download requests at 2,147,483,647 bytes, duration and timeout at 24 hours, and idle probes at 10,000. Response data is counted incrementally; download bodies cannot exceed the requested size and upload/discovery bodies are limited to 64 KiB. Unsafe discovery identifiers are ignored. Resource limits are per run, not a complete memory or bandwidth quota. Proxy/TLS, cancellation/cleanup and early upload acknowledgement gates remain open.
