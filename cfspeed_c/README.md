# C (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

Linux/POSIX, C11, pthreads and libcurl development headers.

```sh
cc -std=c11 -O2 -pthread cfspeed_c/main.c -lcurl -lm -o cfspeed-c
./cfspeed-c --duration 5 --json
```

Independent native libcurl implementation. Counts completed successful transfers; streams downloads without buffering. Explicit HTTP(S)/SOCKS5 configuration, integration tests pending. POSIX random source and clocks; Windows port and caller cancellation pending.

## Resource safety and native-code review (candidate)

Bounded download responses, 64 KiB trace/upload response limits, 256 MiB upload allocation ceiling, checked byte arithmetic, strict endpoint/proxy validation, safe discovery identifiers and fail-closed libcurl option handling. Native sanitizer builds run the same targeted regression suite under AddressSanitizer and UndefinedBehaviorSanitizer with leak detection. CI does not establish absence of all leaks, races, injection or arithmetic errors; the mandatory three-pass review and platform/proxy/TLS tests remain open.
