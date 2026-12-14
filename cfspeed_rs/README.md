# Rust (experimental)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
Build with stable Rust: cargo build --manifest-path cfspeed_rs/Cargo.toml --release.
Run: cargo run --manifest-path cfspeed_rs/Cargo.toml -- --duration 5 --json.
Library: use cfspeed_rs::{Options, SpeedClient}; SpeedClient::new(Options::default())?.run()?;
Uses reqwest blocking HTTP with rustls, HTTP(S)/SOCKS proxy support, serde, rand and time. Counts completed successful responses only. Per-request and phase timeouts are supported; caller cancellation and HTTP/2/3 selection are not implemented. Proxy paths have not been integration-tested. No crates.io publishing.

## Resource safety limits

Maximum upload payload 256 MiB (shared across workers), maximum download request 2,147,483,647 bytes, duration and request timeout at most 24 hours each, and at most 10,000 idle probes. Successful download responses may not exceed the requested size; discovery and other response bodies are capped at 64 KiB. Invalid discovery fields are ignored. These are per-run bounds, not a total bandwidth budget or a process-wide memory guarantee. Early upload acknowledgement and all supported proxy/TLS paths remain separate release gates.
