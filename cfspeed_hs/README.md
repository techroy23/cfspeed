# Haskell (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux, GHC, aeson, curl and GNU timeout. Independent concurrent Haskell workers; curl subprocess transport. Direct HTTP(S) only. Explicit proxies and TLS bypass rejected. No caller cancellation yet; process overhead included.

```sh
ghc -threaded -O2 -package aeson cfspeed_hs/Main.hs -o cfspeed-haskell
./cfspeed-haskell --duration 5 --json
```
