using Dates, Random, Statistics
using JSON

now_s() = time_ns() / 1e9
med(x) = isempty(x) ? 0.0 : median(x)
nonce() = bytes2hex(rand(RandomDevice(), UInt8, 12))
bad() = error("Invalid options or HTTP failure")
function size_arg(s)
    m = match(r"^(\d+)\s*(B|KB|MB|GB|KiB|MiB|GiB)$"i, s)
    isnothing(m) && bad()
    f = Dict("B"=>1,"KB"=>1000,"MB"=>1000000,"GB"=>1000000000,"KIB"=>1024,"MIB"=>1048576,"GIB"=>1073741824)[uppercase(m.captures[2])]
    n = parse(Int64,m.captures[1])
    0 < n <= div(2147483647,f) || bad()
    Int(n*f)
end
function options(args)
    o=Dict{Symbol,Any}(:parallel=>4,:samples=>20,:down=>10485760,:up=>10485760,:duration=>10.0,:timeout=>30.0,:base=>"https://speed.cloudflare.com",:json=>false)
    i=1
    while i<=length(args)
        k=args[i];i+=1
        if k in ("--json","-j")
            o[:json]=true
            continue
        end
        i<=length(args)||bad()
        v=args[i];i+=1
        if k=="--parallel"
            o[:parallel]=clamp(parse(Int,v),1,64)
        elseif k=="--duration"
            o[:duration]=parse(Float64,v)
        elseif k=="--http-timeout"
            o[:timeout]=parse(Float64,v)
        elseif k=="--latency-samples"
            o[:samples]=parse(Int,v)
        elseif k=="--download-size"
            o[:down]=size_arg(v)
        elseif k=="--upload-size"
            o[:up]=size_arg(v)
        elseif k=="--base-url"
            o[:base]=v
        else
            bad()
        end
    end
    0<o[:duration]<=86400 && 0<o[:timeout]<=86400 && 1<=o[:samples]<=10000 || bad()
    occursin(r"^https?://[^/@?#\s]+",o[:base]) && !occursin(r"[@?#\s]",o[:base]) || bad()
    o[:base]=rstrip(o[:base],'/')
    o
end
function request(o,path,mode,t,payload="")
    t>0||bad()
    args=["/usr/bin/timeout","--kill-after=1s",string(t+0.25,"s"),"/usr/bin/curl","-q","--globoff","--silent","--fail","--proto","=http,https","--noproxy","*","--max-time",string(max(t,0.001)),"--header","Accept-Encoding: identity"]
    if mode==:trace
        append!(args,["--max-filesize","65536","--write-out","\n%{http_code}"])
    else
        append!(args,["--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}"])
        mode==:head && push!(args,"--head")
        mode==:up && append!(args,["--header","Content-Type: application/octet-stream","--data-binary","@"*payload])
    end
    push!(args,o[:base]*path)
    read(pipeline(Cmd(args);stderr=devnull),String)
end
function transfer(o,path,mode,t,payload="")
    v=split(request(o,path,mode,t,payload))
    length(v)==4||bad()
    200<=parse(Int,v[1])<300||bad()
    (parse(Int64,v[mode==:up ? 3 : 2]),parse(Float64,v[4])*1000)
end
probe(o,t)=last(transfer(o,"/__down?bytes=0",:head,t))
function worker(o,upload,payload,deadline)
    b=Int64(0)
    while deadline-now_s()>0.002
        n=nonce()
        path=upload ? "/__up?nocache="*n : "/__down?bytes="*string(o[:down])*"&nocache="*n
        try
            x,_=transfer(o,path,upload ? :up : :down,min(o[:timeout],deadline-now_s()),payload)
            b+=x
        catch
            return (b,deadline-now_s()>0.002 ? 1 : 0)
        end
    end
    (b,0)
end
function loaded(o,deadline)
    v=Float64[]
    while deadline-now_s()>0.5
        sleep(0.5)
        r=deadline-now_s()
        r>0||break
        try
            push!(v,probe(o,min(r,o[:timeout])))
        catch
        end
    end
    med(v)
end
function phase(o,upload,payload)
    start=now_s()
    deadline=start+o[:duration]
    p=@async loaded(o,deadline)
    workers=Task[]
    for _ in 1:o[:parallel]
        push!(workers,@async worker(o,upload,payload,deadline))
    end
    results=fetch.(workers)
    elapsed=now_s()-start
    l=fetch(p)
    b=sum(first.(results));f=sum(last.(results))
    b>0||bad()
    (b,b*8/elapsed/1e6,l,f)
end
function trace_info(o)
    try
        ls=split(strip(request(o,"/cdn-cgi/trace",:trace,o[:timeout])),'\n')
        startswith(last(ls),"2")||bad()
        colo="";server="unknown"
        for l in ls
            startswith(l,"colo=")&&(colo=strip(l[6:end]))
            startswith(l,"loc=")&&(server=strip(l[5:end]))
        end
        (colo,server)
    catch
        ("","unknown")
    end
end
function main(args)
    if any(x->x in ("--help","-h"),args)
        println("cfspeed-julia --parallel N --duration SEC --base-url URL --json")
        return
    end
    o=options(args)
    stamp=Dates.format(Dates.now(Dates.UTC),dateformat"yyyy-mm-ddTHH:MM:SS")*"Z"
    colo,server=trace_info(o)
    idle=Float64[]
    for _ in 1:o[:samples]
        try
            push!(idle,probe(o,o[:timeout]))
        catch
        end
    end
    isempty(idle)&&bad()
    m=med(idle);j=med(abs.(idle.-m))
    mktempdir() do dir
        payload=joinpath(dir,"upload")
        open(payload,"w") do f
            n=o[:up]
            while n>0
                k=min(n,65536)
                write(f,rand(RandomDevice(),UInt8,k))
                n-=k
            end
        end
        db,dm,dl,df=phase(o,false,payload)
        ub,um,ul,uf=phase(o,true,payload)
        r=(download_mbps=dm,upload_mbps=um,latency_ms=m,jitter_ms=j,loaded_latency_ms=dl,upload_loaded_latency_ms=ul,colo=colo,server=server,timestamp=stamp,download_bytes=db,upload_bytes=ub,parallel_streams=o[:parallel],failed_streams=df+uf)
        if o[:json]
            println(JSON.json(r))
        else
            println("Download: $dm Mbps\nUpload: $um Mbps\nLatency: $m ms")
        end
    end
end
try
    main(ARGS)
catch
    println(stderr,"Speed test failed (check options and connectivity; explicit proxy is unsupported)")
    exit(1)
end
