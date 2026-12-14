# PowerShell (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
PowerShell 7.4+ with .NET HttpClient; no modules required.
    pwsh -NoProfile -File cfspeed_ps/cfspeed.ps1 --duration 5 --json
Runs parallel asynchronous requests; response bodies are buffered in memory, so use modest payloads and concurrency. Explicit unauthenticated HTTP(S)/SOCKS5 proxy configuration is supported but untested. Windows testing and graceful interruption pending.

## Resource safety (candidate)

Response bodies are streamed using asynchronous .NET I/O, with independent in-flight requests for each transfer worker and a separate loaded-latency slot. Downloads are counted without collecting bodies; only discovery retains response data. Upload payloads are capped at 256 MiB and shared across requests; download bodies cannot exceed the configured size, and other responses are capped at 64 KiB. Invalid discovery identifiers are ignored. The helper is compiled in-process with PowerShell Add-Type; no external runtime packages are required. Per-request cancellation tokens remain active during body reads. These bounds are not a total process-memory or bandwidth quota. Proxy/TLS proof, early acknowledgements and abnormal shutdown testing remain open.
