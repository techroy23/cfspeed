# Crystal (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux, Crystal 1.x and curl. Fibers schedule independent concurrent curl subprocesses. Direct HTTP(S) only; explicit proxies and TLS bypass rejected. Process creation overhead is included; caller cancellation pending.

```sh
crystal build --release cfspeed_cr/main.cr -o cfspeed-cr
./cfspeed-cr --duration 5 --json
```
