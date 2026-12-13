# Nim (experimental CLI)

Nim 2.x recommended; Linux, curl. Independent threaded measurement engine, curl subprocess transport. Direct HTTP(S) only; explicit proxies and TLS bypass rejected. Process overhead is included in throughput; no caller cancellation yet.

```sh
nim c --threads:on --mm:orc -d:release -o:cfspeed-nim cfspeed_nim/main.nim
./cfspeed-nim --duration 5 --json
```
