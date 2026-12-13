# Node.js cfspeed (experimental)

Node.js 22+ (maintained releases); no third-party dependencies. Not published to npm.

    node cfspeed_js/cli.js --duration 5 --parallel 4 --json
    cd cfspeed_js && npm test

SDK:

    import { Client } from './cfspeed_js/index.js';
    const result = await new Client({duration: 5}).run();

Supports direct HTTP/HTTPS, discovery, download/upload, latency, jitter, loaded latency, cancellation via AbortSignal and JSON. Only complete successful download responses are counted, not partial transfers at the deadline. HTTP proxy, SOCKS5, HTTP/2/3, explicit address family and TypeScript declarations are not yet supported. Explicit proxy configuration is rejected rather than bypassed. Public endpoint tests consume real data; automated tests use loopback only.
