package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"errors"
	"io"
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

func fail(code,phase string) {
	fmt.Fprintf(os.Stderr,"cfspeed ERROR %s port=go phase=%s\n",code,phase)
	os.Exit(1)
}
func main() {
	flag.CommandLine = flag.NewFlagSet(os.Args[0],flag.ContinueOnError)
	flag.CommandLine.SetOutput(io.Discard)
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
	if err:=flag.CommandLine.Parse(os.Args[1:]); err!=nil { if errors.Is(err,flag.ErrHelp) { fmt.Println("cfspeed --parallel N --duration SEC --base-url URL --json"); return }; fail("E_INVALID_CONFIG","config") }
	if flag.NArg() != 0 { fail("E_INVALID_CONFIG","config") }
	explicit := map[string]bool{}
	flag.Visit(func(f *flag.Flag) { explicit[f.Name] = true })
	if !explicit["download-size"] { *downloadSize = *payloadSize }
	if !explicit["upload-size"] { *uploadSize = *payloadSize }
	down, err := cfspeed.ParseSize(*downloadSize)
	if err != nil { fail("E_INVALID_CONFIG","config") }
	up, err := cfspeed.ParseSize(*uploadSize)
	if err != nil { fail("E_INVALID_CONFIG","config") }
	d, err := parseDuration(*duration)
	if err != nil { fail("E_INVALID_CONFIG","config") }
	t, err := parseDuration(*timeout)
	if err != nil { fail("E_INVALID_CONFIG","config") }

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
	if err := client.ProxyParseError(); err != nil { fail("E_INVALID_CONFIG","config") }
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	result, err := client.Run(ctx)
	if err != nil { var d *cfspeed.DiagnosticError; if errors.As(err,&d) { fail(d.Code,d.Phase) }; if errors.Is(err,context.Canceled){fail("E_CANCELLED","run")}; fail("E_UNEXPECTED","run") }
	if *jsonOutput {
		enc := json.NewEncoder(os.Stdout)
		enc.SetIndent("", "  ")
		if err := enc.Encode(result); err != nil { fail("E_OUTPUT_WRITE","output") }
	} else { if _,err:=fmt.Println(result.String()); err!=nil { fail("E_OUTPUT_WRITE","output") } }
}
