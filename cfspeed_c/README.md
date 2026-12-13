# C (experimental CLI)

Linux/POSIX, C11, pthreads and libcurl development headers.

```sh
cc -std=c11 -O2 -pthread cfspeed_c/main.c -lcurl -lm -o cfspeed-c
./cfspeed-c --duration 5 --json
```

Independent native libcurl implementation. Counts completed successful transfers; streams downloads without buffering. Explicit HTTP(S)/SOCKS5 configuration, integration tests pending. POSIX random source and clocks; Windows port and caller cancellation pending.
