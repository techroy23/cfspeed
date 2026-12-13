import std/[os, osproc, strutils, times, monotimes, algorithm, json, sysrand, uri]

type
  Options = object
    parallel, samples, down, up: int
    duration, timeout: float
    base: string
    outputJson: bool
  Worker = object
    o: Options
    deadline: float
    upload: bool
    payload: string
    bytes: int64
    failed: int
  Loaded = object
    o: Options
    deadline: float
    value: float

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
proc runCurl(o: Options, path: string, timeout: float, mode: string, payload = ""): string =
  if timeout <= 0: raise newException(IOError, "Deadline")
  var args = @["-q", "--silent", "--fail", "--proto", "=http,https", "--noproxy", "*", "--proxy", "", "--max-time", formatFloat(max(timeout,0.001),ffDecimal,6), "--header", "Accept-Encoding: identity"]
  if mode == "trace":
    args.add(@["--max-filesize","65536","--write-out","\n%{http_code}"])
  else:
    args.add(@["--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}"])
    if mode == "head": args.add("--head")
    if mode == "up": args.add(@["--header","Content-Type: application/octet-stream","--data-binary","@" & payload])
  args.add(o.base & path)
  let p = startProcess("curl",args=args,options={poUsePath,poStdErrToStdOut})
  try:
    let (output, code) = p.readLines()
    if code != 0: raise newException(IOError, "HTTP failure")
    result = output.join("\n").strip
  finally: p.close()
proc transfer(o: Options, path: string, t: float, mode: string, payload = ""): tuple[bytes:int64,lat:float] =
  let v = runCurl(o,path,t,mode,payload).splitWhitespace
  if v.len != 4 or parseInt(v[0]) notin 200..299: raise newException(IOError,"HTTP failure")
  (parseBiggestInt(v[if mode == "up": 2 else: 1]),parseFloat(v[3])*1000)
proc probe(o: Options, t: float): float = transfer(o,"/__down?bytes=0",t,"head").lat
proc worker(w: ptr Worker) {.thread.} =
  while w.deadline-now() > 0.002:
    try:
      let nonce = hexBytes(urandom(12))
      let path = if w.upload: "/__up?nocache=" & nonce else: "/__down?bytes=" & $w.o.down & "&nocache=" & nonce
      let r = transfer(w.o,path,min(w.o.timeout,w.deadline-now()),if w.upload: "up" else: "down",w.payload)
      w.bytes += r.bytes
    except CatchableError:
      if w.deadline-now() > 0.002: w.failed=1
      break
proc loaded(p: ptr Loaded) {.thread.} =
  var samples: seq[float]
  while p.deadline-now() > 0.5:
    sleep(500)
    let remain=p.deadline-now()
    if remain<=0: break
    try: samples.add(probe(p.o,min(remain,p.o.timeout)))
    except CatchableError: discard
  p.value=median(samples)
proc phase(o: Options, upload: bool, payload: string): tuple[bytes:int64,mbps,loaded:float,failed:int] =
  var states: array[64,Worker]
  var threads: array[64,Thread[ptr Worker]]
  var pt: Thread[ptr Loaded]
  let start=now()
  let deadline=start+o.duration
  var p=Loaded(o:o,deadline:deadline)
  createThread(pt,loaded,addr p)
  var count=0
  try:
    for i in 0..<o.parallel:
      states[i]=Worker(o:o,deadline:deadline,upload:upload,payload:payload)
      createThread(threads[i],worker,addr states[i])
      inc count
  finally:
    for i in 0..<count: joinThread(threads[i])
    let elapsed=now()-start
    joinThread(pt)
    for i in 0..<count:
      result.bytes+=states[i].bytes
      result.failed+=states[i].failed
    result.mbps=float(result.bytes)*8/elapsed/1e6
    result.loaded=p.value
  if result.bytes==0: raise newException(IOError,"Zero bytes")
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
  var colo=""
  var server="unknown"
  let stamp=utc(getTime()).format("yyyy-MM-dd'T'HH:mm:ss'Z'")
  try:
    let lines=runCurl(o,"/cdn-cgi/trace",o.timeout,"trace").splitLines
    if lines.len>0 and parseInt(lines[^1]) in 200..299:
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
  let payload=getTempDir() / ("cfspeed-nim-" & hexBytes(urandom(16)))
  createDir(payload)
  defer: removeDir(payload)
  let path=payload / "upload"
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
