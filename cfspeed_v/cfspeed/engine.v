module cfspeed

import os
import time
import strconv
import math

#flag -I @VMODROOT
#include "cancel.h"
fn C.cfspeed_ip_family(&char) int
fn C.cfspeed_ip_equal(&char, &char) int
fn C.cfspeed_resource_preflight() int
fn C.cfspeed_make_workdir(&char, int) int
fn C.cfspeed_payload_spawn(&char, int) int
fn C.cfspeed_payload_poll(int) int
fn C.cfspeed_payload_stop(int)
fn C.cfspeed_payload_valid(&char, int) int
fn C.cfspeed_curl_spawn(voidptr, int, &char) int
fn C.cfspeed_child_poll(int) int
fn C.cfspeed_file_size(&char) i64
fn check_cancel(cancelled fn () bool) ! {
 if cancelled() { return error('E_CANCELLED') }
}

pub struct Options {
pub mut:
 parallel int = 4
 samples int = 20
 down int = 10485760
 up int = 10485760
 duration f64 = 10
 timeout f64 = 30
 base string = 'https://speed.cloudflare.com'
 family int
 bind_address string
 http_version string
 adaptive bool
 data_cap i64
mut:
 workdir string
}
struct Job {
mut:
 pid int
 stats string
 body string
 mode string
 deadline f64
 phase_limited int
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
pub struct Result {
pub:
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
pub fn clamp_parallel(n int) int {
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
pub fn size_arg(raw string) !int {
 s := raw.trim_space()
 mut i := 0
 for i<s.len && s[i]>=u8(48) && s[i]<=u8(57) { i++ }
 if i==0 { return error('Invalid size') }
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
// curl accepts decimal seconds; round upward to the next millisecond rather than
// rounding a positive remaining phase budget to zero (curl treats zero as unlimited).
fn curl_timeout_arg(seconds f64) string {
 milliseconds:=i64(math.ceil(math.max(seconds,0.001)*1000))
 return '${milliseconds/1000}.${(milliseconds%1000):03d}'
}
fn start_job(o Options,path string,mode string,t f64,payload string,id int,cancelled fn () bool,phase_limited bool) !Job {
 check_cancel(cancelled)!
 if t<=0 { return error('E_INVALID_CONFIG') }
 prefix := o.workdir+'/r'+id.str()
 stats := prefix+'.stats'
 body := prefix+'.body'
 mut args := ['-q','--globoff','--silent','--fail','--proto','=http,https','--noproxy','*','--proxy','','--max-time',curl_timeout_arg(t),'--header','Accept-Encoding: identity','--write-out','%{http_code} %{size_download} %{size_upload} %{time_total} %{time_namelookup} %{time_connect} %{time_appconnect} %{time_starttransfer} %{http_version} %{local_ip} %{remote_ip}']
 if mode=='trace' { args << ['--max-filesize','65536','--output',body] }
 else {
  args << ['--output','/dev/null']
  if mode=='head' { args << '--head' }
  if mode=='down' { args << ['--max-filesize',o.down.str()] }
  if mode=='up' { args << ['--max-filesize','65536'] }
  if mode=='up' { args << ['--header','Content-Type: application/octet-stream','--request','POST','--upload-file',payload] }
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
 launch_deadline:=now()+t+0.25
 mut argv := []&char{cap:args.len}
 for arg in args { argv << arg.str }
 pid:=C.cfspeed_curl_spawn(argv.data,argv.len,stats.str)
 if pid<=0 { return error('E_RESOURCE_SPAWN') }
 expected:=if mode=='up' { o.up } else if mode=='down' { o.down } else { 0 }
 return Job{pid:pid,stats:stats,body:body,mode:mode,deadline:launch_deadline,phase_limited:if phase_limited { 1 } else { 0 },expected:expected,protocol:o.http_version,bind_address:o.bind_address,family:o.family}
}
fn (mut j Job) dispose() {
 if j.pid>0 {
  C.cfspeed_payload_stop(j.pid)
 }
 j.pid=0
 if j.stats!='' { os.rm(j.stats) or {} }
 if j.body!='' { os.rm(j.body) or {} }
}
fn (mut j Job) poll() int {
 if j.pid<=0 { return 127 }
 code:=C.cfspeed_child_poll(j.pid)
 if code!=-1 {
  j.pid=0
  return code
 }
 if now()>=j.deadline {
  C.cfspeed_payload_stop(j.pid)
  j.pid=0
  return 124
 }
 return -1
}
fn (j Job) collect(code int) !Reply {
 if code==63 { return error('E_RESPONSE_LIMIT') }
 if code==18 { return error('E_RESPONSE_INVALID') }
 if code==2 { return error('E_RESOURCE_CURL_INIT') }
 if code==23 { return error('E_RESOURCE_CURL_WRITE') }
 if code==26 { return error('E_RESOURCE_CURL_READ') }
 if code==27 { return error('E_RESOURCE_CURL_MEMORY') }
 if code==127 { return error('E_RESOURCE_WAIT') }
 if code!=0 { return error('E_TRANSPORT') }
 stats_size:=C.cfspeed_file_size(j.stats.str)
 if stats_size<0 { return error('E_RESOURCE_STATS_MISSING') }
 if stats_size==0 { return error('E_RESOURCE_STATS_EMPTY') }
 if stats_size>1024 { return error('E_RESPONSE_INVALID') }
 stats_text:=os.read_file(j.stats) or { return error('E_RESOURCE_STATS_READ') }
 s := stats_text.trim_space().split(' ')
 if s.len!=11 { return error('E_RESPONSE_INVALID') }
 c := strconv.atoi(s[0]) or { return error('E_RESPONSE_INVALID') }
 if c<200 || c>=300 { return error('E_TRANSPORT') }
 down_bytes:=strconv.parse_int(s[1],10,64) or { return error('E_RESPONSE_INVALID') }
 up_bytes:=strconv.parse_int(s[2],10,64) or { return error('E_RESPONSE_INVALID') }
 if down_bytes<0 || up_bytes<0 || (j.mode!='up' && up_bytes!=0) || (j.mode=='up' && down_bytes>65536) { return error('E_RESPONSE_INVALID') }
 b:=if j.mode=='up' {up_bytes} else {down_bytes}
 l := (strconv.atof64(s[3]) or { return error('E_RESPONSE_INVALID') })*1000
 if b<0 || !(l>=0 && l<=86401000) { return error('E_RESPONSE_INVALID') }
 if j.expected>0 && b!=i64(j.expected) { return error('E_RESPONSE_INVALID') }
 if j.mode=='head' && b!=0 { return error('E_RESPONSE_INVALID') }
 if j.mode=='trace' {
  body_size:=C.cfspeed_file_size(j.body.str)
  if down_bytes>65536 || body_size>65536 { return error('E_RESPONSE_LIMIT') }
  if body_size<0 || body_size!=down_bytes { return error('E_RESPONSE_INVALID') }
 }
 tr := if j.mode=='trace' { os.read_file(j.body)! } else { '' }
 dns:=(strconv.atof64(s[4]) or { return error('E_RESPONSE_INVALID') })*1000
 connect:=(strconv.atof64(s[5]) or { return error('E_RESPONSE_INVALID') })*1000
 tls:=(strconv.atof64(s[6]) or { return error('E_RESPONSE_INVALID') })*1000
 ttfb:=(strconv.atof64(s[7]) or { return error('E_RESPONSE_INVALID') })*1000
 for v in [dns,connect,tls,ttfb] { if !(v>=0 && v<=l+1) { return error('E_RESPONSE_INVALID') } }
 if dns>connect+1 || connect>ttfb+1 || tls>ttfb+1 || (tls>0 && tls+1<connect) { return error('E_RESPONSE_INVALID') }
 if s[8] !in ['1.0','1.1','2','3'] { return error('E_RESPONSE_INVALID') }
 if j.protocol!='' && s[8]!=j.protocol { return error('E_RESPONSE_INVALID') }
 local_family:=C.cfspeed_ip_family(s[9].str)
 remote_family:=C.cfspeed_ip_family(s[10].str)
 if local_family==0 || remote_family==0 { return error('E_RESPONSE_INVALID') }
 if j.bind_address!='' && C.cfspeed_ip_equal(s[9].str,j.bind_address.str)==0 { return error('E_RESPONSE_INVALID') }
 if j.family!=0 && (local_family!=j.family || remote_family!=j.family) { return error('E_RESPONSE_INVALID') }
 return Reply{bytes:b,lat:l,trace:tr,dns:dns,connect:connect,tls:tls,ttfb:ttfb,protocol:s[8]}
}
fn request(o Options,path string,mode string,t f64,id int,cancelled fn () bool) !Reply {
 mut j:=start_job(o,path,mode,t,'',id,cancelled,false)!
 defer { j.dispose() }
 for {
  check_cancel(cancelled)!
  c:=j.poll()
  if c!=-1 { return j.collect(c) }
  time.sleep(time.millisecond)
 }
 return error('Deadline')
}
fn phase(o Options,upload bool,payload string,mut sequence []int, budget i64,cancelled fn () bool) !Phase {
 // Fixed capacity and explicit ownership: positive PID means a live, unreaped child.
 // No parallel boolean arrays or pointer-backed slot lifecycle state.
 if o.parallel<1 || o.parallel>64 { return error('Invalid options') }
 mut slots := [65]Job{}
 mut stopped := [64]u8{}
 defer {
  for i in 0..(o.parallel+1) { if slots[i].pid>0 { slots[i].dispose() } }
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
  check_cancel(cancelled)!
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
   if slots[i].pid>0 {
    code:=slots[i].poll()
    if code!=-1 {
     reply:=slots[i].collect(code) or {
      if error_code(err.msg())=='E_RESOURCE' { return err }
      if err.msg()=='E_RESPONSE_LIMIT' || (err.msg()=='E_RESPONSE_INVALID' && failure!='E_RESPONSE_LIMIT') { failure=err.msg() }
      phase_deadline:=slots[i].phase_limited==1
      slots[i].dispose()
      stopped[i]=1
      if !((code==28 || code==124) && phase_deadline) { result.failed++ }
      continue
     }
     if reply.bytes>9223372036854775807-result.bytes { return error('E_ARITHMETIC') }
     result.bytes+=reply.bytes
     slots[i].dispose()
    }
   }
   if i<limit && slots[i].pid==0 && stopped[i]==0 && deadline-now()>0.002 && (budget==0 || cost<=budget-result.reserved) {
    if sequence[0]>=2147483647 { return error('E_ARITHMETIC') }
    sequence[0] = sequence[0]+1
    id:=sequence[0]
    nonce:=o.workdir.all_after_last('/')+'-'+id.str()
    path:=if upload {'/__up?nocache='+nonce} else {'/__down?bytes='+o.down.str()+'&nocache='+nonce}
    remaining:=deadline-now()
    if remaining<=0.002 { continue }
    slots[i]=start_job(o,path,if upload {'up'} else {'down'},math.min(o.timeout,remaining),payload,id,cancelled,remaining<=o.timeout) or {
     if error_code(err.msg())=='E_RESOURCE' { return err }
     if err.msg()=='E_CANCELLED' { return err }
     stopped[i]=1
     if deadline-now()>0.002 { result.failed++ }
     continue
    }
    if cost>9223372036854775807-result.reserved { slots[i].dispose(); return error('E_ARITHMETIC') }
    result.reserved+=cost
   }
   if slots[i].pid>0 { active++ }
  }
  if active>result.peak { result.peak=active }
  if active==0 {
   if slots[o.parallel].pid>0 { slots[o.parallel].dispose() }
   break
  }
  pi:=o.parallel
  if slots[pi].pid>0 {
   c:=slots[pi].poll()
   if c!=-1 {
    if r:=slots[pi].collect(c) { values<<r.lat }
    slots[pi].dispose()
   }
  }
  if slots[pi].pid==0 && now()>=next_probe && deadline-now()>0.002 {
   next_probe=now()+0.5
   if sequence[0]>=2147483647 { return error('E_ARITHMETIC') }
   sequence[0] = sequence[0]+1
   remaining:=deadline-now()
   if remaining>0.002 {
    if j:=start_job(o,'/__down?bytes=0','head',math.min(o.timeout,remaining),'',sequence[0],cancelled,remaining<=o.timeout) {
     slots[pi]=j
    }
   }
  }
  time.sleep(time.millisecond)
 }
 if result.bytes<=0 { return error(failure) }
 elapsed:=now()-start
 result.mbps=throughput(result.bytes,elapsed)!
 result.loaded=median(values)
 return result
}
// Validate untrusted internal values without normalizing impossible measurements.
fn throughput(bytes i64,elapsed f64) !f64 {
 if bytes<=0 || !(elapsed>0 && elapsed<=86401000) { return error('E_INVALID_RESULT') }
 mbps:=f64(bytes)*8/elapsed/1e6
 if !(mbps>0 && mbps<=1.7976931348623157e308) { return error('E_INVALID_RESULT') }
 return mbps
}
fn validate_totals(d Phase,u Phase,parallel int,cap i64,metrics []f64) !bool {
 if parallel<1 || parallel>64 || cap<0 { return error('E_INVALID_RESULT') }
 for p in [d,u] {
  if p.bytes<=0 || p.reserved<p.bytes || p.peak<1 || p.peak>parallel || p.failed<0 || p.failed>parallel || !(p.mbps>0 && p.mbps<=1.7976931348623157e308) { return error('E_INVALID_RESULT') }
 }
 if u.reserved>9223372036854775807-d.reserved { return error('E_ARITHMETIC') }
 if cap>0 && d.reserved+u.reserved>cap { return error('E_INVALID_RESULT') }
 for value in metrics {
  if !(value>=0 && value<=86401000) { return error('E_INVALID_RESULT') }
 }
 return true
}
// Validate and execute using the same engine for library and CLI callers.
fn never_cancel() bool { return false }

pub fn measure(options Options) !Result {
 return measure_with_cancel(options, never_cancel)
}

// The callback is polled synchronously; it must be nonblocking and safe to call repeatedly.
// No signal handlers are installed and errors are returned to the embedding application.
pub fn measure_with_cancel(options Options, cancelled fn () bool) !Result {
 mut stage:=['config']
 return measure_impl(options,cancelled,mut stage) or {
  return error(error_code(err.msg())+' port=v phase='+stage[0]+' reason='+error_reason(err.msg()))
 }
}

fn error_reason(message string) string {
 return match message {
  'E_RESOURCE_SPAWN' { 'curl_spawn_failed' }
  'E_RESOURCE_CURL_INIT' { 'curl_init_failed' }
  'E_RESOURCE_CURL_WRITE' { 'curl_write_failed' }
  'E_RESOURCE_CURL_READ' { 'curl_read_failed' }
  'E_RESOURCE_CURL_MEMORY' { 'curl_allocation_failed' }
  'E_RESOURCE_WAIT' { 'child_wait_failed' }
  'E_RESOURCE_STATS_MISSING' { 'stats_missing' }
  'E_RESOURCE_STATS_EMPTY' { 'stats_empty' }
  'E_RESOURCE_STATS_READ' { 'stats_read_failed' }
  else { 'operation_failed' }
 }
}
fn error_code(message string) string {
 return match message {
   'E_CANCELLED' { 'E_CANCELLED' }
   'E_ARITHMETIC' { 'E_ARITHMETIC' }
   'E_INVALID_RESULT' { 'E_INVALID_RESULT' }
   'E_RESPONSE_INVALID' { 'E_RESPONSE_INVALID' }
   'E_RESPONSE_LIMIT' { 'E_RESPONSE_LIMIT' }
   'Invalid options','Invalid URL','Missing option','Unsupported option','Invalid size' { 'E_INVALID_CONFIG' }
   'Temporary directory failure','Random failure','E_RESOURCE','E_RESOURCE_SPAWN','E_RESOURCE_CURL_INIT','E_RESOURCE_CURL_WRITE','E_RESOURCE_CURL_READ','E_RESOURCE_CURL_MEMORY','E_RESOURCE_WAIT','E_RESOURCE_STATS_MISSING','E_RESOURCE_STATS_EMPTY','E_RESOURCE_STATS_READ' { 'E_RESOURCE' }
   'Zero bytes','No probes','HTTP failure','E_TRANSPORT' { 'E_TRANSPORT' }
   else { 'E_UNEXPECTED' }
 }

}

fn measure_impl(options Options,cancelled fn () bool,mut stage []string) !Result {
 mut o:=options
 check_cancel(cancelled)!
 o.parallel=clamp_parallel(o.parallel)
 if o.family !in [0,4,6] || o.down<=0 || o.up<=0 || o.data_cap<0 { return error('Invalid options') }
 if o.http_version!='' && o.http_version!='1.1' && o.http_version!='2' { return error('Invalid options') }
 if o.bind_address!='' {
  if o.bind_address.bytes().any(it<=32 || it==127) { return error('Invalid options') }
  family:=C.cfspeed_ip_family(o.bind_address.str)
  if family==0 || (o.family!=0 && family!=o.family) { return error('Invalid options') }
 }
 if o.data_cap>0 && o.data_cap<i64(o.down)+i64(o.up) { return error('Invalid options') }
 if o.up>268435456 { return error('Invalid size') }
 if !(o.duration>0 && o.duration<=86400 && o.timeout>0 && o.timeout<=86400 && o.samples>=1 && o.samples<=10000) { return error('Invalid options') }
 if !(o.base.starts_with('http://') || o.base.starts_with('https://')) || o.base.contains_any('@?# \r\n\t') { return error('Invalid URL') }
 scheme_len:=if o.base.starts_with('https://') {8} else {7}
 if o.base[scheme_len..].split('/')[0].len==0 || o.base.len>4096 || o.base.contains('\\') || o.base.bytes().any(it<=32 || it==127) { return error('Invalid URL') }
 o.base=o.base.trim_right('/')
 stage[0]='setup'
 if C.cfspeed_resource_preflight()!=0 { return error('E_RESOURCE') }
 mut workdir_buf:=[]u8{len:64}
 dir_len:=unsafe { C.cfspeed_make_workdir(&char(workdir_buf.data),workdir_buf.len) }
 if dir_len<=0 || dir_len>=workdir_buf.len { return error('E_RESOURCE') }
 o.workdir=workdir_buf[..dir_len].bytestr()
 defer { os.rmdir_all(o.workdir) or {} }
 payload:=o.workdir+'/upload'
 check_cancel(cancelled)!
 generator_pid:=C.cfspeed_payload_spawn(payload.str,o.up)
 if generator_pid<=0 { return error('E_RESOURCE') }
 setup_deadline:=now()+math.max(5.0,o.timeout)
 for {
  status:=C.cfspeed_payload_poll(generator_pid)
  if status==1 { break }
  if status!=0 { return error('E_RESOURCE') }
  if cancelled() {
   C.cfspeed_payload_stop(generator_pid)
   return error('E_CANCELLED')
  }
  if now()>=setup_deadline {
   C.cfspeed_payload_stop(generator_pid)
   return error('E_RESOURCE')
  }
  time.sleep(time.millisecond)
 }
 check_cancel(cancelled)!
 if C.cfspeed_payload_valid(payload.str,o.up)==0 { return error('E_RESOURCE') }
 stamp:=time.utc().format_rfc3339()
 mut colo:=''
 mut server:='unknown'
 mut seq:=[1]
 stage[0]='discovery'
 if r:=request(o,'/cdn-cgi/trace','trace',o.timeout,seq[0],cancelled) {
  for l in r.trace.split_into_lines() {
   if l.starts_with('colo=') { colo=l[5..].trim_space() }
   if l.starts_with('loc=') { server=l[4..].trim_space() }
  }
 }
 if (colo.len<3 || colo.len>4) || !colo.bytes().all(it>=65 && it<=90) || server.len!=2 || !server.bytes().all(it>=65 && it<=90) {
  colo=''
  server='unknown'
 }
 stage[0]='latency'
 mut idle:=[]f64{}
 mut dns:=[]f64{}
 mut connect:=[]f64{}
 mut tls:=[]f64{}
 mut ttfb:=[]f64{}
 mut protocol:=''
 for _ in 0..o.samples {
  check_cancel(cancelled)!
  seq[0]++
  if r:=request(o,'/__down?bytes=0','head',o.timeout,seq[0],cancelled) { idle<<r.lat;dns<<r.dns;connect<<r.connect;tls<<r.tls;ttfb<<r.ttfb;protocol=r.protocol }
 }
 check_cancel(cancelled)!
 if idle.len==0 { return error('No probes') }
 m:=median(idle)
 j:=median(idle.map(math.abs(it-m)))
 stage[0]='download'
 d:=phase(o,false,payload,mut seq,if o.data_cap>0 {o.data_cap-i64(o.up)} else {i64(0)},cancelled)!
 stage[0]='upload'
 u:=phase(o,true,payload,mut seq,if o.data_cap>0 {o.data_cap-d.reserved} else {i64(0)},cancelled)!
 check_cancel(cancelled)!
 validate_totals(d,u,o.parallel,o.data_cap,[m,j,median(dns),median(connect),median(tls),median(ttfb),d.loaded,u.loaded])!
 r:=Result{download_mbps:d.mbps,upload_mbps:u.mbps,latency_ms:m,jitter_ms:j,loaded_latency_ms:d.loaded,upload_loaded_latency_ms:u.loaded,colo:colo,server:server,timestamp:stamp,download_bytes:d.bytes,upload_bytes:u.bytes,parallel_streams:o.parallel,failed_streams:d.failed+u.failed,dns_ms:median(dns),connect_ms:median(connect),tls_ms:median(tls),ttfb_ms:median(ttfb),http_version:protocol,download_bufferbloat_ms:if d.loaded>0 {math.max(0,d.loaded-m)} else {0},upload_bufferbloat_ms:if u.loaded>0 {math.max(0,u.loaded-m)} else {0},reserved_payload_bytes:d.reserved+u.reserved,download_peak_streams:d.peak,upload_peak_streams:u.peak}
 return r
}
