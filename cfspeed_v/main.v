module main

import os
import json2
import strconv
import cfspeed

#flag -I @VMODROOT
#include "cancel.h"
fn C.cfspeed_install_signals() int
fn C.cfspeed_cancelled() int
fn C.cfspeed_write_stdout(&char,int) int

fn signal_cancelled() bool { return C.cfspeed_cancelled()!=0 }

fn write_output(s string) ! {
 if C.cfspeed_write_stdout(s.str,s.len)!=0 { return error('E_OUTPUT_WRITE') }
}

fn run(args []string, mut stage []string) ! {
 stage[0]='config'
 mut o:=cfspeed.Options{}
 mut output_json:=false
 mut i:=1
 for i<args.len {
  k:=args[i];i++
  if signal_cancelled() { return error('E_CANCELLED') }
  if k=='--help' || k=='-h' { stage[0]='output'; write_output('cfspeed-v --parallel N --duration SEC --base-url URL --ipv4|--ipv6 --source-ip IP --http-version 1.1|2 --json')!;return }
  if k=='--adaptive' { o.adaptive=true;continue }
  if k=='--json' || k=='-j' { output_json=true;continue }
  if k=='--ipv4' || k=='--ipv6' {
   family:=if k=='--ipv4' {4} else {6}
   if o.family!=0 && o.family!=family { return error('Invalid options') }
   o.family=family
   continue
  }
  if i>=args.len { return error('Missing option') }
  v:=args[i];i++
  match k {
   '--parallel','-p' { n:=strconv.atoi(v) or { return error('Invalid options') }; o.parallel=cfspeed.clamp_parallel(n) }
   '--duration','-d' { o.duration=strconv.atof64(v) or { return error('Invalid options') } }
   '--http-timeout' { o.timeout=strconv.atof64(v) or { return error('Invalid options') } }
   '--latency-samples' { o.samples=strconv.atoi(v) or { return error('Invalid options') } }
   '--download-size' { o.down=cfspeed.size_arg(v) or { return error('Invalid size') } }
   '--upload-size' { o.up=cfspeed.size_arg(v) or { return error('Invalid size') } }
   '--base-url' { o.base=v }
   '--data-cap' { n:=cfspeed.size_arg(v) or { return error('Invalid size') }; o.data_cap=i64(n) }
   '--source-ip' { if v=='' || (o.bind_address!='' && o.bind_address!=v) { return error('Invalid options') }; o.bind_address=v }
   '--http-version' { if v=='' || (o.http_version!='' && o.http_version!=v) { return error('Invalid options') }; o.http_version=v }
   else { return error('Unsupported option') }
  }
 }

 stage[0]='measurement'
 r:=cfspeed.measure_with_cancel(o,signal_cancelled)!
 if r.colo=='' { eprintln('cfspeed WARN W_DISCOVERY_INVALID port=v phase=discovery reason=invalid_or_missing_identifier') }
 if r.failed_streams>0 { eprintln('cfspeed WARN W_PARTIAL_WORKERS port=v phase=transfer count='+r.failed_streams.str()) }
 stage[0]='output'
 if signal_cancelled() { return error('E_CANCELLED') }
 if output_json { write_output(json2.encode(r, escape_unicode: true))! }
 else { write_output('Download: '+r.download_mbps.str()+' Mbps\nUpload: '+r.upload_mbps.str()+' Mbps\nLatency: '+r.latency_ms.str()+' ms')! }
}

fn main() {
 if C.cfspeed_install_signals()!=0 { eprintln('cfspeed ERROR E_RESOURCE port=v phase=setup reason=signal_setup'); exit(1) }
 mut stage:=['setup']
 run(os.args, mut stage) or {
  if stage[0]=='measurement' {
   // Only the SDK's bounded, structured errors cross this boundary.
   eprintln('cfspeed ERROR '+err.msg())
  } else {
   code:=match err.msg() {
    'E_CANCELLED' { 'E_CANCELLED' }
    'E_OUTPUT_WRITE' { 'E_OUTPUT_WRITE' }
    'Invalid options','Missing option','Unsupported option','Invalid size' { 'E_INVALID_CONFIG' }
    else { 'E_UNEXPECTED' }
   }
   eprintln('cfspeed ERROR '+code+' port=v phase='+stage[0]+' reason=operation_failed')
  }
  exit(1)
 }
}
