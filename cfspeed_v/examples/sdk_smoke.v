module main

import cfspeed
import os
import json2

fn main() {
 if os.args.len != 2 { exit(2) }
 result:=cfspeed.measure(cfspeed.Options{
  base:os.args[1]
  parallel:1
  samples:1
  duration:2
  timeout:2
  down:65536
  up:65536
  data_cap:131072
 }) or {
  eprintln(err.msg())
  exit(1)
 }
 println(json2.encode(result, escape_unicode: true))
}
