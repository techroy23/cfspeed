# Perl (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux, Perl 5 with core modules, curl and GNU timeout. Independent forked workers and curl subprocess transport. Direct HTTP(S) only; explicit proxy/TLS bypass rejected. Process overhead included; caller cancellation pending.

```sh
perl cfspeed_pl/main.pl --duration 5 --json
```
