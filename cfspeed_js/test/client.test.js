import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { Client, DiagnosticError, validateResult, median, jitter, parseSize } from '../index.js';
async function fixture(t,fail=false){
  const server=http.createServer((req,res)=>{
    if(req.url.startsWith('/cdn-cgi/trace'))return res.end('colo=TEST\nloc=US\n');
    if(req.method==='HEAD')return res.end();
    if(fail){res.statusCode=503;return res.end('error');}
    if(req.method==='POST'){req.resume();req.on('end',()=>res.end('ok'));return;}
    res.end(Buffer.alloc(Number(new URL(req.url,'http://localhost').searchParams.get('bytes'))));
  });
  await new Promise(r=>server.listen(0,'127.0.0.1',r));
  t.after(()=>{server.closeAllConnections();server.close();});
  return {baseURL:'http://127.0.0.1:'+server.address().port,duration:0.25,parallelStreams:2,latencySamples:3,downloadSize:4096,uploadSize:4096,httpTimeout:2};
}
test('statistics and sizes',()=>{
  assert.equal(median([1,3,100]),3);assert.equal(jitter([1,3,100]),2);
  assert.equal(parseSize('10MiB'),10485760);assert.throws(()=>parseSize('0B'));
  assert.throws(()=>new Client({proxy:'socks5://localhost:1080'}));
});
test('local full run',async t=>{
  const r=await new Client(await fixture(t)).run();
  assert.equal(r.colo,'TEST');assert.equal(r.server,'US');
  for(const k of ['download_mbps','upload_mbps','download_bytes','upload_bytes'])assert.ok(r[k]>0,k);
  assert.equal(r.failed_streams,0);assert.equal(r.parallel_streams,2);
  assert.ok(Number.isFinite(r.jitter_ms));assert.ok(Number.isFinite(Date.parse(r.timestamp)));
});
test('HTTP failures are not throughput',async t=>{
  await assert.rejects(new Client(await fixture(t,true)).run(),/zero successful bytes/);
});
test('HTTP failure exposes both legacy description and safe structured fields',async t=>{
  await assert.rejects(new Client(await fixture(t,true)).run(),err=>{
    assert.ok(err instanceof DiagnosticError);
    assert.equal(err.code,'E_TRANSPORT');
    assert.equal(err.phase,'download');
    assert.equal(err.message,'Download transferred zero successful bytes');
    return true;
  });
});
test('invalid internal values are rejected before serialization',()=>{
  const valid={download_mbps:1,upload_mbps:1,latency_ms:1,jitter_ms:0,loaded_latency_ms:0,upload_loaded_latency_ms:0,download_bytes:4096,upload_bytes:4096,parallel_streams:2,failed_streams:0};
  assert.doesNotThrow(()=>validateResult(valid));
  for(const bad of [{download_mbps:NaN},{upload_mbps:Infinity},{latency_ms:-1},{download_bytes:0},{upload_bytes:Number.MAX_SAFE_INTEGER+1},{failed_streams:5}]){
    assert.throws(()=>validateResult({...valid,...bad}),{code:'E_INVALID_RESULT',phase:'output'});
  }
});
test('cancel before start',async()=>{
  const c=new AbortController();c.abort();await assert.rejects(new Client().run({signal:c.signal}),{name:'AbortError'});
});
