module main

import os
import time
import json2
import strconv
import math

// Signal handler only sets a sig_atomic_t flag; cleanup runs on the main thread.
#include <signal.h>
#flag -I @VMODROOT/cfspeed_v
#include "cancel.h"
fn C.cfspeed_install_signals() int
fn C.cfspeed_cancelled() int
fn C.cfspeed_ip_family(&char) int
fn C.cfspeed_ip_equal(&char, &char) int
fn check_cancel() ! {
 if C.cfspeed_cancelled()!=0 { return error('E_CANCELLED') }
}

struct Options {
mut:
 parallel int = 4
 samples int = 20
 down int = 10485760
 up int = 10485760
 duration f64 = 10
 timeout f64 = 30
 base string = 'https://speed.cloudflare.com'
 output_json bool
 family int
 bind_address string
 http_version string
 adaptive bool
 data_cap i64
 workdir string
}
struct Job {
mut:
 p &os.Process = unsafe { nil }
 reaped bool
 stats string
 body string
 mode string
 deadline f64
 expected int
 protocol string
 bind_address string
 family int
}
struct Reply {
 bytes i64
 lat f64
 trace string
 dns f64
 connect f64
 tls f64
 ttfb f64
 protocol string
}
struct Phase {
mut:
 bytes i64
 mbps f64
 loaded f64
 failed int
 reserved i64
 peak int
}
struct Result {
 download_mbps f64
 upload_mbps f64
 latency_ms f64
 jitter_ms f64
 loaded_latency_ms f64
 upload_loaded_latency_ms f64
 colo string
 server string
 timestamp string
 download_bytes i64
 upload_bytes i64
 parallel_streams int
 failed_streams int
 dns_ms f64
 connect_ms f64
 tls_ms f64
 ttfb_ms f64
 http_version string
 download_bufferbloat_ms f64
 upload_bufferbloat_ms f64
 reserved_payload_bytes i64
 download_peak_streams int
 upload_peak_streams int
}
fn clamp_parallel(n int) int {
 if n < 1 { return 1 }
 if n > 64 { return 64 }
 return n
}
fn now() f64 { return f64(time.sys_mono_now()) / 1e9 }
fn median(v []f64) f64 {
 if v.len == 0 { return 0 }
 mut s := v.clone()
 s.sort()
 return (s[(s.len-1)/2]+s[s.len/2])/2
}
fn size_arg(raw string) !int {
 s := raw.trim_space()
 mut i := 0
 for i<s.len && s[i]>=u8(48) && s[i]<=u8(57) { i++ }
 n := strconv.parse_int(s[..i],10,64)!
 unit := s[i..].trim_space().to_upper()
 f := match unit {
 '', 'B' { i64(1) }
 'KB' { i64(1000) }
 'MB' { i64(1000000) }
 'GB' { i64(1000000000) }
 'KIB' { i64(1024) }
 'MIB' { i64(1048576) }
 'GIB' { i64(1073741824) }
 else { return error('Invalid size') }
 }
 if n<=0 || n>2147483647/f { return error('Invalid size') }
 return int(n*f)
}
fn start_job(o Options,path string,mode string,t f64,payload string,id int) !Job {
 check_cancel()!
 if t<=0 { return error('E_INVALID_CONFIG') }
 prefix := o.workdir+'/r'+id.str()
 stats := prefix+'.stats'
 body := prefix+'.body'
 mut args := ['-q','--globoff','--silent','--fail','--proto','=http,https','--noproxy','*','--max-time',math.max(t,0.001).str(),'--header','Accept-Encoding: identity','--write-out','%output{'+stats+'}%{http_code} %{size_download} %{size_upload} %{time_total} %{time_namelookup} %{time_connect} %{time_appconnect} %{time_starttransfer} %{http_version} %{local_ip} %{remote_ip}']
 if mode=='trace' { args << ['--max-filesize','65536','--output',body] }
 else {
  args << ['--output','/dev/null']
  if mode=='head' { args << '--head' }
  if mode=='down' { args << ['--max-filesize',o.down.str()] }
  if mode=='up' { args << ['--max-filesize','65536'] }
  if mode=='up' { args << ['--header','Content-Type: application/octet-stream','--data-binary','@'+payload] }
 }
 if o.family==4 { args << '--ipv4' }
 if o.family==6 { args << '--ipv6' }
 if o.bind_address!='' { args << ['--interface','host!'+o.bind_address] }
 match o.http_version {
  '1.1' { args << '--http1.1' }
  '2' { args << '--http2' }
  else {}
 }
 args << ['--',o.base+path]
 mut p := os.new_process('/usr/bin/curl')
 p.set_args(args)
 p.run()
 if p.pid<=0 { p.close(); return error('E_RESOURCE') }
 expected:=if mode=='up' { o.up } else if mode=='down' { o.down } else { 0 }
 return Job{p:p,stats:stats,body:body,mode:mode,deadline:now()+t+0.25,expected:expected,protocol:o.http_version,bind_address:o.bind_address,family:o.family}
}
fn (mut j Job) dispose() {
 if !j.reaped {
  if j.p.is_alive() { j.p.signal_kill() }
  j.p.wait()
  j.reaped=true
 }
 j.p.close()
 os.rm(j.stats) or {}
 os.rm(j.body) or {}
}
fn (mut j Job) poll() int {
 if !j.p.is_alive() { j.p.wait();j.reaped=true;return j.p.code }
 if now()>=j.deadline { j.p.signal_kill();j.p.wait();j.reaped=true;return 124 }
 return -1
}
fn (j Job) collect(code int) !Reply {
 if code==63 { return error('E_RESPONSE_LIMIT') }
 if code==18 { return error('E_RESPONSE_INVALID') }
 if code!=0 { return error('E_TRANSPORT') }
 if os.file_size(j.stats)>1024 { return error('E_RESPONSE_INVALID') }
 s := os.read_file(j.stats)!.trim_space().split(' ')
 if s.len!=11 { return error('HTTP failure') }
 c := strconv.atoi(s[0])!
 if c<200 || c>=300 { return error('E_TRANSPORT') }
 b := strconv.parse_int(s[if j.mode=='up' {2} else {1}],10,64)!
 l := strconv.atof64(s[3])!*1000
 if b<0 || !(l>=0 && l<=86401000) { return error('E_RESPONSE_INVALID') }
 if j.expected>0 && b!=i64(j.expected) { return error('E_RESPONSE_INVALID') }
 if j.mode=='trace' && os.file_size(j.body)>65536 { return error('E_RESPONSE_LIMIT') }
 tr := if j.mode=='trace' { os.read_file(j.body)! } else { '' }
 dns:=strconv.atof64(s[4])!*1000
 connect:=strconv.atof64(s[5])!*1000
 tls:=strconv.atof64(s[6])!*1000
 ttfb:=strconv.atof64(s[7])!*1000
 for v in [dns,connect,tls,ttfb] { if !(v>=0 && v<=l+1) { return error('E_RESPONSE_INVALID') } }
 if j.protocol!='' && s[8]!=j.protocol { return error('E_RESPONSE_INVALID') }
 local_family:=C.cfspeed_ip_family(s[9].str)
 remote_family:=C.cfspeed_ip_family(s[10].str)
 if local_family==0 || remote_family==0 { return error('E_RESPONSE_INVALID') }
 if j.bind_address!='' && C.cfspeed_ip_equal(s[9].str,j.bind_address.str)==0 { return error('E_RESPONSE_INVALID') }
 if j.family!=0 && (local_family!=j.family || remote_family!=j.family) { return error('E_RESPONSE_INVALID') }
 return Reply{bytes:b,lat:l,trace:tr,dns:dns,connect:connect,tls:tls,ttfb:ttfb,protocol:s[8]}
}
fn request(o Options,path string,mode string,t f64,id int) !Reply {
 mut j:=start_job(o,path,mode,t,'',id)!
 defer { j.dispose() }
 for {
  check_cancel()!
  c:=j.poll()
  if c!=-1 { return j.collect(c) }
  time.sleep(time.millisecond)
 }
 return error('Deadline')
}
fn phase(o Options,upload bool,payload string,mut sequence []int, budget i64) !Phase {
 mut slots := []Job{cap:o.parallel+1}
 mut running := []bool{len:o.parallel+1}
 mut stopped := []bool{len:o.parallel}
 // Empty slots own no process; only running slots may be accessed.
 for _ in 0..(o.parallel+1) { slots << Job{} }
 defer {
  for i in 0..slots.len { if running[i] { slots[i].dispose() } }
 }
 start:=now()
 deadline:=start+o.duration
 mut next_probe:=start+0.5
 mut values:=[]f64{}
 mut result:=Phase{}
 mut failure:='E_TRANSPORT'
 mut limit:=if o.adaptive {1} else {o.parallel}
 mut next_growth:=start+0.5
 mut window_bytes:=i64(0)
 mut previous_bytes:=i64(0)
 mut previous_failed:=0
 cost:=i64(if upload {o.up} else {o.down})
 for {
  check_cancel()!
  if o.adaptive && now()>=next_growth {
   completed:=result.bytes-window_bytes
   if result.failed>previous_failed || (previous_bytes>0 && completed<previous_bytes/2) {
    limit=if limit>1 {limit-1} else {1}
   } else if completed>0 && limit<o.parallel {
    limit++
   }
   previous_bytes=completed
   window_bytes=result.bytes
   previous_failed=result.failed
   next_growth=now()+0.5
  }
  mut active:=0
  for i in 0..o.parallel {
   if running[i] {
    code:=slots[i].poll()
    if code!=-1 {
     reply:=slots[i].collect(code) or {
      if err.msg()=='E_RESPONSE_LIMIT' || (err.msg()=='E_RESPONSE_INVALID' && failure!='E_RESPONSE_LIMIT') { failure=err.msg() }
      slots[i].dispose()
      running[i]=false
      stopped[i]=true
      if deadline-now()>0.002 { result.failed++ }
      continue
     }
     if reply.bytes>9223372036854775807-result.bytes { return error('E_ARITHMETIC') }
     result.bytes+=reply.bytes
     slots[i].dispose()
     running[i]=false
    }
   }
   if i<limit && !running[i] && !stopped[i] && deadline-now()>0.002 && (budget==0 || cost<=budget-result.reserved) {
    sequence[0] = sequence[0]+1
    id:=sequence[0]
    nonce:=o.workdir.all_after_last('/')+'-'+id.str()
    path:=if upload {'/__up?nocache='+nonce} else {'/__down?bytes='+o.down.str()+'&nocache='+nonce}
    slots[i]=start_job(o,path,if upload {'up'} else {'down'},math.min(o.timeout,deadline-now()),payload,id) or {
     stopped[i]=true
     if deadline-now()>0.002 { result.failed++ }
     continue
    }
    if cost>9223372036854775807-result.reserved { slots[i].dispose(); return error('E_ARITHMETIC') }
    result.reserved+=cost
    running[i]=true
   }
   if running[i] { active++ }
  }
  if active>result.peak { result.peak=active }
  if active==0 {
   if running[o.parallel] {
    slots[o.parallel].dispose()
    running[o.parallel]=false
   }
   break
  }
  pi:=o.parallel
  if running[pi] {
   c:=slots[pi].poll()
   if c!=-1 {
    if r:=slots[pi].collect(c) { values<<r.lat }
    slots[pi].dispose()
    running[pi]=false
   }
  }
  if !running[pi] && now()>=next_probe && deadline-now()>0.002 {
   next_probe=now()+0.5
   sequence[0] = sequence[0]+1
   if j:=start_job(o,'/__down?bytes=0','head',math.min(o.timeout,deadline-now()),'',sequence[0]) {
    slots[pi]=j
    running[pi]=true
   }
  }
  time.sleep(time.millisecond)
 }
 if result.bytes<=0 { return error(failure) }
 elapsed:=now()-start
 if !(elapsed>0 && elapsed<=86401000) { return error('E_INVALID_RESULT') }
 result.mbps=f64(result.bytes)*8/elapsed/1e6
 if !(result.mbps>=0 && result.mbps<=1.7976931348623157e308) { return error('E_INVALID_RESULT') }
 result.loaded=median(values)
 return result
}
fn run(args []string, mut stage []string) ! {
 stage[0]='config'
 mut o:=Options{}
 mut i:=1
 for i<args.len {
  k:=args[i];i++
  check_cancel()!
  if k=='--help' || k=='-h' { println('cfspeed-v --parallel N --duration SEC --base-url URL --ipv4|--ipv6 --source-ip IP --http-version 1.1|2 --json');return }
  if k=='--adaptive' { o.adaptive=true;continue }
  if k=='--json' || k=='-j' { o.output_json=true;continue }
  if k=='--ipv4' || k=='--ipv6' {
   family:=if k=='--ipv4' {4} else {6}
   if o.family!=0 && o.family!=family { return error('Invalid options') }
   o.family=family
   continue
  }
  if i>=args.len { return error('Missing option') }
  v:=args[i];i++
  match k {
   '--parallel','-p' { n:=strconv.atoi(v) or { return error('Invalid options') }; o.parallel=clamp_parallel(n) }
   '--duration','-d' { o.duration=strconv.atof64(v) or { return error('Invalid options') } }
   '--http-timeout' { o.timeout=strconv.atof64(v) or { return error('Invalid options') } }
   '--latency-samples' { o.samples=strconv.atoi(v) or { return error('Invalid options') } }
   '--download-size' { o.down=size_arg(v) or { return error('Invalid size') } }
   '--upload-size' { o.up=size_arg(v) or { return error('Invalid size') } }
   '--base-url' { o.base=v }
   '--data-cap' { n:=size_arg(v) or { return error('Invalid size') }; o.data_cap=i64(n) }
   '--source-ip' { if v=='' { return error('Invalid options') }; o.bind_address=v }
   '--http-version' { if v=='' { return error('Invalid options') }; o.http_version=v }
   else { return error('Unsupported option') }
  }
 }
 if o.http_version!='' && o.http_version!='1.1' && o.http_version!='2' { return error('Invalid options') }
 if o.bind_address!='' {
  family:=C.cfspeed_ip_family(o.bind_address.str)
  if family==0 || (o.family!=0 && family!=o.family) { return error('Invalid options') }
 }
 if o.data_cap>0 && o.data_cap<i64(o.down)+i64(o.up) { return error('Invalid options') }
 if o.up>268435456 { return error('Invalid size') }
 if !(o.duration>0 && o.duration<=86400 && o.timeout>0 && o.timeout<=86400 && o.samples>=1 && o.samples<=10000) { return error('Invalid options') }
 if !(o.base.starts_with('http://') || o.base.starts_with('https://')) || o.base.contains_any('@?# \r\n\t') { return error('Invalid URL') }
 scheme_len:=if o.base.starts_with('https://') {8} else {7}
 if o.base[scheme_len..].split('/')[0].len==0 || o.base.bytes().any(it<=32 || it==127) { return error('Invalid URL') }
 o.base=o.base.trim_right('/')
 stage[0]='setup'
 tmp:=os.exec_opt(['mktemp', '-d', '/tmp/cfspeed-v-XXXXXXXX'])!
 if tmp.exit_code!=0 { return error('Temporary directory failure') }
 o.workdir=tmp.output.trim_space()
 defer { os.rmdir_all(o.workdir) or {} }
 payload:=o.workdir+'/upload'
 mut generator:=os.new_process('/usr/bin/dd')
 generator.set_args(['if=/dev/urandom','of='+payload,'bs=64K','count='+o.up.str(),'iflag=count_bytes,fullblock','status=none'])
 generator.run()
 if generator.pid<=0 { generator.close(); return error('E_RESOURCE') }
 for generator.is_alive() {
  if C.cfspeed_cancelled()!=0 {
   generator.signal_kill()
   generator.wait()
   generator.close()
   return error('E_CANCELLED')
  }
  time.sleep(time.millisecond)
 }
 generator.wait()
 generator_code:=generator.code
 generator.close()
 check_cancel()!
 if generator_code!=0 || os.file_size(payload)!=u64(o.up) { return error('Random failure') }
 stamp:=time.utc().format_rfc3339()
 mut colo:=''
 mut server:='unknown'
 mut seq:=[1]
 stage[0]='discovery'
 if r:=request(o,'/cdn-cgi/trace','trace',o.timeout,seq[0]) {
  for l in r.trace.split_into_lines() {
   if l.starts_with('colo=') { colo=l[5..].trim_space() }
   if l.starts_with('loc=') { server=l[4..].trim_space() }
  }
 }
 if (colo.len<3 || colo.len>4) || !colo.bytes().all(it>=65 && it<=90) || server.len!=2 || !server.bytes().all(it>=65 && it<=90) {
  colo=''
  server='unknown'
  eprintln('cfspeed WARN W_DISCOVERY_INVALID port=v phase=discovery reason=invalid_or_missing_identifier')
 }
 stage[0]='latency'
 mut idle:=[]f64{}
 mut dns:=[]f64{}
 mut connect:=[]f64{}
 mut tls:=[]f64{}
 mut ttfb:=[]f64{}
 mut protocol:=''
 for _ in 0..o.samples {
  check_cancel()!
  seq[0]++
  if r:=request(o,'/__down?bytes=0','head',o.timeout,seq[0]) { idle<<r.lat;dns<<r.dns;connect<<r.connect;tls<<r.tls;ttfb<<r.ttfb;protocol=r.protocol }
 }
 check_cancel()!
 if idle.len==0 { return error('No probes') }
 m:=median(idle)
 j:=median(idle.map(math.abs(it-m)))
 stage[0]='download'
 d:=phase(o,false,payload,mut seq,if o.data_cap>0 {o.data_cap-i64(o.up)} else {i64(0)})!
 stage[0]='upload'
 u:=phase(o,true,payload,mut seq,if o.data_cap>0 {o.data_cap-d.reserved} else {i64(0)})!
 check_cancel()!
 if u.reserved>9223372036854775807-d.reserved { return error('E_ARITHMETIC') }
 if d.failed+u.failed>0 { eprintln('cfspeed WARN W_PARTIAL_WORKERS port=v phase=transfer count='+(d.failed+u.failed).str()) }
 r:=Result{download_mbps:d.mbps,upload_mbps:u.mbps,latency_ms:m,jitter_ms:j,loaded_latency_ms:d.loaded,upload_loaded_latency_ms:u.loaded,colo:colo,server:server,timestamp:stamp,download_bytes:d.bytes,upload_bytes:u.bytes,parallel_streams:o.parallel,failed_streams:d.failed+u.failed,dns_ms:median(dns),connect_ms:median(connect),tls_ms:median(tls),ttfb_ms:median(ttfb),http_version:protocol,download_bufferbloat_ms:if d.loaded>0 {math.max(0,d.loaded-m)} else {0},upload_bufferbloat_ms:if u.loaded>0 {math.max(0,u.loaded-m)} else {0},reserved_payload_bytes:d.reserved+u.reserved,download_peak_streams:d.peak,upload_peak_streams:u.peak}
 if o.output_json { println(json2.encode(r, escape_unicode: true)) }
 else { println('Download: '+d.mbps.str()+' Mbps\nUpload: '+u.mbps.str()+' Mbps\nLatency: '+m.str()+' ms') }
}
fn main() {
 if C.cfspeed_install_signals()!=0 { eprintln('cfspeed ERROR E_RESOURCE port=v phase=setup reason=signal_setup'); exit(1) }
 mut stage:=['setup']
 run(os.args, mut stage) or {
  code:=match err.msg() {
   'E_CANCELLED' { 'E_CANCELLED' }
   'E_ARITHMETIC' { 'E_ARITHMETIC' }
   'E_INVALID_RESULT' { 'E_INVALID_RESULT' }
   'E_RESPONSE_INVALID' { 'E_RESPONSE_INVALID' }
   'E_RESPONSE_LIMIT' { 'E_RESPONSE_LIMIT' }
   'Invalid options','Invalid URL','Missing option','Unsupported option','Invalid size' { 'E_INVALID_CONFIG' }
   'Temporary directory failure','Random failure','E_RESOURCE' { 'E_RESOURCE' }
   'Zero bytes','No probes','HTTP failure','E_TRANSPORT' { 'E_TRANSPORT' }
   else { 'E_UNEXPECTED' }
  }
  eprintln('cfspeed ERROR '+code+' port=v phase='+stage[0]+' reason=operation_failed')
  exit(1)
 }
}
