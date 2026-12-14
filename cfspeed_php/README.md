# PHP (experimental)
PHP 8.1+ with ext-curl. No Composer dependencies.
    php cfspeed_php/cfspeed.php --duration 5 --json
Uses curl_multi concurrent transfers and monotonic timing. Can also require the source and instantiate SpeedClient. HTTP(S)/SOCKS proxy configuration is passed to curl; integration tests and caller cancellation pending. Only complete successful responses count.

## Resource and fatal diagnostic safety (candidate)

Upload cap 256 MiB; bounded response bodies, safe discovery identifiers and validated measurement output. Fatal CLI failures use stable redacted `cfspeed ERROR` codes with phase on stderr and no success JSON. Shared loopback tests exercise response limits, malformed responses, invalid configuration and credential redaction. Optional discovery/partial-worker warning rollout, comprehensive output I/O tests, proxy/TLS and three-pass evidence remain pending. See [diagnostic contract](../specs/diagnostics.md).
