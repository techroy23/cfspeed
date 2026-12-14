# Node.js cfspeed (experimental)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Node.js 22+ (maintained releases); no third-party dependencies. Not published to npm.

    node cfspeed_js/cli.js --duration 5 --parallel 4 --json
    cd cfspeed_js && npm test

SDK:

    import { Client } from './cfspeed_js/index.js';
    const result = await new Client({duration: 5}).run();

Supports direct HTTP/HTTPS, discovery, download/upload, latency, jitter, loaded latency, cancellation via AbortSignal and JSON. Only complete successful download responses are counted, not partial transfers at the deadline. HTTP proxy, SOCKS5, HTTP/2/3, explicit address family and TypeScript declarations are not yet supported. Explicit proxy configuration is rejected rather than bypassed. Public endpoint tests consume real data; automated tests use loopback only.

## Resource safety limits

Maximum upload payload 256 MiB (shared across workers), maximum download request 2,147,483,647 bytes, duration and request timeout at most 24 hours each, and at most 10,000 idle probes. Successful download responses may not exceed the requested size; discovery and other response bodies are capped at 64 KiB. Invalid discovery fields are ignored. These are per-run bounds, not a total bandwidth budget or a process-wide memory guarantee. Early upload acknowledgement and all supported proxy/TLS paths remain separate release gates.
