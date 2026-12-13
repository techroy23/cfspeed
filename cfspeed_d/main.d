import std.stdio : writeln, stderr, File;
import std.string : strip, split, splitLines, startsWith, toUpper, format, lastIndexOf;
import std.conv : to;
import std.algorithm : sort, min, max;
import std.math : abs, isFinite;
import std.process : execute;
import std.datetime : Clock, UTC;
import core.time : MonoTime, dur;
import core.thread : Thread;
import std.file : mkdir, rmdir, remove, tempDir;
import std.path : buildPath;
import std.uuid : randomUUID;
import std.json : JSONValue;

struct Options {
 int parallel=4, samples=20, down=10485760, up=10485760;
 double duration=10, timeout=30;
 string base="https://speed.cloudflare.com";
 bool outputJson=false;
}
double now(){return cast(double)MonoTime.currTime.ticks/MonoTime.ticksPerSecond;}
double median(double[] v){if(v.length==0)return 0;auto s=v.dup;sort(s);return (s[(s.length-1)/2]+s[s.length/2])/2;}
int sizeArg(string raw){
 auto s=raw.strip;size_t i=0;while(i<s.length&&s[i]>='0'&&s[i]<='9')i++;
 auto n=s[0..i].to!long;auto unit=s[i..$].strip.toUpper;
 long[string] factors=["B":1L,"KB":1000L,"MB":1000000L,"GB":1000000000L,"KIB":1024L,"MIB":1048576L,"GIB":1073741824L];
 auto f=unit in factors;if(f is null||n<=0||n>int.max/ *f)throw new Exception("Invalid size");
 return cast(int)(n* *f);
}
string request(Options o,string path,string mode,double limit,string payload=""){
 if(limit<=0)throw new Exception("Deadline");
 string[] args=["curl","-q","--globoff","--silent","--fail","--proto","=http,https","--noproxy","*","--proxy","","--max-time",format("%.6f",max(0.001,limit)),"--header","Accept-Encoding: identity"];
 if(mode=="trace")args~=["--max-filesize","65536","--write-out","\n%{http_code}"];
 else {
  args~=["--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}"];
  if(mode=="head")args~="--head";
  if(mode=="up")args~=["--header","Content-Type: application/octet-stream","--data-binary","@"~payload];
 }
 args~=o.base~path;
 auto r=execute(args);
 if(r.status!=0)throw new Exception("HTTP failure");
 return r.output;
}
struct Transfer {long bytes;double lat;}
Transfer transfer(Options o,string path,string mode,double limit,string payload=""){
 auto s=request(o,path,mode,limit,payload).split;
 if(s.length!=4||s[0].to!int<200||s[0].to!int>=300)throw new Exception("HTTP failure");
 return Transfer(s[mode=="up"?2:1].to!long,s[3].to!double*1000);
}
double probe(Options o,double t){return transfer(o,"/__down?bytes=0","head",t).lat;}
struct Phase {long bytes;double mbps,loaded;int failed;}
struct Worker {long bytes;int failed;}
Phase phase(Options o,bool upload,string payload){
 double start=now(),deadline=start+o.duration;
 auto states=new Worker[o.parallel];auto threads=new Thread[o.parallel];double[] samples;
 auto pt=new Thread({
  while(deadline-now()>.5){
   Thread.sleep(dur!"msecs"(500));auto remain=deadline-now();if(remain<=0)break;
   try{samples~=probe(o,min(remain,o.timeout));}catch(Exception){}
  }
 });
 pt.start();
 size_t started=0;
 bool probeJoined=false;
 scope(exit){foreach(i;0..started)threads[i].join();if(!probeJoined)pt.join();}
 foreach(i;0..o.parallel){
  auto w=&states[i];
  threads[i]=new Thread({
   while(deadline-now()>.002){
    try{
     auto nonce=randomUUID().toString;
     auto path=upload?"/__up?nocache="~nonce:"/__down?bytes="~o.down.to!string~"&nocache="~nonce;
     w.bytes+=transfer(o,path,upload?"up":"down",min(deadline-now(),o.timeout),payload).bytes;
    }catch(Exception){if(deadline-now()>.002)w.failed=1;break;}
   }
  });
  threads[i].start();started++;
 }
 foreach(i;0..started)threads[i].join();
 started=0;auto elapsed=now()-start;
 pt.join();probeJoined=true;
 Phase r;
 foreach(w;states){r.bytes+=w.bytes;r.failed+=w.failed;}
 if(r.bytes==0)throw new Exception("Zero bytes");
 r.mbps=r.bytes*8.0/elapsed/1e6;r.loaded=median(samples);return r;
}
void run(string[] args){
 Options o;
 for(size_t i=1;i<args.length;i++){
  auto k=args[i];
  if(k=="--help"||k=="-h"){writeln("cfspeed-d --parallel N --duration SEC --base-url URL --json");return;}
  if(k=="--json"||k=="-j"){o.outputJson=true;continue;}
  if(++i>=args.length)throw new Exception("Missing option");auto v=args[i];
  switch(k){
   case "--parallel":case "-p":o.parallel=max(1,min(64,v.to!int));break;
   case "--duration":case "-d":o.duration=v.to!double;break;
   case "--http-timeout":o.timeout=v.to!double;break;
   case "--latency-samples":o.samples=v.to!int;break;
   case "--download-size":o.down=sizeArg(v);break;
   case "--upload-size":o.up=sizeArg(v);break;
   case "--base-url":o.base=v;break;
   default:throw new Exception("Unsupported option");
  }
 }
 if(!(o.duration>0&&o.duration<=86400&&o.timeout>0&&o.timeout<=86400&&o.samples>=1&&o.samples<=10000))throw new Exception("Invalid options");
 if(!(o.base.startsWith("http://")||o.base.startsWith("https://")))throw new Exception("Invalid URL");
 foreach(c;o.base)if(c=='@'||c=='?'||c=='#'||c<=32)throw new Exception("Invalid URL");
 while(o.base.length&&o.base[$-1]=='/')o.base=o.base[0..$-1];
 string colo="",server="unknown";
 auto stamp=Clock.currTime(UTC()).toISOExtString;
 try{
  auto l=request(o,"/cdn-cgi/trace","trace",o.timeout).strip.splitLines;
  if(l.length&&l[$-1].to!int>=200&&l[$-1].to!int<300){
   foreach(line;l){if(line.startsWith("colo="))colo=line[5..$].strip;if(line.startsWith("loc="))server=line[4..$].strip;}
  }
 }catch(Exception){}
 double[] idle;foreach(i;0..o.samples){try{idle~=probe(o,o.timeout);}catch(Exception){}}
 if(!idle.length)throw new Exception("No probes");auto m=median(idle);foreach(ref x;idle)x=abs(x-m);auto j=median(idle);
 auto dir=buildPath(tempDir(),"cfspeed-d-"~randomUUID().toString);mkdir(dir);scope(exit)rmdir(dir);
 auto payload=buildPath(dir,"upload");scope(exit)remove(payload);
 {
  auto src=File("/dev/urandom","rb"),dest=File(payload,"wb");ubyte[65536] buf;
  int remain=o.up;
  while(remain>0){auto n=min(remain,cast(int)buf.length);auto b=src.rawRead(buf[0..n]);if(b.length!=n)throw new Exception("Random failure");dest.rawWrite(b);remain-=n;}
 }
 auto d=phase(o,false,payload),u=phase(o,true,payload);
 JSONValue[string] r;
 r["download_mbps"]=JSONValue(d.mbps);r["upload_mbps"]=JSONValue(u.mbps);r["latency_ms"]=JSONValue(m);r["jitter_ms"]=JSONValue(j);
 r["loaded_latency_ms"]=JSONValue(d.loaded);r["upload_loaded_latency_ms"]=JSONValue(u.loaded);r["colo"]=JSONValue(colo);r["server"]=JSONValue(server);
 r["timestamp"]=JSONValue(stamp);r["download_bytes"]=JSONValue(d.bytes);r["upload_bytes"]=JSONValue(u.bytes);r["parallel_streams"]=JSONValue(o.parallel);r["failed_streams"]=JSONValue(d.failed+u.failed);
 if(o.outputJson)writeln(JSONValue(r).toString());else writeln("Download: ",d.mbps," Mbps\nUpload: ",u.mbps," Mbps\nLatency: ",m," ms");
}
int main(string[] args){try{run(args);return 0;}catch(Exception){stderr.writeln("Speed test failed (check options and connectivity; explicit proxy is unsupported)");return 1;}}
