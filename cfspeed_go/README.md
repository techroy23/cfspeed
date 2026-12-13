# cfspeed — Go

Go 1.26+ recommended (supported upstream security releases), standard library only. Original Go SDK and CLI. See the [main guide](../README.md), [measurement contract](../specs/algorithm.md) and [known gaps](../PROJECT.md).

## CLI

From the repository root:

```bash
cd cfspeed_go
go run ./cmd/cfspeed --parallel 8 --duration 5s --json
```

Or install: `go install github.com/techroy23/cfspeed/cfspeed_go/cmd/cfspeed@latest`.

| Flag | Default | Meaning |
|---|---|---|
| `--parallel` | 4 | Worker count |
| `--duration` | 10s | Duration per transfer phase |
| `--size` | 10MB | Both download and upload payload size |
| `--latency-samples` | 5 | Idle probes |
| `--timeout` | 30s | HTTP client timeout |
| `--proxy` | empty | Proxy URL |
| `--insecure` | false | Disable TLS verification |
| `--json` | false | JSON output |

The Go CLI takes Go duration strings (e.g. 5s), not bare numeric seconds. Alternate base URLs and separate upload/download sizes are SDK options.

## SDK

```bash
go get github.com/techroy23/cfspeed/cfspeed_go
```

```go
package main

import (
    "context"
    "fmt"
    "log"
    "time"

    "github.com/techroy23/cfspeed/cfspeed_go"
)

func main() {
    client := cfspeed.New(
        cfspeed.WithParallelStreams(8),
        cfspeed.WithMeasureDuration(5*time.Second),
    )
    result, err := client.Run(context.Background())
    if err != nil {
        log.Fatal(err)
    }
    fmt.Println(result.JSON())
}
```

| Functional option | Default |
|---|---|
| `WithParallelStreams(int)` | 4 |
| `WithMeasureDuration(time.Duration)` | 10s |
| `WithLatencySamples(int)` | 5 |
| `WithDownloadPayload(int64)` | 10,000,000 bytes |
| `WithUploadPayload(int64)` | 10,000,000 bytes |
| `WithHTTPTimeout(time.Duration)` | 30s |
| `WithInsecure()` | TLS verification enabled |
| `WithBaseURL(string)` | https://speed.cloudflare.com |
| `WithProxy(string)` | no explicit proxy |

`client.Run(ctx)` returns `(*Result, error)`. Individual phases are also available:

- `RunLatency(ctx)`: latency, jitter, error.
- `RunDownload(ctx)` / `RunUpload(ctx)`: Mbps, loaded latency, bytes, error.
- `Result.String()` and `Result.JSON()` provide human-readable and JSON output. See [result schema](../specs/result.schema.json).
- `ParseSize(string)` returns `(int64, error)`; e.g. 10MB = 10,000,000 bytes, 1GiB = 1,073,741,824 bytes.
- `client.ProxyParseError()` reports invalid proxy configuration. If using the SDK, inspect this before calling Run.

## Proxy caveat

HTTP and SOCKS5 configuration are implemented, but proxy routing has not been integration-tested. Invalid or explicitly empty proxy configuration is rejected before network access. Positive HTTP/SOCKS proxy routing still requires integration tests. See [PROJECT.md](../PROJECT.md) for measurement and HTTP status-accounting differences.

## Tests

From this directory:

```bash
go test -v -count=1 -short ./...
go test -race -count=1 -short ./...
go build -o /dev/null ./cmd/cfspeed/
```

Module path: `github.com/techroy23/cfspeed/cfspeed_go`.

Security hardening candidate: upload payload limit 256 MiB, download request limit 2,147,483,647 bytes, durations and request timeouts at most 24 hours, latency probes 1–10,000. Invalid settings fail before traffic; redirects are rejected. No automatic discovery fallback. Jitter uses median absolute deviation. Go 1.22 remains the module language floor, not a supported security toolchain.
