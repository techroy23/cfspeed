import java.net.*
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.http.*
import java.nio.ByteBuffer
import java.security.SecureRandom
import java.time.*
import java.util.*
import java.util.concurrent.*
import java.util.concurrent.atomic.*
import kotlin.math.*

data class Options(var parallel:Int=4,var samples:Int=20,var down:Int=10485760,var up:Int=10485760,var duration:Double=10.0,var timeout:Double=30.0,var base:String="https://speed.cloudflare.com",var proxy:String?=null,var json:Boolean=false)
fun median(xs:List<Double>):Double { val s=xs.sorted();return if(s.isEmpty()) 0.0 else (s[(s.size-1)/2]+s[s.size/2])/2 }
fun size(s:String):Int {
 val m=Regex("""^(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)$""",RegexOption.IGNORE_CASE).matchEntire(s.trim())?:error("Invalid size")
 val f=mapOf("B" to 1L,"KB" to 1000L,"MB" to 1000000L,"GB" to 1000000000L,"KIB" to 1024L,"MIB" to 1048576L,"GIB" to 1073741824L)[m.groupValues[2].uppercase(Locale.ROOT)]!!
 return Math.toIntExact(Math.multiplyExact(m.groupValues[1].toLong(),f)).also{require(it>0)}
}
fun seconds(s:Double)=Duration.ofNanos(max(1L,(s*1e9).toLong()))
class SpeedClient(private val o:Options){
 private val http:HttpClient
 private val nonce=AtomicLong()
 private val id=UUID.randomUUID().toString()
 init {
  o.parallel=o.parallel.coerceIn(1,64);require(o.samples in 1..10000&&o.duration.isFinite()&&o.timeout.isFinite()&&o.duration>0&&o.timeout>0&&o.duration<=86400&&o.timeout<=86400&&o.up in 1..(256*1048576)&&o.down>0)
  val uri=URI.create(o.base);require(uri.scheme in listOf("http","https")&&uri.host!=null&&uri.userInfo==null&&uri.query==null&&uri.fragment==null)
  o.base=o.base.trimEnd('/')
  val builder=HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).followRedirects(HttpClient.Redirect.NEVER).connectTimeout(seconds(o.timeout))
  val proxy=o.proxy
  if(proxy!=null){val p=URI.create(proxy);require(p.scheme=="http"&&p.host!=null&&p.port>0&&p.userInfo==null&&p.query==null&&p.fragment==null&&p.path in listOf("","/"));builder.proxy(ProxySelector.of(InetSocketAddress(p.host,p.port)))}
  else builder.proxy(object:ProxySelector(){override fun select(uri:URI):List<Proxy> = listOf(Proxy.NO_PROXY);override fun connectFailed(uri:URI,sa:SocketAddress,e:java.io.IOException){}})
  http=builder.build()
 }
 private fun req(path:String,method:String,data:ByteArray?,timeout:Double)=HttpRequest.newBuilder(URI.create(o.base+path)).timeout(seconds(timeout)).header("User-Agent","cfspeed/1.0").header("Accept-Encoding","identity").method(method,if(data==null) HttpRequest.BodyPublishers.noBody() else HttpRequest.BodyPublishers.ofByteArray(data)).build()
 private data class BodyResult(val count:Long,val trace:ByteArray?)
 private fun receive(path:String,method:String,data:ByteArray?,timeout:Double,collect:Boolean=false):BodyResult {
  val cap=if(method=="GET"&&!collect)o.down.toLong() else 65536L
  val sub=object:HttpResponse.BodySubscriber<BodyResult>{
   val completion=CompletableFuture<BodyResult>()
   var subscription:Flow.Subscription?=null
   var count=0L
   val trace=if(collect)ByteArrayOutputStream() else null
   override fun getBody():CompletionStage<BodyResult> = completion
   override fun onSubscribe(s:Flow.Subscription){subscription=s;s.request(1)}
   override fun onNext(items:List<ByteBuffer>){
    try{
     for(b in items){
      val n=b.remaining()
      if(n>cap-count)throw IOException("Response exceeds limit")
      count+=n
      if(trace!=null){val chunk=ByteArray(n);b.get(chunk);trace.write(chunk)}
      else b.position(b.limit())
     }
     subscription?.request(1)
    }catch(e:Exception){subscription?.cancel();completion.completeExceptionally(e)}
   }
   override fun onError(t:Throwable){completion.completeExceptionally(t)}
   override fun onComplete(){completion.complete(BodyResult(count,trace?.toByteArray()))}
  }
  val f=http.sendAsync(req(path,method,data,timeout),HttpResponse.BodyHandler<BodyResult>{sub})
  try{
   val r=f.get(max(1L,(timeout*1000).toLong()),TimeUnit.MILLISECONDS)
   require(r.statusCode() in 200..299)
   val length=r.headers().firstValueAsLong("Content-Length")
   if(method!="HEAD"&&length.isPresent&&length.asLong!=r.body().count)throw IOException("Incomplete response")
   return r.body()
  }finally{if(!f.isDone)f.cancel(true)}
 }
 private fun request(path:String,method:String,data:ByteArray?,timeout:Double):Long {
  val body=receive(path,method,data,timeout)
  return data?.size?.toLong()?:body.count
 }
 private fun probe(timeout:Double):Double{val t=System.nanoTime();request("/__down?bytes=0","HEAD",null,timeout);return (System.nanoTime()-t)/1e6}
 private data class Phase(val bytes:Long,val speed:Double,val loaded:Double,val failed:Int)
 private fun phase(upload:Boolean):Phase{
  val payload=if(upload) ByteArray(o.up).also{SecureRandom().nextBytes(it)} else null
  val start=System.nanoTime();val end=start+(o.duration*1e9).toLong();val done=AtomicBoolean()
  val pool=Executors.newFixedThreadPool(o.parallel+1)
  try{
   val loaded=pool.submit(Callable{val v=mutableListOf<Double>();while(!done.get()&&end-System.nanoTime()>500000000L){Thread.sleep(500);val r=(end-System.nanoTime())/1e9;if(done.get()||r<=0)break;try{v.add(probe(min(r,o.timeout)))}catch(_:Exception){}};median(v)})
   val workers=(0 until o.parallel).map{pool.submit(Callable{var bytes=0L;var failed=0;while(end-System.nanoTime()>2000000L){val n="$id-"+nonce.incrementAndGet();val remain=(end-System.nanoTime())/1e9;try{bytes+=request(if(upload)"/__up?nocache=$n" else "/__down?bytes="+o.down+"&nocache=$n",if(upload)"POST" else "GET",payload,min(remain,o.timeout))}catch(_:Exception){if(end-System.nanoTime()>2000000L)failed=1;break}};Pair(bytes,failed)})}
   val result=workers.map{it.get()};val elapsed=(System.nanoTime()-start)/1e9;done.set(true);val l=loaded.get();val bytes=result.sumOf{it.first};require(bytes>0);return Phase(bytes,bytes*8.0/elapsed/1e6,l,result.sumOf{it.second})
  }finally{done.set(true);pool.shutdownNow()}
 }
 fun run():Map<String,Any>{
  val stamp=Instant.now().toString();var colo="";var server="unknown"
  try{
   val trace=receive("/cdn-cgi/trace","GET",null,o.timeout,true).trace
   val valid=Regex("[A-Za-z0-9_.-]{1,64}")
   if(trace!=null)for(l in trace.toString(Charsets.UTF_8).split('\n')){
    if(l.startsWith("colo=")){val v=l.substring(5).trim();if(valid.matches(v))colo=v}
    if(l.startsWith("loc=")){val v=l.substring(4).trim();if(valid.matches(v))server=v}
   }
  }catch(_:Exception){}
  val idle=(0 until o.samples).mapNotNull{try{probe(o.timeout)}catch(_:Exception){null}};require(idle.isNotEmpty());val m=median(idle);val j=median(idle.map{abs(it-m)});val d=phase(false);val u=phase(true)
  return linkedMapOf("download_mbps" to d.speed,"upload_mbps" to u.speed,"latency_ms" to m,"jitter_ms" to j,"loaded_latency_ms" to d.loaded,"upload_loaded_latency_ms" to u.loaded,"colo" to colo,"server" to server,"timestamp" to stamp,"download_bytes" to d.bytes,"upload_bytes" to u.bytes,"parallel_streams" to o.parallel,"failed_streams" to d.failed+u.failed)
 }
}
fun quote(s:String):String=buildString{append('"');for(c in s){when{c=='"'||c=='\\'->{append('\\');append(c)};c.code<32->append("\\u%04x".format(c.code));else->append(c)}};append('"')}
fun main(args:Array<String>){try{
 val o=Options();var i=0
 while(i<args.size){val k=args[i++];if(k in listOf("--help","-h")){println("cfspeed-kotlin --parallel N --duration SEC --base-url URL --json");return};if(k in listOf("--json","-j")){o.json=true;continue};require(i<args.size);val v=args[i++];when(k){"--parallel","-p"->o.parallel=v.toInt();"--duration","-d"->o.duration=v.toDouble();"--http-timeout"->o.timeout=v.toDouble();"--latency-samples"->o.samples=v.toInt();"--download-size"->o.down=size(v);"--upload-size"->o.up=size(v);"--base-url"->o.base=v;"--proxy"->o.proxy=v;else->error("Unknown option")}}
 val r=SpeedClient(o).run();if(o.json)println(r.entries.joinToString(",\n","{\n","\n}"){(k,v)->quote(k)+": "+(if(v is String)quote(v) else v.toString())})else println("Download: "+r["download_mbps"]+" Mbps\nUpload: "+r["upload_mbps"]+" Mbps\nLatency: "+r["latency_ms"]+" ms")
}catch(_:Exception){System.err.println("Speed test failed (check options, proxy and connectivity)");kotlin.system.exitProcess(1)}}
