# Lua (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux, Lua 5.4, luv (libuv bindings), lua-cjson and curl. Independent coroutine scheduler with concurrent curl subprocesses. Direct HTTP(S) only; explicit proxy and TLS bypass options rejected. Process overhead included; caller cancellation pending.

```sh
lua5.4 cfspeed_lua/main.lua --duration 5 --json
```
