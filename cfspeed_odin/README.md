# Odin (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux, Odin dev-2026-12, curl 8.3+, GNU coreutils. Independent scheduler manages concurrent curl processes and private result files. Direct HTTP(S) only; explicit proxy and TLS bypass rejected. Subprocess overhead included; caller cancellation pending.

```sh
odin build cfspeed_odin -o:speed -out:cfspeed-odin
./cfspeed-odin --duration 5 --json
```
