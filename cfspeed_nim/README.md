# Nim (experimental CLI)

Nim 1.6+ (ORC), Linux, curl 8.3.0 or newer. Single scheduler manages concurrent curl subprocesses with explicit process deadlines and private result files; no threaded pipe reads. Direct HTTP(S) only; explicit proxies and TLS bypass rejected. Process overhead included; caller cancellation pending.

```sh
nim c --mm:orc -d:release -o:cfspeed-nim cfspeed_nim/main.nim
./cfspeed-nim --duration 5 --json
```
