# Erlang (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux, Erlang/OTP, erlang-jiffy, curl and GNU coreutils. Independent BEAM concurrent workers, bounded curl subprocesses, direct HTTP(S) only. Explicit proxy and TLS bypass rejected. Process overhead included; caller cancellation pending.

```sh
escript cfspeed_erl/main.escript --duration 5 --json
```
