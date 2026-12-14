# OCaml (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux, OCaml, findlib, yojson, mtime, curl and GNU timeout. Independent worker threads using curl subprocesses and private result files. Direct HTTP(S) only; explicit proxies and TLS bypass rejected. Process startup overhead included; caller cancellation pending.

```sh
ocamlfind ocamlopt -thread -linkpkg -package unix,threads,yojson,mtime.clock.os cfspeed_ml/main.ml -o cfspeed-ocaml
./cfspeed-ocaml --duration 5 --json
```
