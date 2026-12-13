# C++ (experimental CLI)
Linux build: install g++, libcurl4-openssl-dev and nlohmann-json3-dev; run:
    g++ -std=c++20 -O2 -pthread cfspeed_cpp/main.cpp -lcurl -o cfspeed-cpp
    ./cfspeed-cpp --duration 5 --json
Independent libcurl workers, persistent connections, monotonic phase timing, complete successful transfer accounting. HTTP(S)/SOCKS proxy settings are passed to libcurl; integration tests pending. No stable SDK or graceful cancellation yet.
