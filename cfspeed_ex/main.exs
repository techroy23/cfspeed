defmodule CFSpeed do
  defp now, do: System.monotonic_time(:microsecond) / 1_000_000
  defp median([]), do: 0.0
  defp median(v) do
    a = Enum.sort(v)
    n = length(a)
    (Enum.at(a, div(n-1,2)) + Enum.at(a,div(n,2))) / 2
  end
  defp nonce, do: Base.encode16(:crypto.strong_rand_bytes(12), case: :lower)
  defp number(s) do
    case Float.parse(s) do
      {v,""} -> v
      _ -> raise "Invalid number"
    end
  end
  defp size(s) do
    [_,n,u] = Regex.run(~r/^(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)$/i,s)
    f = Map.fetch!(%{"B"=>1,"KB"=>1000,"MB"=>1000000,"GB"=>1000000000,"KIB"=>1024,"MIB"=>1048576,"GIB"=>1073741824},String.upcase(u))
    x = String.to_integer(n)*f
    if x<=0 or x>2147483647, do: raise("Invalid size")
    x
  end
  defp parse([],o), do: o
  defp parse([k|xs],o) when k in ["--json","-j"], do: parse(xs,%{o|json: true})
  defp parse([k,v|xs],o) do
    next = case k do
      "--parallel" -> %{o|parallel: min(64,max(1,String.to_integer(v)))}
      "--duration" -> %{o|duration: number(v)}
      "--http-timeout" -> %{o|timeout: number(v)}
      "--latency-samples" -> %{o|samples: String.to_integer(v)}
      "--download-size" -> %{o|down: size(v)}
      "--upload-size" -> %{o|up: size(v)}
      "--base-url" -> %{o|base: v}
      _ -> raise "Unsupported option"
    end
    parse(xs,next)
  end
  defp parse(_, _), do: raise("Invalid arguments")
  defp sec(t), do: :erlang.float_to_binary(max(t,0.001), decimals: 6)
  defp request(o,path,mode,t,payload \\ "") do
    if t<=0, do: raise("Deadline")
    common = ["-q","--globoff","--silent","--fail","--proto","=http,https","--noproxy","*","--max-time",sec(t),"--header","Accept-Encoding: identity"]
    extra = if mode==:trace do
      ["--max-filesize","65536","--write-out","\n%{http_code}"]
    else
      ["--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}"] ++
        case mode do
          :head -> ["--head"]
          :up -> ["--header","Content-Type: application/octet-stream","--data-binary","@"<>payload]
          _ -> []
        end
    end
    case System.cmd("/usr/bin/timeout",["--kill-after=1s",sec(t+0.25)<>"s","/usr/bin/curl"]++common++extra++[o.base<>path],stderr_to_stdout: true) do
      {out,0} -> out
      _ -> raise "HTTP failure"
    end
  end
  defp transfer(o,path,mode,t,payload \\ "") do
    [c,d,u,l]=String.split(request(o,path,mode,t,payload))
    unless String.to_integer(c) in 200..299, do: raise("HTTP failure")
    {String.to_integer(if mode==:up, do: u, else: d),number(l)*1000}
  end
  defp probe(o,t), do: elem(transfer(o,"/__down?bytes=0",:head,t),1)
  defp attempt(f) do
    try do
      {:ok,f.()}
    rescue
      _ -> :error
    end
  end
  defp worker(o,upload,payload,deadline,bytes) do
    r=deadline-now()
    if r<=0.002 do
      {bytes,0}
    else
      n=nonce()
      path=if upload, do: "/__up?nocache="<>n, else: "/__down?bytes="<>Integer.to_string(o.down)<>"&nocache="<>n
      case attempt(fn -> transfer(o,path,if(upload,do: :up,else: :down),min(r,o.timeout),payload) end) do
        {:ok,{b,_}} -> worker(o,upload,payload,deadline,bytes+b)
        :error -> {bytes,if(deadline-now()>0.002,do: 1,else: 0)}
      end
    end
  end
  defp loaded(o,deadline,v) do
    if deadline-now()<=0.5 do
      median(v)
    else
      Process.sleep(500)
      r=deadline-now()
      if r<=0 do
        median(v)
      else
        case attempt(fn -> probe(o,min(r,o.timeout)) end) do
          {:ok,x} -> loaded(o,deadline,[x|v])
          :error -> loaded(o,deadline,v)
        end
      end
    end
  end
  defp phase(o,upload,payload) do
    start=now()
    deadline=start+o.duration
    p=Task.async(fn -> loaded(o,deadline,[]) end)
    w=for _<-1..o.parallel, do: Task.async(fn -> worker(o,upload,payload,deadline,0) end)
    res=Task.await_many(w,:infinity)
    elapsed=now()-start
    l=Task.await(p,:infinity)
    b=Enum.sum(Enum.map(res,&elem(&1,0)))
    f=Enum.sum(Enum.map(res,&elem(&1,1)))
    if b<=0, do: raise("Zero bytes")
    {b,b*8/elapsed/1.0e6,l,f}
  end
  defp trace(o) do
    case attempt(fn -> request(o,"/cdn-cgi/trace",:trace,o.timeout) end) do
      {:ok,out} ->
        ls=String.split(String.trim(out),"\n")
        if String.starts_with?(List.last(ls),"2") do
          field=fn k,d -> Enum.find_value(ls,d,fn l -> if String.starts_with?(l,k), do: String.trim(String.replace_prefix(l,k,"")) end) end
          {field.("colo=",""),field.("loc=","unknown")}
        else
          {"","unknown"}
        end
      _ -> {"","unknown"}
    end
  end
  defp fill(_,0), do: :ok
  defp fill(f,n) do
    k=min(n,65536)
    :ok=IO.binwrite(f,:crypto.strong_rand_bytes(k))
    fill(f,n-k)
  end
  def run(args) do
    o=parse(args,%{parallel: 4,samples: 20,down: 10485760,up: 10485760,duration: 10.0,timeout: 30.0,base: "https://speed.cloudflare.com",json: false})
    uri=URI.parse(o.base)
    unless o.duration>0 and o.duration<=86400 and o.timeout>0 and o.timeout<=86400 and o.samples in 1..10000 and uri.scheme in ["http","https"] and is_binary(uri.host) and uri.userinfo==nil and uri.query==nil and uri.fragment==nil and not Regex.match?(~r/\s/,o.base), do: raise("Invalid options")
    o=%{o|base: String.trim_trailing(o.base,"/")}
    stamp=DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    {colo,server}=trace(o)
    idle=Enum.flat_map(1..o.samples,fn _ -> case attempt(fn -> probe(o,o.timeout) end) do {:ok,x}->[x]; _->[] end end)
    if idle==[], do: raise("No probes")
    m=median(idle)
    j=median(Enum.map(idle,&abs(&1-m)))
    {tmp,0}=System.cmd("/usr/bin/mktemp",["-d","/tmp/cfspeed-ex-XXXXXXXX"],stderr_to_stdout: true)
    dir=String.trim(tmp)
    payload=Path.join(dir,"upload")
    try do
      File.open!(payload,[:write,:binary],fn f->fill(f,o.up) end)
      {db,dm,dl,df}=phase(o,false,payload)
      {ub,um,ul,uf}=phase(o,true,payload)
      result=%{download_mbps: dm,upload_mbps: um,latency_ms: m,jitter_ms: j,loaded_latency_ms: dl,upload_loaded_latency_ms: ul,colo: colo,server: server,timestamp: stamp,download_bytes: db,upload_bytes: ub,parallel_streams: o.parallel,failed_streams: df+uf}
      if o.json, do: IO.puts(:jiffy.encode(result)), else: IO.puts("Download: #{dm} Mbps\nUpload: #{um} Mbps\nLatency: #{m} ms")
    after
      File.rm_rf(dir)
    end
  end
end
if Enum.any?(System.argv(),&(&1 in ["--help","-h"])) do
  IO.puts("cfspeed-elixir --parallel N --duration SEC --base-url URL --json")
else
  try do
    CFSpeed.run(System.argv())
  rescue
    _ -> IO.puts(:stderr,"Speed test failed (check options and connectivity; explicit proxy is unsupported)"); System.halt(1)
  end
end
