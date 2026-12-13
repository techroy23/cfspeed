# Free Pascal (experimental CLI)

Linux, Free Pascal 3.2+, FCL units, curl 8.3+. A single process scheduler manages concurrent curl transfers and deadlines; direct HTTP(S) only, explicit proxies and TLS bypass rejected. Process overhead included; caller cancellation pending.

```sh
fpc -O2 -ocfspeed-pascal cfspeed_pas/main.pas
./cfspeed-pascal --duration 5 --json
```
