require 'net/http'
require 'uri'
require 'json'
require 'time'
require 'securerandom'
require 'openssl'
require 'timeout'
def median(xs)
  s=xs.sort;n=s.size;n==0 ? 0.0 : (s[(n-1)/2]+s[n/2])/2.0
end
def clock; Process.clock_gettime(Process::CLOCK_MONOTONIC);end
def size_arg(s)
  m=/\A(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)\z/i.match(s.strip) or raise 'Invalid size'
  n=m[1].to_i*{'B'=>1,'KB'=>1000,'MB'=>1000000,'GB'=>1000000000,'KIB'=>1024,'MIB'=>1048576,'GIB'=>1073741824}.fetch(m[2].upcase)
  raise 'Invalid size' unless n.between?(1,2147483647)
  n
end
class SpeedClient
  def initialize(o={})
    @o={parallel:4,samples:20,down:10485760,up:10485760,duration:10.0,timeout:30.0,base:'https://speed.cloudflare.com',proxy:nil,insecure:false}.merge(o)
    @o[:parallel]=@o[:parallel].clamp(1,64)
    raise 'Invalid options' unless [:duration,:timeout].all?{|k|@o[k].finite?&&@o[k]>0&&@o[k]<=86400}&&@o[:samples].between?(1,10000)
    @base=URI.parse(@o[:base]);raise 'Invalid base' unless %w[http https].include?(@base.scheme)&&@base.host&&!@base.userinfo&&!@base.query&&!@base.fragment
    @origin=@o[:base].sub(%r{/+\z},'')
    @proxy=URI.parse(@o[:proxy]) if @o[:proxy]
    raise 'Invalid proxy' if @proxy&&(@proxy.scheme!='http'||!@proxy.host||@proxy.userinfo)
  end
  def request(path,method,limit,payload=nil,collect=false)
    raise 'Deadline' if limit<=0
    u=URI.parse(@origin+path)
    h=Net::HTTP.new(u.host,u.port,@proxy&.host,@proxy&.port)
    h.use_ssl=u.scheme=='https';h.verify_mode=OpenSSL::SSL::VERIFY_NONE if @o[:insecure]
    h.open_timeout=limit;h.read_timeout=limit;h.write_timeout=limit;h.max_retries=0
    req=case method;when :head then Net::HTTP::Head.new(u.request_uri);when :post then Net::HTTP::Post.new(u.request_uri);else Net::HTTP::Get.new(u.request_uri);end
    req['Accept-Encoding']='identity';req['User-Agent']='cfspeed/1.0';req.body=payload if payload
    bytes=0;body=''.b
    # Timeout bounds the complete transaction, not just individual reads.
    Timeout.timeout(limit) do
      h.start do |http|
        http.request(req) do |r|
          raise 'HTTP failure' unless r.is_a?(Net::HTTPSuccess)
          r.read_body do |chunk|
            bytes+=chunk.bytesize
            if collect
              raise 'Oversized trace' if bytes>65536
              body<<chunk
            end
          end
        end
      end
    end
    [payload ? payload.bytesize : bytes,body]
  end
  def probe(limit)
    t=clock;request('/__down?bytes=0',:head,limit);(clock-t)*1000
  end
  def phase(upload)
    payload=upload ? SecureRandom.random_bytes(@o[:up]) : nil
    start=clock;deadline=start+@o[:duration];done=false;lock=Mutex.new
    loaded=Thread.new do
      v=[]
      while !lock.synchronize{done}&&deadline-clock>0.5
        sleep 0.5;r=deadline-clock;break if r<=0||lock.synchronize{done}
        begin;v<<probe([r,@o[:timeout]].min);rescue StandardError;end
      end
      median(v)
    end
    workers=Array.new(@o[:parallel]) do
      Thread.new do
        bytes=0;failed=0
        while (r=deadline-clock)>0.002
          n=SecureRandom.hex(12)
          begin
            b,_=request(upload ? "/__up?nocache=#{n}" : "/__down?bytes=#{@o[:down]}&nocache=#{n}",upload ? :post : :get,[r,@o[:timeout]].min,payload)
            bytes+=b
          rescue StandardError
            failed=1 if deadline-clock>0.002
            break
          end
        end
        [bytes,failed]
      end
    end
    results=workers.map(&:value);elapsed=clock-start;lock.synchronize{done=true};l=loaded.value
    bytes=results.sum{|v|v[0]};raise 'Zero successful bytes' unless bytes>0
    [bytes,bytes*8.0/elapsed/1e6,l,results.sum{|v|v[1]}]
  ensure
    lock.synchronize{done=true} if lock
    workers&.each(&:join);loaded&.join
  end
  def run
    stamp=Time.now.utc.iso8601;colo='';server='unknown'
    begin
      _,body=request('/cdn-cgi/trace',:get,@o[:timeout],nil,true)
      body.lines.each{|l|colo=l[5..].strip if l.start_with?('colo=');server=l[4..].strip if l.start_with?('loc=')}
    rescue StandardError
    end
    idle=Array.new(@o[:samples]){begin;probe(@o[:timeout]);rescue StandardError;nil;end}.compact
    raise 'All probes failed' if idle.empty?
    m=median(idle);j=median(idle.map{|v|(v-m).abs})
    db,dm,dl,df=phase(false);ub,um,ul,uf=phase(true)
    {download_mbps:dm,upload_mbps:um,latency_ms:m,jitter_ms:j,loaded_latency_ms:dl,upload_loaded_latency_ms:ul,colo:colo,server:server,timestamp:stamp,download_bytes:db,upload_bytes:ub,parallel_streams:@o[:parallel],failed_streams:df+uf}
  end
end
if $PROGRAM_NAME==__FILE__
  begin
    o={};json=false;args=ARGV.dup
    until args.empty?
      k=args.shift
      if %w[--help -h].include?(k);puts 'cfspeed.rb --parallel N --duration SEC --base-url URL --json';exit 0;end
      if %w[--json -j].include?(k);json=true;next;end
      if %w[--insecure -k].include?(k);o[:insecure]=true;next;end
      v=args.shift or raise 'Missing option'
      case k
      when '--parallel','-p';o[:parallel]=Integer(v)
      when '--duration','-d';o[:duration]=Float(v)
      when '--http-timeout';o[:timeout]=Float(v)
      when '--latency-samples';o[:samples]=Integer(v)
      when '--download-size';o[:down]=size_arg(v)
      when '--upload-size';o[:up]=size_arg(v)
      when '--base-url';o[:base]=v
      when '--proxy';o[:proxy]=v
      else raise 'Unknown option'
      end
    end
    r=SpeedClient.new(o).run
    if json;puts JSON.pretty_generate(r);else;puts "Download: %.2f Mbps\nUpload: %.2f Mbps\nLatency: %.2f ms"%r.values_at(:download_mbps,:upload_mbps,:latency_ms);end
  rescue StandardError
    warn 'Speed test failed (check options, proxy and connectivity)';exit 1
  end
end
