# Rust (experimental)
Build with stable Rust: cargo build --manifest-path cfspeed_rs/Cargo.toml --release.
Run: cargo run --manifest-path cfspeed_rs/Cargo.toml -- --duration 5 --json.
Library: use cfspeed_rs::{Options, SpeedClient}; SpeedClient::new(Options::default())?.run()?;
Uses reqwest blocking HTTP with rustls, HTTP(S)/SOCKS proxy support, serde, rand and chrono. Counts completed successful responses only. Per-request and phase timeouts are supported; caller cancellation and HTTP/2/3 selection are not implemented. Proxy paths have not been integration-tested. No crates.io publishing.
