import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
class Options {
 int parallel=4,samples=20,down=10485760,up=10485760;
 double duration=10,timeout=30;
 String base='https://speed.cloudflare.com';
 String? proxy;
 bool json=false,insecure=false;
}
double median(List<double> xs){final s=List<double>.of(xs)..sort();return s.isEmpty?0:(s[(s.length-1)~/2]+s[s.length~/2])/2;}
int size(String s){
 final m=RegExp(r'^(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)$',caseSensitive:false).firstMatch(s.trim());
 if(m==null)throw FormatException('Invalid size');
 final f={'B':1,'KB':1000,'MB':1000000,'GB':1000000000,'KIB':1024,'MIB':1048576,'GIB':1073741824}[m[2]!.toUpperCase()]!;
 final n=int.parse(m[1]!);if(n<=0||n>2147483647~/f)throw FormatException('Invalid size');return n*f;
}
Duration limit(double s)=>Duration(microseconds:max(1,(s*1e6).round()));
class Reply{final int bytes;final List<int> body;Reply(this.bytes,this.body);}
class Phase{final int bytes,failed;final double mbps,loaded;Phase(this.bytes,this.mbps,this.loaded,this.failed);}
class SpeedClient{
 final Options o;final random=Random.secure();late final String origin;String? proxy;
 SpeedClient(this.o){
  o.parallel=o.parallel.clamp(1,64).toInt();
  if(!o.duration.isFinite||!o.timeout.isFinite||o.duration<=0||o.timeout<=0||o.duration>86400||o.timeout>86400||o.samples<1||o.samples>10000)throw ArgumentError('Invalid options');
  final u=Uri.parse(o.base);
  if(!['http','https'].contains(u.scheme)||u.host.isEmpty||u.userInfo.isNotEmpty||u.hasQuery||u.hasFragment)throw ArgumentError('Invalid URL');
  origin=o.base.replaceFirst(RegExp(r'/+$'),'');
  if(o.proxy!=null){
   final p=Uri.parse(o.proxy!);
   if(p.scheme!='http'||p.host.isEmpty||!p.hasPort||p.userInfo.isNotEmpty||p.hasQuery||p.hasFragment||p.path.isNotEmpty)throw ArgumentError('Invalid proxy');
   proxy='PROXY '+(p.host.contains(':')?'['+p.host+']':p.host)+':'+p.port.toString();
  }
 }
 String nonce()=>List.generate(4,(_)=>random.nextInt(1<<30).toRadixString(16)).join();
 Future<Reply> request(String path,String method,double t,{Uint8List? payload,bool collect=false})async{
  if(t<=0)throw TimeoutException('Deadline');
  final client=HttpClient();client.findProxy=(_)=>proxy??'DIRECT';client.autoUncompress=false;client.connectionTimeout=limit(t);
  if(o.insecure)client.badCertificateCallback=(_,__,___)=>true;
  Future<Reply> transfer()async{
   final req=await client.openUrl(method,Uri.parse(origin+path));
   req.followRedirects=false;req.headers.set('accept-encoding','identity');req.headers.set('user-agent','cfspeed/1.0');
   if(payload!=null){req.contentLength=payload.length;req.headers.contentType=ContentType.binary;req.add(payload);}
   final res=await req.close();if(res.statusCode<200||res.statusCode>=300)throw HttpException('HTTP failure');
   int bytes=0;final data=<int>[];
   await for(final chunk in res){bytes+=chunk.length;if(collect){if(bytes>65536)throw FormatException('Oversized trace');data.addAll(chunk);}}
   return Reply(payload?.length??bytes,data);
  }
  try{return await transfer().timeout(limit(t));}finally{client.close(force:true);}
 }
 Future<double> probe(double t)async{final sw=Stopwatch()..start();await request('/__down?bytes=0','HEAD',t);return sw.elapsedMicroseconds/1000;}
 Future<Phase> phase(bool upload)async{
  final Uint8List? payload=upload?Uint8List(o.up):null;
  if(payload!=null){for(var i=0;i<payload.length;i++){payload[i]=random.nextInt(256);}}
  final sw=Stopwatch()..start();double remaining()=>o.duration-sw.elapsedMicroseconds/1e6;
  var done=false;final values=<double>[];
  Future<void> loaded()async{
   while(!done&&remaining()>0.5){await Future<void>.delayed(const Duration(milliseconds:500));if(done||remaining()<=0)break;try{values.add(await probe(min(remaining(),o.timeout)));}catch(_){}}
  }
  Future<List<int>> worker()async{
   int bytes=0,failed=0;
   while(remaining()>0.002){final n=nonce();try{
     final r=await request(upload?'/__up?nocache=$n':'/__down?bytes='+o.down.toString()+'&nocache=$n',upload?'POST':'GET',min(remaining(),o.timeout),payload:payload);bytes+=r.bytes;
    }catch(_){if(remaining()>0.002)failed=1;break;}}
   return [bytes,failed];
  }
  final l=loaded();final r=await Future.wait(List.generate(o.parallel,(_)=>worker()));final elapsed=sw.elapsedMicroseconds/1e6;done=true;await l;
  final bytes=r.fold<int>(0,(n,v)=>n+v[0]);if(bytes==0)throw StateError('Zero successful bytes');
  return Phase(bytes,bytes*8/elapsed/1e6,median(values),r.fold<int>(0,(n,v)=>n+v[1]));
 }
 Future<Map<String,dynamic>> run()async{
  final stamp=DateTime.now().toUtc().toIso8601String();var colo='',server='unknown';
  try{final r=await request('/cdn-cgi/trace','GET',o.timeout,collect:true);for(final l in const LineSplitter().convert(utf8.decode(r.body))){if(l.startsWith('colo='))colo=l.substring(5).trim();if(l.startsWith('loc='))server=l.substring(4).trim();}}catch(_){}
  final idle=<double>[];for(var i=0;i<o.samples;i++){try{idle.add(await probe(o.timeout));}catch(_){}}
  if(idle.isEmpty)throw StateError('All probes failed');final m=median(idle),j=median(idle.map((v)=>(v-m).abs()).toList());
  final d=await phase(false),u=await phase(true);
  return {'download_mbps':d.mbps,'upload_mbps':u.mbps,'latency_ms':m,'jitter_ms':j,'loaded_latency_ms':d.loaded,'upload_loaded_latency_ms':u.loaded,'colo':colo,'server':server,'timestamp':stamp,'download_bytes':d.bytes,'upload_bytes':u.bytes,'parallel_streams':o.parallel,'failed_streams':d.failed+u.failed};
 }
}
Future<void> main(List<String> args)async{
 try{final o=Options();var i=0;
  while(i<args.length){final a=args[i++];
   if(['--help','-h'].contains(a)){print('cfspeed-dart --parallel N --duration SEC --base-url URL --json');return;}
   if(['--json','-j'].contains(a)){o.json=true;continue;}
   if(['--insecure','-k'].contains(a)){o.insecure=true;continue;}
   if(i>=args.length)throw FormatException('Missing option');final v=args[i++];
   switch(a){
    case '--parallel':case '-p':o.parallel=int.parse(v);break;
    case '--duration':case '-d':o.duration=double.parse(v);break;
    case '--http-timeout':o.timeout=double.parse(v);break;
    case '--latency-samples':o.samples=int.parse(v);break;
    case '--download-size':o.down=size(v);break;
    case '--upload-size':o.up=size(v);break;
    case '--base-url':o.base=v;break;
    case '--proxy':o.proxy=v;break;
    default:throw FormatException('Unknown option');
   }
  }
  final r=await SpeedClient(o).run();
  if(o.json){print(const JsonEncoder.withIndent('  ').convert(r));}
  else{print('Download: '+r['download_mbps'].toString()+' Mbps\nUpload: '+r['upload_mbps'].toString()+' Mbps\nLatency: '+r['latency_ms'].toString()+' ms');}
 }catch(_){stderr.writeln('Speed test failed (check options, proxy and connectivity)');exitCode=1;}
}
