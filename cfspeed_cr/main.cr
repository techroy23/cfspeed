require "json"
require "uri"
require "random/secure"
require "file_utils"
class Options
  property parallel = 4
  property samples = 20
  property down = 10485760
  property up = 10485760
  property duration = 10.0
  property timeout = 30.0
  property base = "https://speed.cloudflare.com"
  property output_json = false
end
def now : Float64
  Time.monotonic.total_seconds
end
def median(v : Array(Float64)) : Float64
  return 0.0 if v.empty?
  s=v.sort
  (s[(s.size-1)//2]+s[s.size//2])/2
end
def size_arg(s : String) : Int32
  m=/\A(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)\z/i.match(s.strip) || raise "Invalid size"
  f={"B"=>1_i64,"KB"=>1000_i64,"MB"=>1000000_i64,"GB"=>1000000000_i64,"KIB"=>1024_i64,"MIB"=>1048576_i64,"GIB"=>1073741824_i64}[m[2].upcase]
  n=m[1].to_i64
  raise "Invalid size" unless n>0 && n<=Int32::MAX//f
  (n*f).to_i32
end
class SpeedClient
  def initialize(@o : Options)
    @o.parallel=@o.parallel.clamp(1,64)
    raise "Invalid options" unless @o.duration>0 && @o.duration<=86400 && @o.timeout>0 && @o.timeout<=86400 && @o.samples.in?(1..10000)
    u=URI.parse(@o.base)
    raise "Invalid URL" unless u.scheme.in?("http","https") && u.host && u.user.nil? && u.password.nil? && u.query.nil? && u.fragment.nil?
    @o.base=@o.base.rstrip('/')
  end
  private def request(path : String,mode : String,limit : Float64,payload : String="") : String
    raise "Deadline" if limit<=0
    args=["-q","--globoff","--silent","--fail","--proto","=http,https","--noproxy","*","--proxy","","--max-time",sprintf("%.6f",Math.max(limit,0.001)),"--header","Accept-Encoding: identity"]
    if mode=="trace"
      args.concat(["--max-filesize","65536","--write-out","\n%{http_code}"])
    else
      args.concat(["--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}"])
      args << "--head" if mode=="head"
      args.concat(["--header","Content-Type: application/octet-stream","--data-binary","@"+payload]) if mode=="up"
    end
    args << @o.base+path
    output=IO::Memory.new
    status=Process.run("curl",args,output:output,error:Process::Redirect::Close)
    raise "HTTP failure" unless status.success?
    output.to_s
  end
  private def transfer(path,mode,limit,payload="")
    p=request(path,mode,limit,payload).split
    raise "HTTP failure" unless p.size==4 && p[0].to_i.in?(200..299)
    {p[mode=="up" ? 2 : 1].to_i64,p[3].to_f*1000}
  end
  private def probe(t)
    transfer("/__down?bytes=0","head",t)[1]
  end
  private def phase(upload : Bool,payload : String)
    start=now;deadline=start+@o.duration
    done=false
    workers=Channel(Tuple(Int64,Int32)).new(@o.parallel)
    loaded=Channel(Float64).new(1)
    spawn do
      v=[] of Float64
      while !done && deadline-now>0.5
        sleep 0.5.seconds
        remain=deadline-now
        break if done || remain<=0
        begin
          v << probe(Math.min(remain,@o.timeout))
        rescue
        end
      end
      loaded.send(median(v))
    end
    @o.parallel.times do
      spawn do
        bytes=0_i64;failed=0
        while deadline-now>0.002
          n=Random::Secure.hex(12)
          begin
            r=transfer(upload ? "/__up?nocache="+n : "/__down?bytes="+@o.down.to_s+"&nocache="+n,upload ? "up" : "down",Math.min(deadline-now,@o.timeout),payload)
            bytes+=r[0]
          rescue
            failed=1 if deadline-now>0.002
            break
          end
        end
        workers.send({bytes,failed})
      end
    end
    bytes=0_i64;failed=0
    @o.parallel.times do
      r=workers.receive;bytes+=r[0];failed+=r[1]
    end
    elapsed=now-start;done=true;l=loaded.receive
    raise "Zero bytes" if bytes==0
    {bytes,bytes*8.0/elapsed/1e6,l,failed}
  end
  def run
    stamp=Time.utc.to_rfc3339;colo="";server="unknown"
    begin
      l=request("/cdn-cgi/trace","trace",@o.timeout).lines
      if l.last.strip.to_i.in?(200..299)
        l.each do |line|
          colo=line[5..].strip if line.starts_with?("colo=")
          server=line[4..].strip if line.starts_with?("loc=")
        end
      end
    rescue
    end
    idle=[] of Float64
    @o.samples.times do
      begin
        idle << probe(@o.timeout)
      rescue
      end
    end
    raise "No probes" if idle.empty?
    m=median(idle);j=median(idle.map{|x|(x-m).abs})
    File.tempfile("cfspeed-cr") do |f|
      remain=@o.up
      while remain>0
        n=Math.min(remain,65536);f.write(Random::Secure.random_bytes(n));remain-=n
      end
      f.flush
      d=phase(false,f.path);u=phase(true,f.path)
      r={download_mbps:d[1],upload_mbps:u[1],latency_ms:m,jitter_ms:j,loaded_latency_ms:d[2],upload_loaded_latency_ms:u[2],colo:colo,server:server,timestamp:stamp,download_bytes:d[0],upload_bytes:u[0],parallel_streams:@o.parallel,failed_streams:d[3]+u[3]}
      if @o.output_json
        puts r.to_json
      else
        puts "Download: #{d[1]} Mbps\nUpload: #{u[1]} Mbps\nLatency: #{m} ms"
      end
    end
  end
end
begin
  o=Options.new;i=0
  while i<ARGV.size
    k=ARGV[i];i+=1
    if k.in?("--help","-h")
      puts "cfspeed-cr --parallel N --duration SEC --base-url URL --json";exit 0
    end
    if k.in?("--json","-j")
      o.output_json=true;next
    end
    v=ARGV[i]? || raise "Missing option";i+=1
    case k
    when "--parallel","-p";o.parallel=v.to_i
    when "--duration","-d";o.duration=v.to_f
    when "--http-timeout";o.timeout=v.to_f
    when "--latency-samples";o.samples=v.to_i
    when "--download-size";o.down=size_arg(v)
    when "--upload-size";o.up=size_arg(v)
    when "--base-url";o.base=v
    else;raise "Unsupported option"
    end
  end
  SpeedClient.new(o).run
rescue
  STDERR.puts "Speed test failed (check options and connectivity; explicit proxy is unsupported)"
  exit 1
end
