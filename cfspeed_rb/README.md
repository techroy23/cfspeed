# Ruby (experimental)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
Ruby 3.2+ standard library. Run:
    ruby cfspeed_rb/cfspeed.rb --duration 5 --json
Can require the file and use SpeedClient.new.run. Uses Net::HTTP, one connection per request, and worker threads. Explicit unauthenticated HTTP proxy and TLS opt-out supported; no SOCKS5 or caller cancellation yet. Proxy paths not integration-tested. Connection setup is included in latency and throughput.
