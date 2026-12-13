# Julia (experimental CLI)

Linux, Julia 1.10+, JSON, curl and GNU timeout. Independent asynchronous tasks and curl subprocess transport. Explicit proxy/TLS bypass rejected; direct HTTP(S) only. Process startup overhead included; caller cancellation pending.

```sh
julia --project=cfspeed_jl -e 'using Pkg; Pkg.instantiate()'
julia --startup-file=no --project=cfspeed_jl cfspeed_jl/main.jl --duration 5 --json
```
