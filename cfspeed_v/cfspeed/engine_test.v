module cfspeed

import math

fn always_cancel() bool { return true }

fn test_size_boundaries() {
 assert (size_arg('65536') or { panic(err) })==65536
 assert (size_arg('64KiB') or { panic(err) })==65536
 for input in ['', '-1', '0', '2GiB', '999999999999999999999GiB'] {
  if _ := size_arg(input) { assert false, input }
 }
}

fn test_sdk_invalid_options_return_errors() {
 for o in [Options{down:0}, Options{up:0}, Options{family:5}, Options{base:'http://'}, Options{data_cap:-1}] {
  if _ := measure(o) { assert false } else { assert err.msg().starts_with('E_INVALID_CONFIG port=v phase=config') }
 }
}

fn test_sdk_cancel_does_not_exit_host() {
 if _ := measure_with_cancel(Options{},always_cancel) { assert false } else { assert err.msg().starts_with('E_CANCELLED port=v phase=config') }
}

fn test_statistics() {
 assert median([f64(1),3,7,9])==5
 assert median([]f64{})==0
}

fn test_more_size_boundaries() {
 assert (size_arg('2147483647') or { panic(err) })==2147483647
 for input in ['2147483648','9223372036854775808','-5B','1.2MiB','1e3','1TiB','0KB'] {
  if _:=size_arg(input) { assert false,input }
 }
}

fn test_empty_worker_slots_are_inert() {
 mut slots := [65]Job{}
 mut stopped := [64]u8{}
 for i in 0..65 { assert slots[i].pid==0 }
 for i in 0..64 { assert stopped[i]==0 }
 slots[64].dispose()
 assert slots[64].pid==0
 stopped[63]=1
 assert stopped[63]==1 && stopped[62]==0
}

fn test_curl_timeout_decimal_and_minimum() {
 assert curl_timeout_arg(0.0001)=='0.001'
 assert curl_timeout_arg(0.0011)=='0.002'
 assert curl_timeout_arg(1.25)=='1.250'
 assert curl_timeout_arg(86400)=='86400.000'
}

fn test_internal_throughput_boundaries() {
 assert (throughput(1000000,2.0) or { panic(err) })==4.0
 for elapsed in [f64(0),-1.0,math.nan(),math.inf(1)] {
  if _:=throughput(65536,elapsed) { assert false } else { assert err.msg()=='E_INVALID_RESULT' }
 }
 if _:=throughput(0,1.0) { assert false }
}
fn test_internal_result_injection() {
 good:=Phase{bytes:65536,mbps:1.0,loaded:1.0,reserved:65536,peak:1}
 validate_totals(good,good,2,131072,[f64(1),0]) or { panic(err) }
 for bad in [
  Phase{bytes:65536,mbps:math.nan(),reserved:65536,peak:1},
  Phase{bytes:65536,mbps:math.inf(1),reserved:65536,peak:1},
  Phase{bytes:65536,mbps:-1.0,reserved:65536,peak:1},
  Phase{bytes:65536,mbps:1.0,reserved:1,peak:1},
  Phase{bytes:65536,mbps:1.0,reserved:65536,peak:3},
  Phase{bytes:65536,mbps:1.0,reserved:65536,peak:1,failed:3}] {
  if _:=validate_totals(bad,good,2,0,[f64(1)]) { assert false } else { assert err.msg()=='E_INVALID_RESULT' }
 }
 if _:=validate_totals(good,good,2,131071,[f64(1)]) { assert false }
 if _:=validate_totals(good,good,2,0,[math.nan()]) { assert false }
 if _:=validate_totals(good,good,2,0,[math.inf(1)]) { assert false }
 huge:=Phase{bytes:1,mbps:1.0,reserved:9223372036854775807,peak:1}
 if _:=validate_totals(huge,good,2,0,[f64(1)]) { assert false } else { assert err.msg()=='E_ARITHMETIC' }
}
