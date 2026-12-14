# D (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux, LDC compiler and curl. Independent D worker threads and curl subprocess transport. Explicit proxies and TLS bypass rejected. Subprocess startup overhead included; caller cancellation and Windows support pending.

```sh
ldc2 -O -release cfspeed_d/main.d -of=cfspeed-d
./cfspeed-d --duration 5 --json
```
