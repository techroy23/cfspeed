package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"math"
	"os"
	"os/signal"
	"strconv"
	"time"

	"github.com/techroy23/cfspeed/cfspeed_go"
)

// Accept the existing Go duration syntax as well as shared CLI numeric seconds.
func parseDuration(value string) (time.Duration, error) {
	if d, err := time.ParseDuration(value); err == nil {
		if d > 0 && d <= 24*time.Hour { return d, nil }
		return 0, fmt.Errorf("duration out of range")
	}
	n, err := strconv.ParseFloat(value, 64)
	if err != nil || math.IsNaN(n) || math.IsInf(n, 0) || n <= 0 || n > 86400 {
		return 0, fmt.Errorf("invalid duration")
	}
	d := time.Duration(n * float64(time.Second))
	if d <= 0 { return 0, fmt.Errorf("duration out of range") }
	return d, nil
}

func main() {
	var (
		parallel = flag.Int("parallel", 4, "number of parallel streams (max 64)")
		duration = flag.String("duration", "10s", "per-test duration (seconds or Go duration)")
		payloadSize = flag.String("size", "10MB", "legacy combined payload size")
		downloadSize = flag.String("download-size", "", "download payload size (overrides --size)")
		uploadSize = flag.String("upload-size", "", "upload payload size (overrides --size)")
		latencyProbes = flag.Int("latency-samples", 5, "number of latency probes")
		jsonOutput = flag.Bool("json", false, "output as JSON")
		insecure = flag.Bool("insecure", false, "skip TLS verification")
		proxy = flag.String("proxy", "", "proxy URL (http/https/socks5/socks5h)")
		baseURL = flag.String("base-url", "https://speed.cloudflare.com", "speed-test endpoint")
		timeout = flag.String("timeout", "30s", "HTTP client timeout")
	)
	flag.StringVar(timeout, "http-timeout", "30s", "HTTP client timeout (seconds or Go duration)")
	flag.Parse()
	if flag.NArg() != 0 { log.Fatal("unexpected positional argument") }
	explicit := map[string]bool{}
	flag.Visit(func(f *flag.Flag) { explicit[f.Name] = true })
	if !explicit["download-size"] { *downloadSize = *payloadSize }
	if !explicit["upload-size"] { *uploadSize = *payloadSize }
	down, err := cfspeed.ParseSize(*downloadSize)
	if err != nil { log.Fatal("invalid download size") }
	up, err := cfspeed.ParseSize(*uploadSize)
	if err != nil { log.Fatal("invalid upload size") }
	d, err := parseDuration(*duration)
	if err != nil { log.Fatal("invalid duration") }
	t, err := parseDuration(*timeout)
	if err != nil { log.Fatal("invalid HTTP timeout") }

	opts := []cfspeed.ClientOption{
		cfspeed.WithParallelStreams(*parallel),
		cfspeed.WithMeasureDuration(d),
		cfspeed.WithDownloadPayload(down),
		cfspeed.WithUploadPayload(up),
		cfspeed.WithLatencySamples(*latencyProbes),
		cfspeed.WithHTTPTimeout(t),
		cfspeed.WithBaseURL(*baseURL),
	}
	if *insecure { opts = append(opts, cfspeed.WithInsecure()) }
	if explicit["proxy"] { opts = append(opts, cfspeed.WithProxy(*proxy)) }
	client := cfspeed.New(opts...)
	if err := client.ProxyParseError(); err != nil { log.Fatalf("Invalid proxy: %v", err) }
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	result, err := client.Run(ctx)
	if err != nil { log.Fatalf("Speed test failed: %v", err) }
	if *jsonOutput {
		enc := json.NewEncoder(os.Stdout)
		enc.SetIndent("", "  ")
		if err := enc.Encode(result); err != nil { log.Fatal("failed to encode result") }
	} else { fmt.Println(result.String()) }
}
