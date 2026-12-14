# Java (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
JDK 21, standard library only.
    javac -d /tmp/cfspeed-java cfspeed_java/Main.java
    java -cp /tmp/cfspeed-java Main --duration 5 --json
Direct HTTP(S) and explicit unauthenticated HTTP proxy configuration; SOCKS5, HTTPS proxy, TLS bypass, stable SDK and caller cancellation are not supported. Completed successful response bytes only. Proxy integration is not yet tested.

## Resource and fatal diagnostic safety (candidate)

Upload cap 256 MiB; bounded response bodies, safe discovery identifiers and validated measurement output. Fatal CLI failures use stable redacted `cfspeed ERROR` codes with phase on stderr and no success JSON. Shared loopback tests exercise response limits, malformed responses, invalid configuration and credential redaction. Optional discovery/partial-worker warning rollout, comprehensive output I/O tests, proxy/TLS and three-pass evidence remain pending. See [diagnostic contract](../specs/diagnostics.md).
