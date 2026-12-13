# Dart (experimental)
Dart 3.x SDK. Standard library only.
    dart run cfspeed_dart/main.dart --duration 5 --json
    dart compile exe cfspeed_dart/main.dart -o cfspeed-dart
Asynchronous dart:io HTTP client; drains response streams incrementally. Opens a client per request. Explicit unauthenticated HTTP proxy and TLS opt-out supported; SOCKS5 and caller cancellation pending. Proxy paths not integration-tested.
