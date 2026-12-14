import java.net.*;
import java.net.http.*;
import java.io.*;
import java.nio.ByteBuffer;
import java.time.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.*;
import java.security.SecureRandom;
import javax.net.ssl.*;

public class Main {
 static class Diagnostic extends IOException {
  final String code,phase;
  Diagnostic(String code,String phase){super(code);this.code=code;this.phase=phase;}
 }
 static boolean validTrace(String s){return s.matches("[A-Za-z0-9_.-]{1,64}");}
 static void validateResult(Map<String,Object> r)throws Diagnostic{
  for(String k:List.of("download_mbps","upload_mbps","latency_ms","jitter_ms","loaded_latency_ms","upload_loaded_latency_ms")){
   if(!(r.get(k) instanceof Number n)||!Double.isFinite(n.doubleValue())||n.doubleValue()<0)throw new Diagnostic("E_INVALID_RESULT","output");
  }
  for(String k:List.of("download_bytes","upload_bytes"))if(!(r.get(k) instanceof Long n)||n<=0)throw new Diagnostic("E_INVALID_RESULT","output");
  int p=(Integer)r.get("parallel_streams"),w=(Integer)r.get("failed_streams");
  if(p<1||p>64||w<0||w>2*p)throw new Diagnostic("E_INVALID_RESULT","output");
 }
 static Diagnostic failure(Throwable e,String phase){
  for(Throwable t=e;t!=null;t=t.getCause()){
   if(t instanceof Diagnostic d)return new Diagnostic(d.code,phase);
   if(t instanceof ArithmeticException)return new Diagnostic("E_ARITHMETIC",phase);
   if(t instanceof InterruptedException)return new Diagnostic("E_CANCELLED",phase);
  }
  return new Diagnostic("E_TRANSPORT",phase);
 }
 static class Options {int parallel=4,samples=20,down=10485760,up=10485760;double duration=10,timeout=30;String base="https://speed.cloudflare.com",proxy=null;boolean json=false;}
 static int size(String s){var m=java.util.regex.Pattern.compile("(?i)^(\\d+)\\s*(B|KB|MB|GB|KiB|MiB|GiB)$").matcher(s.trim());if(!m.matches())throw new IllegalArgumentException();long factor=switch(m.group(2).toUpperCase(Locale.ROOT)){case "B"->1;case "KB"->1000;case "MB"->1000000;case "GB"->1000000000;case "KIB"->1024;case "MIB"->1048576;default->1073741824;};int n=Math.toIntExact(Math.multiplyExact(Long.parseLong(m.group(1)),factor));if(n<=0)throw new IllegalArgumentException();return n;}
 static double median(List<Double> v){if(v.isEmpty())return 0;var s=new ArrayList<>(v);Collections.sort(s);return (s.get((s.size()-1)/2)+s.get(s.size()/2))/2;}
 static Duration seconds(double s){return Duration.ofNanos(Math.max(1,(long)(s*1e9)));}
 static class Client {
  final Options o;final HttpClient http;final AtomicLong nonce=new AtomicLong();final String id=UUID.randomUUID().toString();
  Client(Options o){this.o=o;o.parallel=Math.max(1,Math.min(64,o.parallel));if(!Double.isFinite(o.duration)||!Double.isFinite(o.timeout)||o.duration<=0||o.timeout<=0||o.duration>86400||o.timeout>86400||o.samples<=0||o.samples>10000||o.up<=0||o.up>256*1048576||o.down<=0)throw new IllegalArgumentException();
   URI base=URI.create(o.base);if(!List.of("http","https").contains(base.getScheme())||base.getHost()==null||base.getUserInfo()!=null||base.getQuery()!=null||base.getFragment()!=null)throw new IllegalArgumentException();o.base=o.base.replaceAll("/+$","");
   var builder=HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).followRedirects(HttpClient.Redirect.NEVER).connectTimeout(seconds(o.timeout));
   if(o.proxy!=null){URI p=URI.create(o.proxy);if(!"http".equals(p.getScheme())||p.getHost()==null||p.getUserInfo()!=null||p.getPort()<1||p.getPort()>65535||p.getQuery()!=null||p.getFragment()!=null||!List.of("","/").contains(p.getPath()))throw new IllegalArgumentException("Only unauthenticated HTTP proxy supported");builder.proxy(ProxySelector.of(new InetSocketAddress(p.getHost(),p.getPort())));}
   else builder.proxy(new ProxySelector(){public List<Proxy> select(URI uri){return List.of(Proxy.NO_PROXY);}public void connectFailed(URI u,SocketAddress a,IOException e){}});
   http=builder.build();
  }
  HttpRequest req(String path,String method,byte[] data,double timeout){return HttpRequest.newBuilder(URI.create(o.base+path)).timeout(seconds(timeout)).header("User-Agent","cfspeed/1.0").header("Accept-Encoding","identity").method(method,data==null?HttpRequest.BodyPublishers.noBody():HttpRequest.BodyPublishers.ofByteArray(data)).build();}
  static void success(int status)throws IOException{if(status<200||status>=300)throw new IOException("HTTP failure");}
  record Body(long count,byte[] trace){}
  Body receive(String path,String method,byte[] data,double timeout,boolean collect)throws Exception{
   long cap=method.equals("GET")&&!collect?o.down:65536;
   var sub=new HttpResponse.BodySubscriber<Body>(){
    final CompletableFuture<Body> result=new CompletableFuture<>();
    Flow.Subscription subscription;long count=0;
    final ByteArrayOutputStream trace=collect?new ByteArrayOutputStream():null;
    public CompletionStage<Body> getBody(){return result;}
    public void onSubscribe(Flow.Subscription s){subscription=s;s.request(1);}
    public void onNext(List<ByteBuffer> chunks){
     try{
      for(var b:chunks){int n=b.remaining();if(n>cap-count)throw new Diagnostic("E_RESPONSE_LIMIT","transport");
       count+=n;if(trace!=null){byte[] part=new byte[n];b.get(part);trace.write(part);}else b.position(b.limit());}
      subscription.request(1);
     }catch(Exception e){subscription.cancel();result.completeExceptionally(e);}
    }
    public void onError(Throwable e){result.completeExceptionally(e);}
    public void onComplete(){result.complete(new Body(count,trace==null?null:trace.toByteArray()));}
   };
   var future=http.sendAsync(req(path,method,data,timeout),info->sub);
   try{
    var r=future.get(Math.max(1,(long)(timeout*1000)),TimeUnit.MILLISECONDS);success(r.statusCode());
    var length=r.headers().firstValueAsLong("Content-Length");
    if(!method.equals("HEAD")&&length.isPresent()&&length.getAsLong()!=r.body().count())throw new Diagnostic("E_RESPONSE_INVALID","transport");
    return r.body();
   }finally{if(!future.isDone())future.cancel(true);}
  }
  long request(String path,String method,byte[] data,double timeout)throws Exception{
   Body r=receive(path,method,data,timeout,false);return data==null?r.count():data.length;
  }
  double probe(double timeout)throws Exception{long t=System.nanoTime();request("/__down?bytes=0","HEAD",null,timeout);return (System.nanoTime()-t)/1e6;}
  record Worker(long bytes,int failures){} record Phase(long bytes,double speed,double loaded,int failures){}
  Phase phase(boolean upload)throws Exception{
   byte[] payload=upload?new byte[o.up]:null;if(upload)new SecureRandom().nextBytes(payload);
   long start=System.nanoTime(),end=start+(long)(o.duration*1e9);AtomicBoolean done=new AtomicBoolean();String phase=upload?"upload":"download";AtomicReference<Diagnostic> firstFailure=new AtomicReference<>();
   ExecutorService pool=Executors.newFixedThreadPool(o.parallel+1);
   try{
    Future<Double> loaded=pool.submit(()->{var values=new ArrayList<Double>();while(!done.get()&&end-System.nanoTime()>500_000_000L){Thread.sleep(500);double r=(end-System.nanoTime())/1e9;if(done.get()||r<=0)break;try{values.add(probe(Math.min(r,o.timeout)));}catch(Exception ignored){}}return median(values);});
    var workers=new ArrayList<Future<Worker>>();
    for(int i=0;i<o.parallel;i++)workers.add(pool.submit(()->{long bytes=0;int failed=0;while(end-System.nanoTime()>2_000_000L){String n=id+"-"+nonce.incrementAndGet();double r=(end-System.nanoTime())/1e9;try{bytes=Math.addExact(bytes,request(upload?"/__up?nocache="+n:"/__down?bytes="+o.down+"&nocache="+n,upload?"POST":"GET",payload,Math.min(r,o.timeout)));}catch(ArithmeticException e){throw new Diagnostic("E_ARITHMETIC",phase);}catch(Exception e){if(end-System.nanoTime()>2_000_000L){failed=1;firstFailure.compareAndSet(null,failure(e,phase));}break;}}return new Worker(bytes,failed);}));
    long bytes=0;int failed=0;for(var w:workers){var x=w.get();bytes=Math.addExact(bytes,x.bytes());failed+=x.failures();}double elapsed=(System.nanoTime()-start)/1e9;done.set(true);double lat=loaded.get();if(bytes==0)throw firstFailure.get()!=null?firstFailure.get():new Diagnostic("E_TRANSPORT",phase);if(elapsed<=0||!Double.isFinite(elapsed))throw new Diagnostic("E_INVALID_RESULT",phase);return new Phase(bytes,bytes*8.0/elapsed/1e6,lat,failed);
   }catch(Exception e){throw failure(e,phase);}finally{done.set(true);pool.shutdownNow();}
  }
  Map<String,Object> run()throws Exception{
   String ts=Instant.now().toString(),colo="",server="unknown";
   try{var r=receive("/cdn-cgi/trace","GET",null,o.timeout,true);String body=new String(r.trace(),java.nio.charset.StandardCharsets.UTF_8);
    for(String l:body.split("\n")){if(l.startsWith("colo=")){String v=l.substring(5).trim();if(validTrace(v))colo=v;}if(l.startsWith("loc=")){String v=l.substring(4).trim();if(validTrace(v))server=v;}}
   }catch(Exception ignored){}
   var idle=new ArrayList<Double>();for(int i=0;i<o.samples;i++)try{idle.add(probe(o.timeout));}catch(Exception ignored){}
   if(idle.isEmpty())throw new Diagnostic("E_TRANSPORT","latency");double m=median(idle);double j=median(idle.stream().map(v->Math.abs(v-m)).toList());
   var d=phase(false);var u=phase(true);Map<String,Object> r=new LinkedHashMap<>();
   r.put("download_mbps",d.speed);r.put("upload_mbps",u.speed);r.put("latency_ms",m);r.put("jitter_ms",j);r.put("loaded_latency_ms",d.loaded);r.put("upload_loaded_latency_ms",u.loaded);r.put("colo",colo);r.put("server",server);r.put("timestamp",ts);r.put("download_bytes",d.bytes);r.put("upload_bytes",u.bytes);r.put("parallel_streams",o.parallel);r.put("failed_streams",d.failures+u.failures);validateResult(r);return r;
  }
 }
 static String quote(String s){StringBuilder b=new StringBuilder("\"");for(char c:s.toCharArray()){if(c=='"'||c=='\\')b.append('\\').append(c);else if(c<32)b.append(String.format("\\u%04x",(int)c));else b.append(c);}return b.append('"').toString();}
 static String json(Map<String,Object> r){StringJoiner j=new StringJoiner(",\n","{\n","\n}");r.forEach((k,v)->j.add("  "+quote(k)+": "+(v instanceof String?quote((String)v):v.toString())));return j.toString();}
 public static void main(String[] a){try{Options o=new Options();for(int i=0;i<a.length;i++){String k=a[i];if(k.equals("--help")||k.equals("-h")){System.out.println("cfspeed-java [--parallel N] [--duration SEC] [--base-url URL] [--json]");return;}if(k.equals("--json")||k.equals("-j")){o.json=true;continue;}if(++i==a.length)throw new IllegalArgumentException();String v=a[i];switch(k){case "--parallel","-p"->o.parallel=Integer.parseInt(v);case "--duration","-d"->o.duration=Double.parseDouble(v);case "--http-timeout"->o.timeout=Double.parseDouble(v);case "--latency-samples"->o.samples=Integer.parseInt(v);case "--download-size"->o.down=size(v);case "--upload-size"->o.up=size(v);case "--base-url"->o.base=v;case "--proxy"->o.proxy=v;default->throw new IllegalArgumentException();}}var r=new Client(o).run();if(o.json)System.out.println(json(r));else System.out.printf("Download: %s Mbps%nUpload: %s Mbps%nLatency: %s ms%nColo: %s%n",r.get("download_mbps"),r.get("upload_mbps"),r.get("latency_ms"),r.get("colo"));if(System.out.checkError())throw new Diagnostic("E_OUTPUT_WRITE","output");}
 catch(Exception e){Diagnostic d=e instanceof Diagnostic x?x:e instanceof IllegalArgumentException||e instanceof ArithmeticException?new Diagnostic("E_INVALID_CONFIG","config"):new Diagnostic("E_UNEXPECTED","run");System.err.println("cfspeed ERROR "+d.code+" port=java phase="+d.phase);System.exit(1);}}
}
