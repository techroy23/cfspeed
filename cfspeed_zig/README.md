# Zig (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
Linux, Zig 0.14.1, curl and GNU date.
    zig build-exe cfspeed_zig/main.zig -O ReleaseFast -femit-bin=cfspeed-zig
    ./cfspeed-zig --duration 5 --json
Independent Zig measurement logic and worker threads; curl subprocesses provide HTTP transport. Only complete successful transfers count. Process startup overhead is included in throughput and affects performance. Proxy paths and interruption cleanup are not yet tested. Not a native HTTP library or published SDK.
