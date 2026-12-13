import std/[os, osproc, strutils, times, monotimes, algorithm, json, sysrand, uri, tempfiles]

type
  Options = object
    parallel, samples, down, up: int
    duration, timeout: float
    base, workdir: string
    outputJson: bool
  Job = ref object
    p: Process
    stats, body, mode: string
    deadline: float

proc now(): float = float(getMonoTime().ticks) / 1e9
proc median(v: seq[float]): float =
  if v.len == 0: return 0
  var x = v
  x.sort()
  (x[(x.len-1) div 2] + x[x.len div 2]) / 2
proc parseSize(s: string): int =
  var i = 0
  while i < s.len and s[i].isDigit: inc i
  let n = parseBiggestInt(s[0..<i])
  let f = case s[i..^1].strip.toUpperAscii
    of "B": 1
    of "KB": 1000
    of "MB": 1000000
    of "GB": 1000000000
    of "KIB": 1024
    of "MIB": 1048576
    of "GIB": 1073741824
    else: raise newException(ValueError, "Invalid size")
  if n <= 0 or n > int64(high(int32)) div f: raise newException(ValueError, "Invalid size")
  int(n*f)
proc hexBytes(b:seq[byte]):string =
  const digits = "0123456789ABCDEF"
  for x in b:
    result.add(digits[int(x shr 4)])
    result.add(digits[int(x and 0x0f'u8)])
proc startJob(o: Options, path: string, timeout: float, mode: string, payload = ""): Job =
  if timeout <= 0: raise newException(IOError, "Deadline")
  let prefix = o.workdir / hexBytes(urandom(16))
  let stats = prefix & ".stats"
  let body = prefix & ".body"
  var args = @["-q", "--globoff", "--silent", "--fail", "--proto", "=http,https", "--noproxy", "*", "--proxy", "", "--max-time", formatFloat(max(timeout,0.001),ffDecimal,6), "--header", "Accept-Encoding: identity",
    "--write-out", "%output{" & stats & "}%{http_code} %{size_download} %{size_upload} %{time_total}"]
  if mode == "trace":
    args.add(@["--max-filesize","65536","--output",body])
  else:
    args.add(@["--output","/dev/null"])
    if mode == "head": args.add("--head")
    if mode == "up": args.add(@["--header","Content-Type: application/octet-stream","--data-binary","@" & payload])
  args.add(o.base & path)
  let deadline = now() + timeout + 0.25
  # No subprocess pipes or shared threaded process handles. Only this scheduler
  # creates, polls, reaps and closes children; curl writes bounded result files.
  let p = startProcess("curl",args=args,options={poUsePath,poParentStreams})
  Job(p:p,stats:stats,body:body,mode:mode,deadline:deadline)

proc dispose(j: Job) =
  if j == nil: return
  if j.p != nil:
    try:
      if j.p.peekExitCode() == -1:
        j.p.kill()
        discard j.p.waitForExit()
    finally:
      j.p.close()
      j.p = nil
  if fileExists(j.stats): removeFile(j.stats)
  if fileExists(j.body): removeFile(j.body)

proc poll(j: Job): int =
  result = j.p.peekExitCode()
  if result == -1 and now() >= j.deadline:
    j.p.kill()
    discard j.p.waitForExit()
    result = 124

proc collect(j: Job, code: int): tuple[bytes:int64,lat:float,trace:string] =
  defer: dispose(j)
  if code != 0 or not fileExists(j.stats): raise newException(IOError,"HTTP failure")
  let v = readFile(j.stats).splitWhitespace
  if v.len != 4 or parseInt(v[0]) notin 200..299: raise newException(IOError,"HTTP failure")
  result.bytes = parseBiggestInt(v[if j.mode == "up": 2 else: 1])
  result.lat = parseFloat(v[3])*1000
  if j.mode == "trace":
    if not fileExists(j.body) or getFileSize(j.body)>65536: raise newException(IOError,"Invalid trace")
    result.trace=readFile(j.body)

proc request(o: Options, path: string, t: float, mode: string): tuple[bytes:int64,lat:float,trace:string] =
  let j = startJob(o,path,t,mode)
  try:
    var code = poll(j)
    while code == -1:
      sleep(1)
      code = poll(j)
    result = collect(j,code)
  finally:
    dispose(j)

proc probe(o: Options, t: float): float = request(o,"/__down?bytes=0",t,"head").lat

proc phase(o: Options, upload: bool, payload: string): tuple[bytes:int64,mbps,loaded:float,failed:int] =
  var slots: array[64,Job]
  var stopped: array[64,bool]
  var loadedJob: Job
  var samples: seq[float]
  let start=now()
  let deadline=start+o.duration
  var nextProbe=start+0.5
  var elapsed=0.0
  try:
    while true:
      var active=0
      for i in 0..<o.parallel:
        if slots[i] != nil:
          let code=poll(slots[i])
          if code != -1:
            try: result.bytes+=collect(slots[i],code).bytes
            except CatchableError:
              if now()<deadline-0.002: inc result.failed
              stopped[i]=true
            finally: slots[i]=nil
        if slots[i]==nil and not stopped[i] and deadline-now()>0.002:
          let nonce=hexBytes(urandom(12))
          let path=if upload: "/__up?nocache=" & nonce else: "/__down?bytes=" & $o.down & "&nocache=" & nonce
          try: slots[i]=startJob(o,path,min(o.timeout,deadline-now()),if upload: "up" else: "down",payload)
          except CatchableError:
            stopped[i]=true
            if now()<deadline-0.002: inc result.failed
        if slots[i]!=nil: inc active
      if active==0:
        elapsed=now()-start
        break
      if loadedJob!=nil:
        let code=poll(loadedJob)
        if code != -1:
          try: samples.add(collect(loadedJob,code).lat)
          except CatchableError: discard
          finally: loadedJob=nil
      if loadedJob==nil and now()>=nextProbe and deadline-now()>0.002:
        nextProbe=now()+0.5
        try: loadedJob=startJob(o,"/__down?bytes=0",min(o.timeout,deadline-now()),"head")
        except CatchableError: discard
      sleep(1)
    if loadedJob!=nil:
      let code=poll(loadedJob)
      if code != -1:
        try: samples.add(collect(loadedJob,code).lat)
        except CatchableError: discard
        finally: loadedJob=nil
    if result.bytes==0: raise newException(IOError,"Zero bytes")
    result.mbps=float(result.bytes)*8/elapsed/1e6
    result.loaded=median(samples)
  finally:
    for j in slots: dispose(j)
    dispose(loadedJob)

proc main() =
  var o=Options(parallel:4,samples:20,down:10485760,up:10485760,duration:10,timeout:30,base:"https://speed.cloudflare.com")
  var i=1
  while i<=paramCount():
    let k=paramStr(i);inc i
    if k in ["--help","-h"]: echo "cfspeed-nim --parallel N --duration SEC --base-url URL --json";return
    if k in ["--json","-j"]: o.outputJson=true;continue
    if i>paramCount(): raise newException(ValueError,"Missing option")
    let v=paramStr(i);inc i
    case k
    of "--parallel","-p": o.parallel=clamp(parseInt(v),1,64)
    of "--duration","-d": o.duration=parseFloat(v)
    of "--http-timeout": o.timeout=parseFloat(v)
    of "--latency-samples": o.samples=parseInt(v)
    of "--download-size": o.down=parseSize(v)
    of "--upload-size": o.up=parseSize(v)
    of "--base-url": o.base=v
    else: raise newException(ValueError,"Unsupported option")
  if not (o.duration>0 and o.duration<=86400 and o.timeout>0 and o.timeout<=86400 and o.samples in 1..10000): raise newException(ValueError,"Invalid options")
  let u=parseUri(o.base)
  if u.scheme notin ["http","https"] or u.hostname=="" or u.username!="" or u.password!="" or u.query!="" or u.anchor!="": raise newException(ValueError,"Invalid URL")
  o.base=o.base.strip(leading=false,chars={'/'})
  o.workdir=createTempDir("cfspeed-nim-","")
  defer: removeDir(o.workdir)
  var colo=""
  var server="unknown"
  let stamp=utc(getTime()).format("yyyy-MM-dd'T'HH:mm:ss'Z'")
  try:
    let lines=request(o,"/cdn-cgi/trace",o.timeout,"trace").trace.splitLines
    for l in lines:
      if l.startsWith("colo="): colo=l[5..^1].strip
      if l.startsWith("loc="): server=l[4..^1].strip
  except CatchableError: discard
  var idle:seq[float]
  for _ in 0..<o.samples:
    try: idle.add(probe(o,o.timeout))
    except CatchableError: discard
  if idle.len==0: raise newException(IOError,"All probes failed")
  let m=median(idle)
  for x in idle.mitems: x=abs(x-m)
  let j=median(idle)
  let path=o.workdir / "upload"
  var f=open(path,fmWrite)
  try:
    var remaining=o.up
    while remaining>0:
      let b=urandom(min(remaining,65536))
      if b.len==0 or f.writeBuffer(unsafeAddr b[0],b.len)!=b.len: raise newException(IOError,"Payload failure")
      remaining-=b.len
  finally: f.close()
  let d=phase(o,false,path);let up=phase(o,true,path)
  let r = %*{"download_mbps":d.mbps,"upload_mbps":up.mbps,"latency_ms":m,"jitter_ms":j,"loaded_latency_ms":d.loaded,"upload_loaded_latency_ms":up.loaded,"colo":colo,"server":server,"timestamp":stamp,"download_bytes":d.bytes,"upload_bytes":up.bytes,"parallel_streams":o.parallel,"failed_streams":d.failed+up.failed}
  if o.outputJson: echo r.pretty
  else: echo "Download: ",d.mbps," Mbps\nUpload: ",up.mbps," Mbps\nLatency: ",m," ms"
try: main()
except CatchableError:
  stderr.writeLine("Speed test failed (check options and connectivity; explicit proxy is unsupported)")
  quit(1)
