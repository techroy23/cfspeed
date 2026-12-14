# Dart (experimental)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
Dart 3.x SDK. Standard library only.
    dart run cfspeed_dart/main.dart --duration 5 --json
    dart compile exe cfspeed_dart/main.dart -o cfspeed-dart
Asynchronous dart:io HTTP client; drains response streams incrementally. Opens a client per request. Explicit unauthenticated HTTP proxy and TLS opt-out supported; SOCKS5 and caller cancellation pending. Proxy paths not integration-tested.
