# Swift (experimental)
Swift 6 compiler, Swift 5 language mode. Foundation / FoundationNetworking only.
    swiftc -swift-version 5 -O cfspeed_swift/main.swift -o cfspeed-swift
    ./cfspeed-swift --duration 5 --json
Concurrent URLSession CLI. Buffers completed responses in memory; use modest payloads. Explicit proxies and TLS bypass are rejected. Platform proxy behavior and caller cancellation require testing. Linux CI only; no published Swift package.
