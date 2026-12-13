# V (experimental CLI)

Linux, V compiler and curl 8.3+, GNU coreutils. Independent process scheduler with concurrent curl transfers and bounded process deadlines. Direct HTTP(S) only; explicit proxy/TLS opt-out rejected. Subprocess overhead included; caller cancellation pending.

```sh
v -prod -o cfspeed-v cfspeed_v/main.v
./cfspeed-v --duration 5 --json
```
