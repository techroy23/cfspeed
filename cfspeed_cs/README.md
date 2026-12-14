# C# / .NET (experimental)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).

One C# codebase, six runtime targets, no NuGet dependencies. Use the .NET 11 SDK when building all targets. Prefer .NET 10 LTS or .NET 11 STS for deployments.

| Target | Vendor status | CI environment |
| --- | --- | --- |
| net6.0 | EOL — legacy compatibility | Ubuntu 22.04 |
| net7.0 | EOL — legacy compatibility | Ubuntu 22.04 |
| net8.0 | EOL — legacy compatibility | Ubuntu 24.04 |
| net9.0 | EOL — legacy compatibility | Ubuntu 24.04 |
| net10.0 | Active LTS | Ubuntu 24.04 |
| net11.0 | Active STS | Ubuntu 24.04 |

Legacy targets remain explicitly unsupported by Microsoft, even if our compatibility tests pass. Use their last available patches only for compatibility testing or an existing constrained environment; prefer a supported runtime on untrusted networks. See https://dotnet.microsoft.com/en-us/platform/support/policy.

## Run

```sh
dotnet run --project cfspeed_cs -f net10.0 -- --duration 5 --json
```

If only the matching SDK is installed, limit the restore/build to that target:

```sh
dotnet run --project cfspeed_cs -f net6.0 -p:TargetFrameworks=net6.0 -- --duration 5 --json
```

SDK: using Cfspeed; using var c = new SpeedClient(new Options()); var result = await c.RunAsync();

## Compatibility

C# 10 language features and explicit JSON field names are shared across the six targets. Direct HTTP(S), cancellation, and unauthenticated HTTP/SOCKS5 proxy configuration are available in source. HTTPS-to-proxy transport requires .NET 8 or newer and is rejected before networking on .NET 6/7. Authenticated proxy, protocol selection and NuGet distribution are not implemented. Positive proxy routing, resource and TLS tests remain release-readiness gates. CI tests each target against its matching installed runtime; Windows and macOS verification remains pending.

## Resource safety limits

Maximum upload payload 256 MiB (shared across workers), maximum download request 2,147,483,647 bytes, duration and request timeout at most 24 hours each, and at most 10,000 idle probes. Successful download responses may not exceed the requested size; discovery and other response bodies are capped at 64 KiB. Invalid discovery fields are ignored. These are per-run bounds, not a total bandwidth budget or a process-wide memory guarantee. Early upload acknowledgement and all supported proxy/TLS paths remain separate release gates.
