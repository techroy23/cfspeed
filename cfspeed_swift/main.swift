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
struct ResponseData {var count=0;var data=Data()}
final class PendingResponse:@unchecked Sendable {
 let cap:Int,collect:Bool,head:Bool
 let done=DispatchSemaphore(value:0)
 let result=Box<Result<ResponseData,Error>?>(nil)
 // The session delegate queue is serial. No worker accesses these fields.
 var response=ResponseData(),expected:Int64 = -1,accepted=false
 init(cap:Int,collect:Bool,head:Bool){self.cap=cap;self.collect=collect;self.head=head}
 func complete(_ value:Result<ResponseData,Error>){
  result.update{if $0==nil{$0=value;done.signal()}}
 }
}
final class StreamingDelegate:NSObject,URLSessionDataDelegate,@unchecked Sendable {
 let pending=Box([Int:PendingResponse]())
 func register(_ task:URLSessionTask,_ state:PendingResponse){pending.update{$0[task.taskIdentifier]=state}}
 func remove(_ task:URLSessionTask)->PendingResponse?{
  var state:PendingResponse?;pending.update{state=$0.removeValue(forKey:task.taskIdentifier)};return state
 }
 func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){completionHandler(nil)}
 func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,completionHandler:@escaping (URLSession.ResponseDisposition)->Void){
  guard let state=pending.read()[dataTask.taskIdentifier] else{completionHandler(.cancel);return}
  guard let h=response as? HTTPURLResponse,(200...299).contains(h.statusCode) else{state.complete(.failure(SpeedError.http));completionHandler(.cancel);return}
  state.expected=state.head ? 0 : response.expectedContentLength
  if state.expected>Int64(state.cap){state.complete(.failure(SpeedError.http));completionHandler(.cancel);return}
  state.accepted=true;completionHandler(.allow)
 }
 func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data){
  guard let state=pending.read()[dataTask.taskIdentifier] else{dataTask.cancel();return}
  guard data.count<=state.cap-state.response.count else{state.complete(.failure(SpeedError.http));dataTask.cancel();return}
  state.response.count+=data.count
  if state.collect{state.response.data.append(data)}
 }
 func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){
  guard let state=remove(task) else{return}
  if let error=error{state.complete(.failure(error))}
  else if !state.accepted || (state.expected>=0 && state.expected != Int64(state.response.count)){state.complete(.failure(SpeedError.http))}
  else{state.complete(.success(state.response))}
 }
}
func validTrace(_ s:String)->Bool {
 let b=s.utf8
 return !b.isEmpty && b.count<=64 && b.allSatisfy{($0>=65 && $0<=90)||($0>=97 && $0<=122)||($0>=48 && $0<=57)||[45,46,95].contains($0)}
}
final class SpeedClient:@unchecked Sendable {
 let o:Options;let session:URLSession;let transport:StreamingDelegate
 init(_ options:Options)throws{
  var v=options;v.parallel=min(64,max(1,v.parallel))
  guard v.duration.isFinite,v.timeout.isFinite,v.duration>0,v.timeout>0,v.duration<=86400,v.timeout<=86400,(1...10000).contains(v.samples),v.up>0,v.up<=256*1048576,v.down>0,v.down<=Int(Int32.max),
   let url=URLComponents(string:v.base),let scheme=url.scheme,["http","https"].contains(scheme),url.host != nil,url.user==nil,url.password==nil,url.query==nil,url.fragment==nil else{throw SpeedError.invalid}
  while v.base.hasSuffix("/"){v.base.removeLast()};o=v
  let cfg=URLSessionConfiguration.ephemeral;cfg.connectionProxyDictionary=[:];cfg.httpMaximumConnectionsPerHost=v.parallel+2;cfg.timeoutIntervalForRequest=v.timeout;cfg.timeoutIntervalForResource=v.timeout
  let delegate=StreamingDelegate();transport=delegate
  let queue=OperationQueue();queue.maxConcurrentOperationCount=1
  session=URLSession(configuration:cfg,delegate:delegate,delegateQueue:queue)
 }
 deinit{session.invalidateAndCancel()}
 private func request(_ path:String,_ method:String,_ limit:Double,_ payload:Data?=nil)throws->ResponseData{
  guard limit>0,let url=URL(string:o.base+path) else{throw SpeedError.deadline}
  var req=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:limit)
  req.httpMethod=method;req.setValue("identity",forHTTPHeaderField:"Accept-Encoding");req.setValue("cfspeed/1.0",forHTTPHeaderField:"User-Agent")
  if let p=payload{req.httpBody=p;req.setValue("application/octet-stream",forHTTPHeaderField:"Content-Type")}
  let collect=path=="/cdn-cgi/trace",cap=method=="GET" && !collect ? o.down : 65536
  let state=PendingResponse(cap:cap,collect:collect,head:method=="HEAD")
  let task=session.dataTask(with:req)
  transport.register(task,state);task.resume()
  defer{_ = transport.remove(task)}
  if state.done.wait(timeout:.now()+limit) == .timedOut{task.cancel();throw SpeedError.deadline}
  guard let r=state.result.read() else{throw SpeedError.http}
  return try r.get()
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
  if let d=try? request("/cdn-cgi/trace","GET",o.timeout),let s=String(data:d.data,encoding:.utf8){
   for l in s.split(separator:"\n"){if l.hasPrefix("colo="){let v=String(l.dropFirst(5)).trimmingCharacters(in:.whitespacesAndNewlines);if validTrace(v){colo=v}};if l.hasPrefix("loc="){let v=String(l.dropFirst(4)).trimmingCharacters(in:.whitespacesAndNewlines);if validTrace(v){server=v}}}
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
