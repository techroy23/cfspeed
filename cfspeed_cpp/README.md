# C++ (experimental CLI)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
Linux build: install g++, libcurl4-openssl-dev and nlohmann-json3-dev; run:
    g++ -std=c++20 -O2 -pthread cfspeed_cpp/main.cpp -lcurl -o cfspeed-cpp
    ./cfspeed-cpp --duration 5 --json
Independent libcurl workers, persistent connections, monotonic phase timing, complete successful transfer accounting. HTTP(S)/SOCKS proxy settings are passed to libcurl; integration tests pending. No stable SDK or graceful cancellation yet.

## Resource safety and native-code review (candidate)

Bounded download responses, 64 KiB trace/upload response limits, 256 MiB upload allocation ceiling, checked byte arithmetic, strict endpoint/proxy validation, safe discovery identifiers and fail-closed libcurl option handling. Native sanitizer builds run the same targeted regression suite under AddressSanitizer and UndefinedBehaviorSanitizer with leak detection. CI does not establish absence of all leaks, races, injection or arithmetic errors; the mandatory three-pass review and platform/proxy/TLS tests remain open.
