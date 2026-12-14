# Free Pascal (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux, Free Pascal 3.2+, FCL units, curl 8.3+. A single process scheduler manages concurrent curl transfers and deadlines; direct HTTP(S) only, explicit proxies and TLS bypass rejected. Process overhead included; caller cancellation pending.

```sh
fpc -O2 -ocfspeed-pascal cfspeed_pas/main.pas
./cfspeed-pascal --duration 5 --json
```
