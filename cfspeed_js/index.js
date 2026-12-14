import http from 'node:http';
import https from 'node:https';
import { randomBytes } from 'node:crypto';
import { performance } from 'node:perf_hooks';
import { setTimeout as sleep } from 'node:timers/promises';

export function median(values) {
  const s = [...values].sort((a,b) => a-b);
  return s.length ? (s[Math.floor((s.length-1)/2)] + s[Math.floor(s.length/2)])/2 : 0;
}
export function jitter(values) {
  const m = median(values);
  return median(values.map(v => Math.abs(v-m)));
}
export function parseSize(value) {
  const m = /^\s*(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)\s*$/i.exec(value);
  if (!m) throw new Error('Invalid size');
  const n = Number(m[1]) * ({b:1,kb:1000,mb:1e6,gb:1e9,kib:1024,mib:1048576,gib:1073741824}[m[2].toLowerCase()]);
  if (!Number.isSafeInteger(n) || n < 1) throw new Error('Invalid size');
  return n;
}
const positive = (n, name, integer=false, max=86400) => {
  if (!Number.isFinite(n) || n <= 0 || n > max || (integer && !Number.isSafeInteger(n))) throw new Error('Invalid '+name);
  return n;
};

export class DiagnosticError extends Error {
  constructor(code,phase,message=code){super(message);this.name='DiagnosticError';this.code=code;this.phase=phase;}
}
export function validateResult(r){
  for(const k of ['download_mbps','upload_mbps','latency_ms','jitter_ms','loaded_latency_ms','upload_loaded_latency_ms'])
    if(!Number.isFinite(r[k])||r[k]<0)throw new DiagnosticError('E_INVALID_RESULT','output');
  for(const k of ['download_bytes','upload_bytes'])
    if(!Number.isSafeInteger(r[k])||r[k]<=0)throw new DiagnosticError('E_INVALID_RESULT','output');
  if(!Number.isInteger(r.parallel_streams)||r.parallel_streams<1||r.parallel_streams>64||!Number.isInteger(r.failed_streams)||r.failed_streams<0||r.failed_streams>2*r.parallel_streams)throw new DiagnosticError('E_INVALID_RESULT','output');
}
export class Client {
  constructor(options = {}) {
    const {parallelStreams=4, duration=10, latencySamples=20,
      downloadSize=10485760, uploadSize=10485760, httpTimeout=30,
      baseURL='https://speed.cloudflare.com', insecure=false, proxy=null} = options;
    if (proxy != null) throw new Error('Proxy not supported by this port yet');
    if (!Number.isSafeInteger(parallelStreams)) throw new Error('Invalid parallelStreams');
    this.parallel = Math.max(1,Math.min(64,parallelStreams));
    this.duration = positive(duration,'duration');
    this.samples = positive(latencySamples,'latencySamples',true,10000);
    this.downloadSize = positive(downloadSize,'downloadSize',true,2147483647);
    this.uploadSize = positive(uploadSize,'uploadSize',true,256*1048576);
    this.timeout = positive(httpTimeout,'httpTimeout');
    if(typeof baseURL!=='string'||/[\s\x00-\x1f\x7f]/.test(baseURL))throw new Error('Invalid baseURL');
    try{this.base = new URL(baseURL);}catch{throw new Error('Invalid baseURL');}
    if (!['http:','https:'].includes(this.base.protocol) || this.base.username || this.base.password || this.base.search || this.base.hash) throw new Error('Invalid baseURL');
    this.base = this.base.href.replace(/\/$/,'');
    this.insecure = insecure === true;
  }
  async run({signal} = {}) {
    signal?.throwIfAborted();
    const result = {timestamp:new Date().toISOString(), parallel_streams:this.parallel, colo:'', server:'unknown', failed_streams:0};
    const agents = {
      'http:': new http.Agent({keepAlive:true,maxSockets:this.parallel+2}),
      'https:': new https.Agent({keepAlive:true,maxSockets:this.parallel+2,rejectUnauthorized:!this.insecure})
    };
    let nonce = 0;
    const runID = randomBytes(8).toString('hex');
    const request = (method,path,body,phaseSignal,collect=false) => new Promise((resolve,reject) => {
      const url = new URL(this.base+path);
      const transport = url.protocol === 'https:' ? https : http;
      const requestSignal = AbortSignal.any([AbortSignal.timeout(Math.ceil(this.timeout*1000)), ...(phaseSignal?[phaseSignal]:[])]);
      let count=0; const chunks=[];
      const cap=collect||method!=='GET'?65536:this.downloadSize;
      const req = transport.request(url,{method,agent:agents[url.protocol],signal:requestSignal,headers:{
        'User-Agent':'cfspeed/1.0','Accept-Encoding':'identity',...(body?{'Content-Length':body.length,'Content-Type':'application/octet-stream'}:{})
      }},res => {
        res.on('error',reject);
        if (res.statusCode < 200 || res.statusCode >= 300) { res.destroy(); reject(new Error('HTTP '+res.statusCode)); return; }
        res.on('data',chunk=>{
          count+=chunk.length;
          if(count>cap){const e=new DiagnosticError('E_RESPONSE_LIMIT','transport','Response exceeds limit');reject(e);res.destroy();return;}
          if(collect) chunks.push(chunk);
        });
        res.on('end',()=>{
          if(!res.complete||!req.writableFinished){reject(new DiagnosticError('E_RESPONSE_INVALID','transport','Incomplete HTTP transfer'));return;}
          resolve(collect?Buffer.concat(chunks).toString('utf8'):count);
        });
        res.on('aborted',()=>reject(new DiagnosticError('E_RESPONSE_INVALID','transport','Response aborted')));
      });
      req.on('error',reject);
      req.end(body);
    });
    const probe=async s=>{const start=performance.now();await request('HEAD','/__down?bytes=0',undefined,s);return performance.now()-start;};
    const phase=async upload=>{
      const payload=upload?randomBytes(this.uploadSize):undefined;
      const stop=new AbortController();
      const phaseSignal=signal?AbortSignal.any([signal,stop.signal]):stop.signal;
      const latencies=[];
      let bytes=0, failures=0, firstFailure=null, arithmetic=false;
      const start=performance.now();
      const deadline=start+this.duration*1000;
      const timer=setTimeout(()=>stop.abort(),Math.ceil(this.duration*1000));
      const loaded=(async()=>{
        while(!phaseSignal.aborted){
          try{await sleep(500,undefined,{signal:phaseSignal});latencies.push(await probe(phaseSignal));}
          catch{if(phaseSignal.aborted)break;}
        }
      })();
      let elapsed;
      try {
        await Promise.all(Array.from({length:this.parallel},async()=>{
          while(!phaseSignal.aborted && performance.now()<deadline){
            try{
              const n=await request(upload?'POST':'GET',upload?'/__up?nocache='+(runID+'-'+(++nonce)):'/__down?bytes='+this.downloadSize+'&nocache='+(runID+'-'+(++nonce)),payload,phaseSignal);
              const add=upload?payload.length:n;
              if(!Number.isSafeInteger(bytes+add)){arithmetic=true;stop.abort();break;}
              bytes+=add;
            }catch(e){if(!phaseSignal.aborted){failures++;firstFailure??=e instanceof DiagnosticError?e.code:'E_TRANSPORT';}break;}
          }
        }));
        elapsed=performance.now()-start;
      }finally{clearTimeout(timer);stop.abort();await loaded;}
      signal?.throwIfAborted();
      const name=upload?'upload':'download';
      if(arithmetic)throw new DiagnosticError('E_ARITHMETIC',name);
      if(bytes===0)throw new DiagnosticError(firstFailure??'E_TRANSPORT',name,(upload?'Upload':'Download')+' transferred zero successful bytes');
      if(!Number.isFinite(elapsed)||elapsed<=0)throw new DiagnosticError('E_INVALID_RESULT',name);
      return {bytes,mbps:bytes*8/elapsed/1000,loaded:median(latencies),failures};
    };
    try {
      try{
        const trace=await request('GET','/cdn-cgi/trace',undefined,signal,true);
        for(const line of trace.split(/\r?\n/)){
          const v=line.slice(line.indexOf('=')+1).trim();
          if(!/^[A-Za-z0-9_.-]{1,64}$/.test(v))continue;
          if(line.startsWith('colo='))result.colo=v;
          if(line.startsWith('loc='))result.server=v;
        }
      }catch{signal?.throwIfAborted();}
      const idle=[];
      for(let i=0;i<this.samples;i++){try{idle.push(await probe(signal));}catch{signal?.throwIfAborted();}}
      if(!idle.length)throw new DiagnosticError('E_TRANSPORT','latency','All latency probes failed');
      result.latency_ms=median(idle);result.jitter_ms=jitter(idle);
      for(const upload of [false,true]){
        const p=await phase(upload);
        result[upload?'upload_bytes':'download_bytes']=p.bytes;
        result[upload?'upload_mbps':'download_mbps']=p.mbps;
        result[upload?'upload_loaded_latency_ms':'loaded_latency_ms']=p.loaded;
        result.failed_streams+=p.failures;
      }
      validateResult(result);
      return result;
    }finally{for(const agent of Object.values(agents))agent.destroy();}
  }
}
