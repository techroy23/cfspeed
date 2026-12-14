# PowerShell 7.4+ CLI. Uses .NET HTTP client directly.
$ErrorActionPreference = 'Stop'
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
function Size-Arg([string]$s) {
 if($s.Trim() -notmatch '^(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)$'){throw 'Invalid size'}
 $n=[double]$Matches[1]; $factor=@{B=1;KB=1000;MB=1000000;GB=1000000000;KIB=1024;MIB=1048576;GIB=1073741824}[$Matches[2]]
 $n *= $factor;if($n -le 0 -or $n -gt [int]::MaxValue){throw 'Invalid size'};return [int]$n
}
function Median($xs) { $s=@($xs | Sort-Object);$n=$s.Count;if($n -eq 0){return 0.0};return ([double]$s[[math]::Floor(($n-1)/2)]+[double]$s[[math]::Floor($n/2)])/2 }
function Seconds-Now { return [double][Diagnostics.Stopwatch]::GetTimestamp()/[Diagnostics.Stopwatch]::Frequency }
$parallel=4;$duration=10.0;$timeout=30.0;$samples=20;$down=10485760;$up=10485760;$base='https://speed.cloudflare.com';$proxy=$null;$insecure=$false;$json=$false
$http=$null
try {
 for($i=0;$i -lt $args.Count;$i++){
  $a=$args[$i]
  if($a -in '--help','-h'){Write-Output 'cfspeed.ps1 --parallel N --duration SEC --base-url URL --json';exit 0}
  if($a -in '--json','-j'){$json=$true;continue}
  if($a -in '--insecure','-k'){$insecure=$true;continue}
  $i++;if($i -ge $args.Count){throw 'Missing option'};$v=$args[$i]
  switch($a){
   {$_ -in '--parallel','-p'} {$parallel=[int]$v}
   {$_ -in '--duration','-d'} {$duration=[double]$v}
   '--http-timeout' {$timeout=[double]$v}
   '--latency-samples' {$samples=[int]$v}
   '--download-size' {$down=Size-Arg $v}
   '--upload-size' {$up=Size-Arg $v}
   '--base-url' {$base=$v}
   '--proxy' {$proxy=$v}
   default {throw 'Unknown option'}
  }
 }
 $parallel=[math]::Clamp($parallel,1,64)
 if(-not [double]::IsFinite($duration) -or -not [double]::IsFinite($timeout) -or $duration -le 0 -or $timeout -le 0 -or $duration -gt 86400 -or $timeout -gt 86400 -or $samples -le 0 -or $samples -gt 10000 -or $up -le 0 -or $up -gt (256*1048576) -or $down -le 0){throw 'Invalid options'}
 $uri=[uri]$base;if(-not $uri.IsAbsoluteUri -or $uri.Scheme -notin 'http','https' -or $uri.UserInfo -or $uri.Query -or $uri.Fragment -or -not $uri.Host -or $base -match '[\s\x00-\x1f\x7f]'){throw 'Invalid URL'}
 $base=$base.TrimEnd('/')
 $handler=[Net.Http.HttpClientHandler]::new();$handler.UseProxy=$false;$handler.AllowAutoRedirect=$false;$handler.MaxConnectionsPerServer=$parallel+2
 if($null -ne $proxy){
  $p=[uri]$proxy;if(-not $p.IsAbsoluteUri -or $p.Scheme -notin 'http','https','socks5' -or $p.UserInfo -or -not $p.Host -or $p.Query -or $p.Fragment -or $p.AbsolutePath -ne '/' -or $proxy -match '[\s\x00-\x1f\x7f]'){throw 'Invalid proxy'}
  $handler.Proxy=[Net.WebProxy]::new($p);$handler.UseProxy=$true
 }
 if($insecure){$handler.ServerCertificateCustomValidationCallback=[Net.Http.HttpClientHandler]::DangerousAcceptAnyServerCertificateValidator}
 $http=[Net.Http.HttpClient]::new($handler);$http.Timeout=[Threading.Timeout]::InfiniteTimeSpan
 $http.DefaultRequestHeaders.UserAgent.ParseAdd('cfspeed/1.0');$http.DefaultRequestHeaders.AcceptEncoding.ParseAdd('identity')
 # Use compiled asynchronous .NET I/O rather than PowerShell scriptblocks on
 # thread-pool threads (which have no PowerShell runspace).
 Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

public static class CfspeedStreaming
{
    public sealed class Response
    {
        public long Bytes { get; set; }
        public byte[] Body { get; set; } = Array.Empty<byte>();
        public double Latency { get; set; }
    }

    public static async Task<Response> RequestAsync(HttpClient http, string method,
        string url, byte[] payload, long cap, bool collect, CancellationToken token)
    {
        var clock = Stopwatch.StartNew();
        using var req = new HttpRequestMessage(new HttpMethod(method), url);
        if (payload != null)
        {
            req.Content = new ByteArrayContent(payload);
            req.Content.Headers.ContentType =
                new System.Net.Http.Headers.MediaTypeHeaderValue("application/octet-stream");
        }
        using var res = await http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead,
            token).ConfigureAwait(false);
        res.EnsureSuccessStatusCode();
        var length = res.Content.Headers.ContentLength;
        if (method != "HEAD" && length.HasValue && length.Value > cap)
            throw new IOException("Response exceeds limit");
        using var stream = await res.Content.ReadAsStreamAsync(token).ConfigureAwait(false);
        using var trace = collect ? new MemoryStream() : null;
        byte[] buffer = new byte[65536];
        long count = 0;
        while (true)
        {
            int want = (int)Math.Min(buffer.Length, cap - count + 1);
            int n = await stream.ReadAsync(buffer.AsMemory(0, want), token).ConfigureAwait(false);
            if (n == 0) break;
            count += n;
            if (count > cap) throw new IOException("Response exceeds limit");
            if (collect) trace.Write(buffer, 0, n);
        }
        if (method != "HEAD" && length.HasValue && length.Value != count)
            throw new IOException("Incomplete response");
        return new Response { Bytes = count, Body = collect ? trace.ToArray() : Array.Empty<byte>(),
            Latency = clock.Elapsed.TotalMilliseconds };
    }
}
'@
 function Start-Request($method,$path,$payload,[double]$limit){
  $ct=[Threading.CancellationTokenSource]::new([timespan]::FromSeconds([math]::Max(.001,$limit)))
  try{
   $collect=$path -eq '/cdn-cgi/trace'
   $cap=if($method -eq 'GET' -and -not $collect){[long]$down}else{[long]65536}
   return @{Task=[CfspeedStreaming]::RequestAsync($http,$method,$base+$path,$payload,$cap,$collect,$ct.Token);Cancel=$ct}
  }catch{$ct.Dispose();throw}
 }
 function Finish-Request($entry){
  try{return $entry.Task.GetAwaiter().GetResult()}
  finally{$entry.Cancel.Dispose()}
 }
 $stamp=[DateTimeOffset]::UtcNow.ToString('o');$colo='';$server='unknown'
 try{$trace=Finish-Request (Start-Request 'GET' '/cdn-cgi/trace' $null $timeout);foreach($l in ([Text.Encoding]::UTF8.GetString($trace.Body) -split '\r?\n')){if($l.StartsWith('colo=')){$v=$l.Substring(5).Trim();if($v -cmatch '^[A-Za-z0-9_.-]{1,64}}}catch{}
 $idle=[Collections.Generic.List[double]]::new()
 for($i=0;$i -lt $samples;$i++){try{$r=Finish-Request (Start-Request 'HEAD' '/__down?bytes=0' $null $timeout);$idle.Add($r.Latency)}catch{}}
 if($idle.Count -eq 0){throw 'All latency probes failed'}
 $lat=Median $idle;$jit=Median @($idle | ForEach-Object {[math]::Abs($_-$lat)})
 function Phase([bool]$upload){
  $payload=$null;if($upload){$payload=[byte[]]::new($up);[Security.Cryptography.RandomNumberGenerator]::Fill($payload)}
  $active=@{};$loaded=[Collections.Generic.List[double]]::new();$total=[long]0;$failed=0
  $start=Seconds-Now;$end=$start+$duration;$nextProbe=$start+.5;$id=[guid]::NewGuid().ToString('N')
  function Launch([int]$slot){
   $remain=$end-(Seconds-Now);if($remain -lt .002){return}
   $n=$id+'-'+[guid]::NewGuid().ToString('N')
   if($slot -eq -1){$active[$slot]=Start-Request 'HEAD' '/__down?bytes=0' $null ([math]::Min($remain,$timeout))}
   elseif($upload){$active[$slot]=Start-Request 'POST' ("/__up?nocache=$n") $payload ([math]::Min($remain,$timeout))}
   else{$active[$slot]=Start-Request 'GET' ("/__down?bytes=$down&nocache=$n") $null ([math]::Min($remain,$timeout))}
  }
  try{
   for($slot=0;$slot -lt $parallel;$slot++){Launch $slot}
   while($active.Count -gt 0){
    foreach($slot in @($active.Keys)){
     $entry=$active[$slot];if(-not $entry.Task.IsCompleted){continue}
     $active.Remove($slot)
     try{$r=Finish-Request $entry;if($slot -eq -1){$loaded.Add($r.Latency)}else{if($upload){$total+=$payload.LongLength}else{$total+=$r.Bytes};Launch $slot}}
     catch{if($slot -ge 0 -and (Seconds-Now) -lt $end-.002){$failed++}}
    }
    $now=Seconds-Now
    if($now -ge $nextProbe -and $now -lt $end-.002 -and -not $active.ContainsKey(-1) -and $active.Count -gt 0){Launch -1;$nextProbe=$now+.5}
    if($active.Count -gt 0){Start-Sleep -Milliseconds 1}
   }
  }finally{foreach($entry in $active.Values){$entry.Cancel.Cancel();try{[void](Finish-Request $entry)}catch{}}}
  $elapsed=(Seconds-Now)-$start;if($total -eq 0){throw 'Zero successful transfer bytes'}
  return @{Bytes=$total;Mbps=$total*8.0/$elapsed/1e6;Loaded=(Median $loaded);Failed=$failed}
 }
 $d=Phase $false;$u=Phase $true
 $result=[ordered]@{download_mbps=$d.Mbps;upload_mbps=$u.Mbps;latency_ms=$lat;jitter_ms=$jit;loaded_latency_ms=$d.Loaded;upload_loaded_latency_ms=$u.Loaded;colo=$colo;server=$server;timestamp=$stamp;download_bytes=$d.Bytes;upload_bytes=$u.Bytes;parallel_streams=$parallel;failed_streams=$d.Failed+$u.Failed}
 if($json){$result|ConvertTo-Json}else{Write-Output ("Download: {0:F2} Mbps; Upload: {1:F2} Mbps; Latency: {2:F2} ms; Colo: {3}" -f $d.Mbps,$u.Mbps,$lat,$colo)}
}catch{[Console]::Error.WriteLine('Speed test failed (check options, proxy and connectivity)');exit 1}
finally{if($null -ne $http){$http.Dispose()}}
){$colo=$v}};if($l.StartsWith('loc=')){$v=$l.Substring(4).Trim();if($v -cmatch '^[A-Za-z0-9_.-]{1,64}}}catch{}
 $idle=[Collections.Generic.List[double]]::new()
 for($i=0;$i -lt $samples;$i++){try{$r=Finish-Request (Start-Request 'HEAD' '/__down?bytes=0' $null $timeout);$idle.Add($r.Latency)}catch{}}
 if($idle.Count -eq 0){throw 'All latency probes failed'}
 $lat=Median $idle;$jit=Median @($idle | ForEach-Object {[math]::Abs($_-$lat)})
 function Phase([bool]$upload){
  $payload=$null;if($upload){$payload=[byte[]]::new($up);[Security.Cryptography.RandomNumberGenerator]::Fill($payload)}
  $active=@{};$loaded=[Collections.Generic.List[double]]::new();$total=[long]0;$failed=0
  $start=Seconds-Now;$end=$start+$duration;$nextProbe=$start+.5;$id=[guid]::NewGuid().ToString('N')
  function Launch([int]$slot){
   $remain=$end-(Seconds-Now);if($remain -lt .002){return}
   $n=$id+'-'+[guid]::NewGuid().ToString('N')
   if($slot -eq -1){$active[$slot]=Start-Request 'HEAD' '/__down?bytes=0' $null ([math]::Min($remain,$timeout))}
   elseif($upload){$active[$slot]=Start-Request 'POST' ("/__up?nocache=$n") $payload ([math]::Min($remain,$timeout))}
   else{$active[$slot]=Start-Request 'GET' ("/__down?bytes=$down&nocache=$n") $null ([math]::Min($remain,$timeout))}
  }
  try{
   for($slot=0;$slot -lt $parallel;$slot++){Launch $slot}
   while($active.Count -gt 0){
    foreach($slot in @($active.Keys)){
     $entry=$active[$slot];if(-not $entry.Task.IsCompleted){continue}
     $active.Remove($slot)
     try{$r=Finish-Request $entry;if($slot -eq -1){$loaded.Add($r.Latency)}else{if($upload){$total+=$payload.LongLength}else{$total+=$r.Bytes};Launch $slot}}
     catch{if($slot -ge 0 -and (Seconds-Now) -lt $end-.002){$failed++}}
    }
    $now=Seconds-Now
    if($now -ge $nextProbe -and $now -lt $end-.002 -and -not $active.ContainsKey(-1) -and $active.Count -gt 0){Launch -1;$nextProbe=$now+.5}
    if($active.Count -gt 0){Start-Sleep -Milliseconds 1}
   }
  }finally{foreach($entry in $active.Values){$entry.Cancel.Cancel();try{[void](Finish-Request $entry)}catch{}}}
  $elapsed=(Seconds-Now)-$start;if($total -eq 0){throw 'Zero successful transfer bytes'}
  return @{Bytes=$total;Mbps=$total*8.0/$elapsed/1e6;Loaded=(Median $loaded);Failed=$failed}
 }
 $d=Phase $false;$u=Phase $true
 $result=[ordered]@{download_mbps=$d.Mbps;upload_mbps=$u.Mbps;latency_ms=$lat;jitter_ms=$jit;loaded_latency_ms=$d.Loaded;upload_loaded_latency_ms=$u.Loaded;colo=$colo;server=$server;timestamp=$stamp;download_bytes=$d.Bytes;upload_bytes=$u.Bytes;parallel_streams=$parallel;failed_streams=$d.Failed+$u.Failed}
 if($json){$result|ConvertTo-Json}else{Write-Output ("Download: {0:F2} Mbps; Upload: {1:F2} Mbps; Latency: {2:F2} ms; Colo: {3}" -f $d.Mbps,$u.Mbps,$lat,$colo)}
}catch{[Console]::Error.WriteLine('Speed test failed (check options, proxy and connectivity)');exit 1}
finally{if($null -ne $http){$http.Dispose()}}
){$server=$v}}}}catch{}
 $idle=[Collections.Generic.List[double]]::new()
 for($i=0;$i -lt $samples;$i++){try{$r=Finish-Request (Start-Request 'HEAD' '/__down?bytes=0' $null $timeout);$idle.Add($r.Latency)}catch{}}
 if($idle.Count -eq 0){throw 'All latency probes failed'}
 $lat=Median $idle;$jit=Median @($idle | ForEach-Object {[math]::Abs($_-$lat)})
 function Phase([bool]$upload){
  $payload=$null;if($upload){$payload=[byte[]]::new($up);[Security.Cryptography.RandomNumberGenerator]::Fill($payload)}
  $active=@{};$loaded=[Collections.Generic.List[double]]::new();$total=[long]0;$failed=0
  $start=Seconds-Now;$end=$start+$duration;$nextProbe=$start+.5;$id=[guid]::NewGuid().ToString('N')
  function Launch([int]$slot){
   $remain=$end-(Seconds-Now);if($remain -lt .002){return}
   $n=$id+'-'+[guid]::NewGuid().ToString('N')
   if($slot -eq -1){$active[$slot]=Start-Request 'HEAD' '/__down?bytes=0' $null ([math]::Min($remain,$timeout))}
   elseif($upload){$active[$slot]=Start-Request 'POST' ("/__up?nocache=$n") $payload ([math]::Min($remain,$timeout))}
   else{$active[$slot]=Start-Request 'GET' ("/__down?bytes=$down&nocache=$n") $null ([math]::Min($remain,$timeout))}
  }
  try{
   for($slot=0;$slot -lt $parallel;$slot++){Launch $slot}
   while($active.Count -gt 0){
    foreach($slot in @($active.Keys)){
     $entry=$active[$slot];if(-not $entry.Task.IsCompleted){continue}
     $active.Remove($slot)
     try{$r=Finish-Request $entry;if($slot -eq -1){$loaded.Add($r.Latency)}else{if($upload){$total+=$payload.LongLength}else{$total+=$r.Bytes};Launch $slot}}
     catch{if($slot -ge 0 -and (Seconds-Now) -lt $end-.002){$failed++}}
    }
    $now=Seconds-Now
    if($now -ge $nextProbe -and $now -lt $end-.002 -and -not $active.ContainsKey(-1) -and $active.Count -gt 0){Launch -1;$nextProbe=$now+.5}
    if($active.Count -gt 0){Start-Sleep -Milliseconds 1}
   }
  }finally{foreach($entry in $active.Values){$entry.Cancel.Cancel();try{[void](Finish-Request $entry)}catch{}}}
  $elapsed=(Seconds-Now)-$start;if($total -eq 0){throw 'Zero successful transfer bytes'}
  return @{Bytes=$total;Mbps=$total*8.0/$elapsed/1e6;Loaded=(Median $loaded);Failed=$failed}
 }
 $d=Phase $false;$u=Phase $true
 $result=[ordered]@{download_mbps=$d.Mbps;upload_mbps=$u.Mbps;latency_ms=$lat;jitter_ms=$jit;loaded_latency_ms=$d.Loaded;upload_loaded_latency_ms=$u.Loaded;colo=$colo;server=$server;timestamp=$stamp;download_bytes=$d.Bytes;upload_bytes=$u.Bytes;parallel_streams=$parallel;failed_streams=$d.Failed+$u.Failed}
 if($json){$result|ConvertTo-Json}else{Write-Output ("Download: {0:F2} Mbps; Upload: {1:F2} Mbps; Latency: {2:F2} ms; Colo: {3}" -f $d.Mbps,$u.Mbps,$lat,$colo)}
}catch{[Console]::Error.WriteLine('Speed test failed (check options, proxy and connectivity)');exit 1}
finally{if($null -ne $http){$http.Dispose()}}
