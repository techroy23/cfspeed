package main

import "core:os"
import "core:fmt"
import "core:time"
import "core:strings"
import "core:strconv"
import "core:encoding/json"

Options :: struct {
 parallel, samples, down, up: int,
 duration, timeout: f64,
 base, workdir: string,
 output_json: bool,
}
Job :: struct {
 process: os.Process,
 stats, body, mode: string,
 deadline: f64,
 active: bool,
}
Reply :: struct {bytes: i64, lat: f64, trace: string}
Phase :: struct {bytes: i64, mbps, loaded: f64, failed: int}
Result :: struct {
 download_mbps, upload_mbps, latency_ms, jitter_ms, loaded_latency_ms, upload_loaded_latency_ms: f64,
 colo, server, timestamp: string,
 download_bytes, upload_bytes: i64,
 parallel_streams, failed_streams: int,
}
origin: time.Tick
sequence: int

now :: proc() -> f64 { return time.duration_seconds(time.tick_diff(origin,time.tick_now())) }
die :: proc() { fmt.eprintln("Speed test failed (check options and connectivity; explicit proxy is unsupported)"); os.exit(1) }
median :: proc(a: []f64) -> f64 {
 if len(a)==0 { return 0 }
 for i in 1..<len(a) {
  x:=a[i]; j:=i
  for j>0 && a[j-1]>x { a[j]=a[j-1];j-=1 }
  a[j]=x
 }
 return (a[(len(a)-1)/2]+a[len(a)/2])/2
}
size_arg :: proc(s: string) -> (int,bool) {
 s:=strings.trim_space(s)
 i:=0
 for i<len(s) && s[i]>='0' && s[i]<='9' { i+=1 }
 n,ok:=strconv.parse_i64(s[:i],10)
 if !ok || n<=0 { return 0,false }
 u:=strings.trim_space(s[i:])
 factor:i64
 switch u {
 case "B","b":factor=1
 case "KB","kb":factor=1000
 case "MB","mb":factor=1000000
 case "GB","gb":factor=1000000000
 case "KiB","KIB","kib":factor=1024
 case "MiB","MIB","mib":factor=1048576
 case "GiB","GIB","gib":factor=1073741824
 case: return 0,false
 }
 if n>2147483647/factor { return 0,false }
 return int(n*factor),true
}
start_job :: proc(o: ^Options,path,mode: string,t:f64,payload:string="") -> (Job,bool) {
 if t<=0 { return {},false }
 sequence+=1
 stats:=fmt.aprintf("%s/r%d.stats",o.workdir,sequence)
 body:=fmt.aprintf("%s/r%d.body",o.workdir,sequence)
 timeout:=fmt.aprintf("%.6f",max(t,0.001))
 url:=fmt.aprintf("%s%s",o.base,path)
 defer delete(timeout);defer delete(url)
 args: [dynamic]string
 defer delete(args)
 append(&args,"/bin/sh","-c","output=$1; shift; exec /usr/bin/curl \"$@\" > \"$output\"","cfspeed-curl",stats,"-q","--globoff","--silent","--fail","--proto","=http,https","--noproxy","*","--max-time",timeout,"--header","Accept-Encoding: identity","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}")
 if mode=="trace" { append(&args,"--max-filesize","65536","--output",body) }
 else {
  append(&args,"--output","/dev/null")
  if mode=="head" { append(&args,"--head") }
 }
 data_arg:=fmt.aprintf("@%s",payload)
 defer delete(data_arg)
 if mode=="up" { append(&args,"--header","Content-Type: application/octet-stream","--data-binary",data_arg) }
 append(&args,url)
 p,err:=os.process_start({command=args[:]})
 if err!=nil { delete(stats);delete(body);return {},false }
 return Job{process=p,stats=stats,body=body,mode=mode,deadline=now()+t+0.25,active=true},true
}
poll :: proc(j:^Job) -> int {
 state,err:=os.process_wait(j.process,0)
 if err==nil && state.exited {
  j.active=false
  return state.exit_code if state.success else 1
 }
 if now()>=j.deadline {
  _=os.process_kill(j.process)
  _,_=os.process_wait(j.process)
  j.active=false
  return 124
 }
 return -1
}
dispose :: proc(j:^Job) {
 if j.active { _=os.process_kill(j.process);_,_=os.process_wait(j.process) }
 if len(j.stats)>0 { _=os.remove(j.stats);delete(j.stats) }
 if len(j.body)>0 { _=os.remove(j.body);delete(j.body) }
 j^={}
}
collect :: proc(j:^Job,code:int) -> (Reply,bool) {
 if code!=0 { return {},false }
 data,err:=os.read_entire_file(j.stats,context.allocator)
 if err!=nil { return {},false }
 defer delete(data)
 a:=strings.split(strings.trim_space(string(data))," ")
 defer delete(a)
 if len(a)!=4 { return {},false }
 c,ok:=strconv.parse_int(a[0],10)
 if !ok || c<200 || c>=300 { return {},false }
 idx:=2 if j.mode=="up" else 1
 b,bok:=strconv.parse_i64(a[idx],10)
 l,lok:=strconv.parse_f64(a[3])
 if !bok || !lok { return {},false }
 r:=Reply{bytes=b,lat=l*1000}
 if j.mode=="trace" {
  trace,e:=os.read_entire_file(j.body,context.allocator)
  if e!=nil { return {},false }
  if len(trace)>65536 { delete(trace);return {},false }
  r.trace=string(trace)
 }
 return r,true
}
request :: proc(o:^Options,path,mode:string,t:f64) -> (Reply,bool) {
 j,ok:=start_job(o,path,mode,t)
 if !ok { return {},false }
 defer dispose(&j)
 for {
  code:=poll(&j)
  if code!=-1 { return collect(&j,code) }
  time.sleep(time.Millisecond)
 }
}
phase :: proc(o:^Options,upload:bool,payload:string) -> (Phase,bool) {
 slots:[65]Job
 stopped:[64]bool
 defer { for i in 0..=o.parallel { dispose(&slots[i]) } }
 start:=now();deadline:=start+o.duration;next_probe:=start+0.5
 r:Phase
 samples:[dynamic]f64
 defer delete(samples)
 for {
  active:=0
  for i in 0..<o.parallel {
   j:=&slots[i]
   if j.active {
    code:=poll(j)
    if code!=-1 {
     reply,ok:=collect(j,code)
     if ok { r.bytes+=reply.bytes } else {
      stopped[i]=true
      if deadline-now()>0.002 { r.failed+=1 }
     }
     dispose(j)
    }
   }
   if !j.active && !stopped[i] && deadline-now()>0.002 {
    path:=fmt.aprintf("/__up?nocache=%s-%d",o.workdir,sequence+1) if upload else fmt.aprintf("/__down?bytes=%d&nocache=%s-%d",o.down,o.workdir,sequence+1)
    // workdir is generated by mkdtemp; slashes in a query parameter are legal.
    new_job,ok:=start_job(o,path,"up" if upload else "down",min(o.timeout,deadline-now()),payload)
    delete(path)
    if ok { j^=new_job } else {
     stopped[i]=true
     if deadline-now()>0.002 { r.failed+=1 }
    }
   }
   if j.active { active+=1 }
  }
  if active==0 { break }
  p:=&slots[o.parallel]
  if p.active {
   c:=poll(p)
   if c!=-1 {
    q,ok:=collect(p,c)
    if ok { append(&samples,q.lat) }
    dispose(p)
   }
  }
  if !p.active && now()>=next_probe && deadline-now()>0.002 {
   next_probe=now()+0.5
   q,ok:=start_job(o,"/__down?bytes=0","head",min(o.timeout,deadline-now()))
   if ok { p^=q }
  }
  time.sleep(time.Millisecond)
 }
 if r.bytes<=0 { return {},false }
 r.mbps=f64(r.bytes)*8/(now()-start)/1e6
 r.loaded=median(samples[:])
 return r,true
}
main :: proc() {
 origin=time.tick_now()
 o:=Options{parallel=4,samples=20,down=10485760,up=10485760,duration=10,timeout=30,base="https://speed.cloudflare.com"}
 i:=1
 for i<len(os.args) {
  k:=os.args[i];i+=1
  if k=="--help" || k=="-h" { fmt.println("cfspeed-odin --parallel N --duration SEC --base-url URL --json");return }
  if k=="--json" || k=="-j" { o.output_json=true;continue }
  if i>=len(os.args) { die();return }
  v:=os.args[i];i+=1
  ok:=true
  switch k {
  case "--parallel","-p": o.parallel,ok=strconv.parse_int(v,10);o.parallel=clamp(o.parallel,1,64)
  case "--duration","-d": o.duration,ok=strconv.parse_f64(v)
  case "--http-timeout": o.timeout,ok=strconv.parse_f64(v)
  case "--latency-samples": o.samples,ok=strconv.parse_int(v,10)
  case "--download-size": o.down,ok=size_arg(v)
  case "--upload-size": o.up,ok=size_arg(v)
  case "--base-url": o.base=v
  case: ok=false
  }
  if !ok { die();return }
 }
 if !(o.duration>0 && o.duration<=86400 && o.timeout>0 && o.timeout<=86400 && o.samples>=1 && o.samples<=10000) || !(strings.has_prefix(o.base,"http://")||strings.has_prefix(o.base,"https://")) || strings.contains_any(o.base,"@?# \t\r\n") { die();return }
 o.base=strings.trim_right(o.base,"/")
 if !run(&o) { die() }
}
run :: proc(o:^Options) -> bool {
 dir,err:=os.make_directory_temp("/tmp","cfspeed-odin-",context.allocator)
 if err!=nil { fmt.eprintln("Unable to create private temporary directory");return false }
 o.workdir=dir
 defer { _=os.remove(dir);delete(dir) }
 payload:=fmt.aprintf("%s/upload",dir)
 defer { _=os.remove(payload);delete(payload) }
 date,out,stderr,date_err:=os.process_exec({command={"/usr/bin/date","-u","+%Y-%m-%dT%H:%M:%SZ"}},context.allocator)
 defer delete(out);defer delete(stderr)
 if date_err!=nil || date.exit_code!=0 { fmt.eprintln("UTC timestamp creation failed");return false }
 stamp:=strings.trim_space(string(out))
 colo,server:="","unknown"
 trace,ok:=request(o,"/cdn-cgi/trace","trace",o.timeout)
 defer { if len(trace.trace)>0 { delete(trace.trace) } }
 if ok {
  ls:=strings.split_lines(trace.trace)
  defer delete(ls)
  for l in ls {
   if strings.has_prefix(l,"colo=") { colo=strings.trim_space(l[5:]) }
   if strings.has_prefix(l,"loc=") { server=strings.trim_space(l[4:]) }
  }
 }
 idle:[dynamic]f64
 defer delete(idle)
 for _ in 0..<o.samples {
  q,success:=request(o,"/__down?bytes=0","head",o.timeout)
  if success { append(&idle,q.lat) }
 }
 if len(idle)==0 { fmt.eprintln("All idle latency requests failed");return false }
 m:=median(idle[:])
 for &v in idle { v=abs(v-m) }
 j:=median(idle[:])
 of_arg:=fmt.aprintf("of=%s",payload);defer delete(of_arg)
 count_arg:=fmt.aprintf("count=%d",o.up);defer delete(count_arg)
 dd,ddout,dderr,dd_error:=os.process_exec({command={"/usr/bin/dd","if=/dev/urandom",of_arg,"bs=64K",count_arg,"iflag=count_bytes,fullblock","status=none"}},context.allocator)
 defer delete(ddout);defer delete(dderr)
 if dd_error!=nil || dd.exit_code!=0 { fmt.eprintln("Random upload payload creation failed");return false }
 d,dok:=phase(o,false,payload)
 if !dok { fmt.eprintln("Download phase returned no successful bytes");return false }
 u,uok:=phase(o,true,payload)
 if !uok { fmt.eprintln("Upload phase returned no successful bytes");return false }
 r:=Result{download_mbps=d.mbps,upload_mbps=u.mbps,latency_ms=m,jitter_ms=j,loaded_latency_ms=d.loaded,upload_loaded_latency_ms=u.loaded,colo=colo,server=server,timestamp=stamp,download_bytes=d.bytes,upload_bytes=u.bytes,parallel_streams=o.parallel,failed_streams=d.failed+u.failed}
 if o.output_json {
  b,e:=json.marshal(r)
  if e!=nil { return false }
  defer delete(b)
  fmt.println(string(b))
 } else { fmt.printf("Download: %.2f Mbps\nUpload: %.2f Mbps\nLatency: %.2f ms\n",d.mbps,u.mbps,m) }
 return true
}
