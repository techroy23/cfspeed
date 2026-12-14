#!/usr/bin/env node
import { parseArgs } from 'node:util';
import { Client, parseSize, DiagnosticError } from './index.js';
const controller=new AbortController();
process.once('SIGINT',()=>controller.abort());
let phase='config';
try{
  const {values:v}=parseArgs({options:{
    parallel:{type:'string',short:'p',default:'4'},duration:{type:'string',short:'d',default:'10'},
    'download-size':{type:'string',default:'10MiB'},'upload-size':{type:'string',default:'10MiB'},
    'latency-samples':{type:'string',default:'20'},'http-timeout':{type:'string',default:'30'},
    'base-url':{type:'string',default:'https://speed.cloudflare.com'},proxy:{type:'string'},
    insecure:{type:'boolean',short:'k'},json:{type:'boolean',short:'j'},help:{type:'boolean',short:'h'}
  }});
  if(v.help) console.log('cfspeed [--parallel 4] [--duration 10] [--download-size 10MiB] [--upload-size 10MiB] [--latency-samples 20] [--http-timeout 30] [--base-url URL] [--json]');
  else{
    const client=new Client({parallelStreams:Number(v.parallel),duration:Number(v.duration),downloadSize:parseSize(v['download-size']),uploadSize:parseSize(v['upload-size']),latencySamples:Number(v['latency-samples']),httpTimeout:Number(v['http-timeout']),baseURL:v['base-url'],insecure:v.insecure,proxy:v.proxy});
    phase='run';const r=await client.run({signal:controller.signal});
    phase='output';
    console.log(v.json?JSON.stringify(r,null,2):[
      'Cloudflare Speed Test Result','Download: '+r.download_mbps.toFixed(2)+' Mbps','Upload: '+r.upload_mbps.toFixed(2)+' Mbps',
      'Latency: '+r.latency_ms.toFixed(2)+' ms','Jitter: '+r.jitter_ms.toFixed(2)+' ms',
      'Loaded latency: '+r.loaded_latency_ms.toFixed(2)+' / '+r.upload_loaded_latency_ms.toFixed(2)+' ms',
      'Colo: '+r.colo+' ('+r.server+')','Bytes: '+r.download_bytes+' / '+r.upload_bytes,'Failed workers: '+r.failed_streams
    ].join('\n'));
  }
}catch(e){const code=e instanceof DiagnosticError?e.code:controller.signal.aborted?'E_CANCELLED':phase==='config'?'E_INVALID_CONFIG':phase==='output'?'E_OUTPUT_WRITE':'E_UNEXPECTED';const where=e instanceof DiagnosticError?e.phase:phase;console.error('cfspeed ERROR '+code+' port=javascript phase='+where);process.exitCode=1;}
