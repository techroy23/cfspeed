#!/usr/bin/env node
import { parseArgs } from 'node:util';
import { Client, parseSize } from './index.js';
const controller=new AbortController();
process.once('SIGINT',()=>controller.abort());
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
    const r=await new Client({parallelStreams:Number(v.parallel),duration:Number(v.duration),downloadSize:parseSize(v['download-size']),uploadSize:parseSize(v['upload-size']),latencySamples:Number(v['latency-samples']),httpTimeout:Number(v['http-timeout']),baseURL:v['base-url'],insecure:v.insecure,proxy:v.proxy}).run({signal:controller.signal});
    console.log(v.json?JSON.stringify(r,null,2):[
      'Cloudflare Speed Test Result','Download: '+r.download_mbps.toFixed(2)+' Mbps','Upload: '+r.upload_mbps.toFixed(2)+' Mbps',
      'Latency: '+r.latency_ms.toFixed(2)+' ms','Jitter: '+r.jitter_ms.toFixed(2)+' ms',
      'Loaded latency: '+r.loaded_latency_ms.toFixed(2)+' / '+r.upload_loaded_latency_ms.toFixed(2)+' ms',
      'Colo: '+r.colo+' ('+r.server+')','Bytes: '+r.download_bytes+' / '+r.upload_bytes,'Failed workers: '+r.failed_streams
    ].join('\n'));
  }
}catch(e){console.error('Speed test failed: '+e.message);process.exitCode=1;}
