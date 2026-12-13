# PowerShell (experimental CLI)
PowerShell 7.4+ with .NET HttpClient; no modules required.
    pwsh -NoProfile -File cfspeed_ps/cfspeed.ps1 --duration 5 --json
Runs parallel asynchronous requests; response bodies are buffered in memory, so use modest payloads and concurrency. Explicit unauthenticated HTTP(S)/SOCKS5 proxy configuration is supported but untested. Windows testing and graceful interruption pending.
