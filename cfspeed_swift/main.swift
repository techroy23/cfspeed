import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
enum SpeedError: Error {case invalid,http,deadline,noBytes}
struct Options {
 var parallel=4,samples=20,down=10485760,up=10485760
 var duration=10.0,timeout=30.0
 var base="https://speed.cloudflare.com"
 var json=false
}
func now()->Double {Double(DispatchTime.now().uptimeNanoseconds)/1e9}
func median(_ v:[Double])->Double {let s=v.sorted();return s.isEmpty ? 0 : (s[(s.count-1)/2]+s[s.count/2])/2}
func size(_ raw:String)throws->Int {
 let s=raw.trimmingCharacters(in:.whitespacesAndNewlines), digits=s.prefix(while:{$0.isASCII && $0.isNumber})
 let units=["B":1,"KB":1000,"MB":1000000,"GB":1000000000,"KIB":1024,"MIB":1048576,"GIB":1073741824]
 guard let n=Int(digits),let f=units[s.dropFirst(digits.count).trimmingCharacters(in:.whitespaces).uppercased()],n>0,n<=Int(Int32.max)/f else{throw SpeedError.invalid};return n*f
}
final class Box<T>:@unchecked Sendable {
 private let lock=NSLock();private var value:T
 init(_ v:T){value=v}
 func read()->T{lock.lock();defer{lock.unlock()};return value}
 func update(_ f:(inout T)->Void){lock.lock();defer{lock.unlock()};f(&value)}
}
final class NoRedirect:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
 func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
}
final class SpeedClient:@unchecked Sendable {
 let o:Options;let session:URLSession
 init(_ options:Options)throws{
  var v=options;v.parallel=min(64,max(1,v.parallel))
  guard v.duration.isFinite,v.timeout.isFinite,v.duration>0,v.timeout>0,v.duration<=86400,v.timeout<=86400,(1...10000).contains(v.samples),
   let url=URLComponents(string:v.base),let scheme=url.scheme,["http","https"].contains(scheme),url.host != nil,url.user==nil,url.password==nil,url.query==nil,url.fragment==nil else{throw SpeedError.invalid}
  while v.base.hasSuffix("/"){v.base.removeLast()};o=v
  let cfg=URLSessionConfiguration.ephemeral;cfg.connectionProxyDictionary=[:];cfg.httpMaximumConnectionsPerHost=v.parallel+2;cfg.timeoutIntervalForRequest=v.timeout;cfg.timeoutIntervalForResource=v.timeout
  session=URLSession(configuration:cfg,delegate:NoRedirect(),delegateQueue:nil)
 }
 deinit{session.invalidateAndCancel()}
 private func request(_ path:String,_ method:String,_ limit:Double,_ payload:Data?=nil)throws->Data{
  guard limit>0,let url=URL(string:o.base+path) else{throw SpeedError.deadline}
  var req=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:limit)
  req.httpMethod=method;req.setValue("identity",forHTTPHeaderField:"Accept-Encoding");req.setValue("cfspeed/1.0",forHTTPHeaderField:"User-Agent")
  if let p=payload{req.httpBody=p;req.setValue("application/octet-stream",forHTTPHeaderField:"Content-Type")}
  let sem=DispatchSemaphore(value:0),result=Box<Result<Data,Error>?>(nil)
  let task=session.dataTask(with:req){data,response,error in
   result.update{r in
    if let e=error{r = .failure(e)}
    else if let h=response as? HTTPURLResponse,(200...299).contains(h.statusCode){r = .success(data ?? Data())}
    else{r = .failure(SpeedError.http)}
   };sem.signal()
  };task.resume()
  if sem.wait(timeout:.now()+limit) == .timedOut{task.cancel();sem.wait();throw SpeedError.deadline}
  guard let r=result.read() else{throw SpeedError.http};return try r.get()
 }
 private func probe(_ t:Double)throws->Double{let start=now();_ = try request("/__down?bytes=0","HEAD",t);return (now()-start)*1000}
 private struct Phase{let bytes:Int64;let mbps:Double;let loaded:Double;let failed:Int}
 private func phase(_ upload:Bool)throws->Phase{
  var payload:Data?=nil
  if upload{var rng=SystemRandomNumberGenerator(),data=Data(count:o.up);data.withUnsafeMutableBytes{(raw:UnsafeMutableRawBufferPointer) in for i in 0..<raw.count{raw[i]=UInt8.random(in:0...255,using:&rng)}};payload=data}
  let body=payload,start=now();let end=start+o.duration
  let group=DispatchGroup(),pg=DispatchGroup(),counts=Box((Int64(0),0)),done=Box(false),samples=Box([Double]())
  pg.enter();DispatchQueue.global().async{defer{pg.leave()};while !done.read() && end-now()>0.5{Thread.sleep(forTimeInterval:0.5);let r=end-now();if r<=0 || done.read(){break};if let x=try? self.probe(min(r,self.o.timeout)){samples.update{$0.append(x)}}}}
  for _ in 0..<o.parallel{
   group.enter();DispatchQueue.global().async{
    defer{group.leave()};var bytes:Int64=0;var failed=0
    while end-now()>0.002{
     let n=UUID().uuidString
     do{let d=try self.request(upload ? "/__up?nocache=\(n)" : "/__down?bytes=\(self.o.down)&nocache=\(n)",upload ? "POST":"GET",min(self.o.timeout,end-now()),body);bytes+=Int64(body?.count ?? d.count)}
     catch{if end-now()>0.002{failed=1};break}
    };counts.update{$0.0+=bytes;$0.1+=failed}
   }
  }
  group.wait();let elapsed=now()-start;done.update{$0=true};pg.wait();let c=counts.read();guard c.0>0 else{throw SpeedError.noBytes}
  return Phase(bytes:c.0,mbps:Double(c.0)*8/elapsed/1e6,loaded:median(samples.read()),failed:c.1)
 }
 func run()throws->[String:Any]{
  let stamp=ISO8601DateFormatter().string(from:Date());var colo="",server="unknown"
  if let d=try? request("/cdn-cgi/trace","GET",o.timeout),d.count<=65536,let s=String(data:d,encoding:.utf8){
   for l in s.split(whereSeparator:\.isNewline){if l.hasPrefix("colo="){colo=String(l.dropFirst(5)).trimmingCharacters(in:.whitespaces)};if l.hasPrefix("loc="){server=String(l.dropFirst(4)).trimmingCharacters(in:.whitespaces)}}
  }
  let idle=(0..<o.samples).compactMap{_ in try? probe(o.timeout)};guard !idle.isEmpty else{throw SpeedError.noBytes}
  let m=median(idle),j=median(idle.map{abs($0-m)}),d=try phase(false),u=try phase(true)
  return ["download_mbps":d.mbps,"upload_mbps":u.mbps,"latency_ms":m,"jitter_ms":j,"loaded_latency_ms":d.loaded,"upload_loaded_latency_ms":u.loaded,"colo":colo,"server":server,"timestamp":stamp,"download_bytes":d.bytes,"upload_bytes":u.bytes,"parallel_streams":o.parallel,"failed_streams":d.failed+u.failed]
 }
}
do{
 var o=Options();let args=Array(CommandLine.arguments.dropFirst());var i=0
 while i<args.count{
  let a=args[i];i+=1
  if ["--help","-h"].contains(a){print("cfspeed-swift --parallel N --duration SEC --base-url URL --json");exit(0)}
  if ["--json","-j"].contains(a){o.json=true;continue}
  guard i<args.count else{throw SpeedError.invalid};let v=args[i];i+=1
  switch a{
  case "--parallel","-p":guard let x=Int(v) else{throw SpeedError.invalid};o.parallel=x
  case "--duration","-d":guard let x=Double(v) else{throw SpeedError.invalid};o.duration=x
  case "--http-timeout":guard let x=Double(v) else{throw SpeedError.invalid};o.timeout=x
  case "--latency-samples":guard let x=Int(v) else{throw SpeedError.invalid};o.samples=x
  case "--download-size":o.down=try size(v)
  case "--upload-size":o.up=try size(v)
  case "--base-url":o.base=v
  default:throw SpeedError.invalid
  }
 }
 let r=try SpeedClient(o).run()
 if o.json{let d=try JSONSerialization.data(withJSONObject:r,options:[.prettyPrinted,.sortedKeys]);print(String(decoding:d,as:UTF8.self))}
 else{print("Download: \(r["download_mbps"]!) Mbps\nUpload: \(r["upload_mbps"]!) Mbps\nLatency: \(r["latency_ms"]!) ms")}
}catch{FileHandle.standardError.write(Data("Speed test failed (check options and connectivity; explicit proxy is unsupported)\n".utf8));exit(1)}
