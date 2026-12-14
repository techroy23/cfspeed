using System.Diagnostics;
using System.Net;
using System.Security.Cryptography;
using System.Text.Json.Serialization;

namespace Cfspeed;

public sealed record Options {
    public int Parallel {get;init;}=4;
    public double Duration {get;init;}=10;
    public double Timeout {get;init;}=30;
    public int Samples {get;init;}=20;
    public int DownloadSize {get;init;}=10485760;
    public int UploadSize {get;init;}=10485760;
    public string BaseUrl {get;init;}="https://speed.cloudflare.com";
    public string? Proxy {get;init;}
    public bool Insecure {get;init;}
}
public sealed record Result(
    [property: JsonPropertyName("download_mbps")] double DownloadMbps,
    [property: JsonPropertyName("upload_mbps")] double UploadMbps,
    [property: JsonPropertyName("latency_ms")] double LatencyMs,
    [property: JsonPropertyName("jitter_ms")] double JitterMs,
    [property: JsonPropertyName("loaded_latency_ms")] double LoadedLatencyMs,
    [property: JsonPropertyName("upload_loaded_latency_ms")] double UploadLoadedLatencyMs,
    [property: JsonPropertyName("colo")] string Colo,
    [property: JsonPropertyName("server")] string Server,
    [property: JsonPropertyName("timestamp")] DateTimeOffset Timestamp,
    [property: JsonPropertyName("download_bytes")] long DownloadBytes,
    [property: JsonPropertyName("upload_bytes")] long UploadBytes,
    [property: JsonPropertyName("parallel_streams")] int ParallelStreams,
    [property: JsonPropertyName("failed_streams")] int FailedStreams);
