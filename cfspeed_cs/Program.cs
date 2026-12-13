using Cfspeed;
using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;
CultureInfo.CurrentCulture=CultureInfo.InvariantCulture;
static int Size(string s){
    var m=Regex.Match(s.Trim(),@"^(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)$",RegexOptions.IgnoreCase);
    if(!m.Success)throw new ArgumentException("Invalid size");
    int n=int.Parse(m.Groups[1].Value);
    return checked(n*(m.Groups[2].Value.ToUpperInvariant() switch{"B"=>1,"KB"=>1000,"MB"=>1000000,"GB"=>1000000000,"KIB"=>1024,"MIB"=>1048576,"GIB"=>1073741824,_=>throw new ArgumentException("Invalid size")}));
}
try{
    var o=new Options();bool json=false;
    for(int i=0;i<args.Length;i++){
        string a=args[i];
        if(a is "--help" or "-h"){Console.WriteLine("cfspeed --parallel N --duration SECONDS --download-size SIZE --upload-size SIZE --latency-samples N --http-timeout SECONDS --base-url URL --proxy URL --json");return 0;}
        if(a is "--json" or "-j"){json=true;continue;}
        if(a is "--insecure" or "-k"){o=o with{Insecure=true};continue;}
        if(++i==args.Length)throw new ArgumentException("Missing option value");
        string v=args[i];
        o=a switch{
            "--parallel" or "-p"=>o with{Parallel=int.Parse(v)},"--duration" or "-d"=>o with{Duration=double.Parse(v)},
            "--http-timeout"=>o with{Timeout=double.Parse(v)},"--latency-samples"=>o with{Samples=int.Parse(v)},
            "--download-size"=>o with{DownloadSize=Size(v)},"--upload-size"=>o with{UploadSize=Size(v)},
            "--base-url"=>o with{BaseUrl=v},"--proxy"=>o with{Proxy=v},_=>throw new ArgumentException("Unknown option")
        };
    }
    using var cancel=new CancellationTokenSource();
    Console.CancelKeyPress+=(_,e)=>{e.Cancel=true;cancel.Cancel();};
    using var client=new SpeedClient(o);
    var r=await client.RunAsync(cancel.Token);
    if(json)Console.WriteLine(JsonSerializer.Serialize(r,new JsonSerializerOptions{PropertyNamingPolicy=JsonNamingPolicy.SnakeCaseLower,WriteIndented=true}));
    else Console.WriteLine($"Download: {r.DownloadMbps:F2} Mbps\nUpload: {r.UploadMbps:F2} Mbps\nLatency: {r.LatencyMs:F2} ms\nJitter: {r.JitterMs:F2} ms\nLoaded: {r.LoadedLatencyMs:F2} / {r.UploadLoadedLatencyMs:F2} ms\nColo: {r.Colo}\nBytes: {r.DownloadBytes} / {r.UploadBytes}\nFailed workers: {r.FailedStreams}");
    return 0;
}catch(Exception){Console.Error.WriteLine("Speed test failed (check options, proxy and connectivity)");return 1;}
