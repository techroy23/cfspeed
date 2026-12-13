# C# / .NET (experimental)
Requires .NET 10 SDK. No NuGet dependencies.
Run: dotnet run --project cfspeed_cs -- --duration 5 --json
SDK: using Cfspeed; using var c = new SpeedClient(new Options()); var result = await c.RunAsync();
Supports cancellation, direct HTTP(S), unauthenticated HTTP(S)/SOCKS5 proxy configuration (not integration-tested), and complete successful response accounting. Authenticated proxy, protocol selection and NuGet distribution are not implemented.