public sealed class SpeedClient : IDisposable {
    readonly Options o;
    readonly HttpClient http;
    readonly string origin;
    readonly string runId=Guid.NewGuid().ToString("N");
    long nonce;
    public SpeedClient(Options options) {
        o=options with {Parallel=Math.Clamp(options.Parallel,1,64)};
        if(!double.IsFinite(o.Duration)||o.Duration<=0||!double.IsFinite(o.Timeout)||o.Timeout<=0||o.Samples<=0||o.DownloadSize<=0||o.UploadSize<=0||o.UploadSize>256*1048576||o.Duration>86400||o.Timeout>86400||o.Samples>10000)throw new ArgumentException("Options out of range");
        if(string.IsNullOrEmpty(o.BaseUrl)||o.BaseUrl.Any(ch=>char.IsWhiteSpace(ch)||char.IsControl(ch))||!Uri.TryCreate(o.BaseUrl,UriKind.Absolute,out var url)||url.Scheme is not ("http" or "https")||url.UserInfo.Length>0||url.Query.Length>0||url.Fragment.Length>0)throw new ArgumentException("Invalid base URL");
        origin=o.BaseUrl.TrimEnd('/');
        var handler=new SocketsHttpHandler{UseProxy=false,AllowAutoRedirect=false,MaxConnectionsPerServer=o.Parallel+2};
        if(o.Proxy is not null) {
            if(!Uri.TryCreate(o.Proxy,UriKind.Absolute,out var p)||p.Scheme is not ("http" or "https" or "socks5")||p.Host.Length==0)throw new ArgumentException("Invalid proxy");
            if(p.UserInfo.Length>0)throw new ArgumentException("Authenticated proxy not supported");
            if(p.Query.Length>0||p.Fragment.Length>0||p.AbsolutePath!="/")throw new ArgumentException("Invalid proxy URL");
#if !NET8_0_OR_GREATER
            if(p.Scheme=="https")throw new ArgumentException("HTTPS proxy transport requires .NET 8 or later");
#endif
            handler.Proxy=new WebProxy(p);handler.UseProxy=true;
        }
        if(o.Insecure)handler.SslOptions.RemoteCertificateValidationCallback=(_,_,_,_)=>true;
        http=new HttpClient(handler){Timeout=System.Threading.Timeout.InfiniteTimeSpan};
        http.DefaultRequestHeaders.UserAgent.ParseAdd("cfspeed/1.0");
        http.DefaultRequestHeaders.AcceptEncoding.ParseAdd("identity");
    }
    public static double Median(IEnumerable<double> xs) {
        var s=xs.OrderBy(x=>x).ToArray();return s.Length==0?0:(s[(s.Length-1)/2]+s[s.Length/2])/2;
    }
    public static double Jitter(IEnumerable<double> xs) {var m=Median(xs);return Median(xs.Select(x=>Math.Abs(x-m)));}
    async Task<long> Request(HttpMethod method,string path,byte[]? payload,CancellationToken ct){
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromSeconds(o.Timeout));
        using var req=new HttpRequestMessage(method,origin+path);
        if(payload is not null)req.Content=new ByteArrayContent(payload);
        using var res=await http.SendAsync(req,HttpCompletionOption.ResponseHeadersRead,timeout.Token);
        res.EnsureSuccessStatusCode();
        await using var stream=await res.Content.ReadAsStreamAsync(timeout.Token);
        byte[] buffer=new byte[65536];long count=0;int n;
        long cap=method==HttpMethod.Get?o.DownloadSize:65536;
        while((n=await stream.ReadAsync(buffer.AsMemory(0,(int)Math.Min(buffer.Length,cap-count+1)),timeout.Token))>0){count+=n;if(count>cap)throw new IOException("Response exceeds limit");}
        return payload?.LongLength??count;
    }
    async Task<double> Probe(CancellationToken ct){var sw=Stopwatch.StartNew();await Request(HttpMethod.Head,"/__down?bytes=0",null,ct);return sw.Elapsed.TotalMilliseconds;}
    async Task<(long Bytes,double Mbps,double Loaded,int Failed)> Phase(bool upload,CancellationToken ct){
        byte[]? payload=upload?RandomNumberGenerator.GetBytes(o.UploadSize):null;
        using var stop=CancellationTokenSource.CreateLinkedTokenSource(ct);
        stop.CancelAfter(TimeSpan.FromSeconds(o.Duration));var token=stop.Token;
        var sw=Stopwatch.StartNew();
        async Task<List<double>> Loaded(){
            var samples=new List<double>();
            while(!token.IsCancellationRequested){
                try{await Task.Delay(500,token);samples.Add(await Probe(token));}
                catch(OperationCanceledException) when(token.IsCancellationRequested){break;}
                catch(HttpRequestException){}catch(IOException){}catch(OperationCanceledException){}
            }return samples;
        }
        async Task<(long,int)> Worker(){
            long bytes=0;int failed=0;
            while(!token.IsCancellationRequested&&sw.Elapsed.TotalSeconds<o.Duration){
                string id=runId+"-"+Interlocked.Increment(ref nonce);
                try{bytes+=await Request(upload?HttpMethod.Post:HttpMethod.Get,upload?"/__up?nocache="+id:"/__down?bytes="+o.DownloadSize+"&nocache="+id,payload,token);}
                catch(Exception e) when(e is HttpRequestException or IOException or OperationCanceledException){if(!token.IsCancellationRequested)failed=1;break;}
            }return (bytes,failed);
        }
        var loaded=Loaded();
        (long,int)[] results;
        try{results=await Task.WhenAll(Enumerable.Range(0,o.Parallel).Select(_=>Worker()));}
        finally{stop.Cancel();}
        double elapsed=sw.Elapsed.TotalSeconds;
        var l=Median(await loaded);ct.ThrowIfCancellationRequested();
        long total=results.Sum(x=>x.Item1);
        if(total==0)throw new IOException("Zero successful transfer bytes");
        return (total,total*8.0/elapsed/1e6,l,results.Sum(x=>x.Item2));
    }
    public async Task<Result> RunAsync(CancellationToken ct=default){
        var timestamp=DateTimeOffset.UtcNow;string colo="",server="unknown";
        try{
            using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(o.Timeout));
            using var res=await http.GetAsync(origin+"/cdn-cgi/trace",HttpCompletionOption.ResponseHeadersRead,timeout.Token);
            res.EnsureSuccessStatusCode();
            await using var stream=await res.Content.ReadAsStreamAsync(timeout.Token);
            byte[] buffer=new byte[65537];int n=0,r;
            while(n<buffer.Length&&(r=await stream.ReadAsync(buffer.AsMemory(n),timeout.Token))>0)n+=r;
            if(n>65536)throw new IOException("Trace exceeds limit");
            foreach(var line in System.Text.Encoding.UTF8.GetString(buffer,0,n).Split('\n')){
                if(line.StartsWith("colo=")&&ValidTrace(line[5..].Trim()))colo=line[5..].Trim();
                if(line.StartsWith("loc=")&&ValidTrace(line[4..].Trim()))server=line[4..].Trim();
            }
        }catch(Exception e) when(e is HttpRequestException or IOException or OperationCanceledException){ct.ThrowIfCancellationRequested();}
        var idle=new List<double>();
        for(int i=0;i<o.Samples;i++){try{idle.Add(await Probe(ct));}catch(Exception e) when(e is HttpRequestException or IOException or OperationCanceledException){ct.ThrowIfCancellationRequested();}}
        if(idle.Count==0)throw new IOException("All latency probes failed");
        var d=await Phase(false,ct);var u=await Phase(true,ct);
        return new(d.Mbps,u.Mbps,Median(idle),Jitter(idle),d.Loaded,u.Loaded,colo,server,timestamp,d.Bytes,u.Bytes,o.Parallel,d.Failed+u.Failed);
    }
    static bool ValidTrace(string s)=>s.Length is >0 and <=64 && s.All(ch=>(ch>='A'&&ch<='Z')||(ch>='a'&&ch<='z')||(ch>='0'&&ch<='9')||ch is '_' or '-' or '.');
    public void Dispose()=>http.Dispose();
}
