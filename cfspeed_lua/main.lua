local uv=require("luv")
local json=require("cjson")
local function now() return uv.hrtime()/1e9 end
local function median(v)
 if #v==0 then return 0 end
 table.sort(v);return (v[math.floor((#v+1)/2)]+v[math.floor(#v/2)+1])/2
end
local function size(s)
 local n,u=s:match("^%s*(%d+)%s*([%a]+)%s*$")
 local f=({B=1,KB=1000,MB=1000000,GB=1000000000,KIB=1024,MIB=1048576,GIB=1073741824})[(u or ""):upper()]
 n=tonumber(n)
 assert(n and f and n>0 and n<=2147483647/f,"Invalid size")
 return n*f
end
local function random(n)
 local f=assert(io.open("/dev/urandom","rb"));local b=f:read(n);f:close();assert(b and #b==n);return b
end
local function nonce() return (random(12):gsub(".",function(c)return string.format("%02x",c:byte())end)) end
local function resume(co,...)
 local ok,err=coroutine.resume(co,...)
 if not ok then error(err,0) end
end
local function sleep(sec)
 local co=coroutine.running();local t=uv.new_timer()
 t:start(math.max(1,math.floor(sec*1000)),0,function()t:stop();t:close();resume(co)end)
 coroutine.yield()
end
local function child(args)
 local co=coroutine.running();local pipe=uv.new_pipe(false)
 local done,eof,status,signal=false,false,nil,nil
 local chunks,bytes={},0;local failure=false;local handle
 local function finish()
  if done and eof then resume(co,status==0 and signal==0 and not failure,table.concat(chunks)) end
 end
 handle=uv.spawn("curl",{args=args,stdio={nil,pipe,nil}},function(code,sig)
  status=code;signal=sig;done=true;handle:close();finish()
 end)
 if not handle then pipe:close();return false,"" end
 pipe:read_start(function(err,data)
  if err then failure=true end
  if data then
   bytes=bytes+#data
   if bytes<=131072 then chunks[#chunks+1]=data else failure=true end
  else
   eof=true;pipe:read_stop();pipe:close();finish()
  end
 end)
 return coroutine.yield()
end
local function request(o,path,mode,t,payload)
 assert(t>0,"Deadline")
 local a={"-q","--globoff","--silent","--fail","--proto","=http,https","--noproxy","*","--proxy","","--max-time",string.format("%.6f",math.max(0.001,t)),"--header","Accept-Encoding: identity"}
 local function add(...)for _,v in ipairs({...})do a[#a+1]=v end end
 if mode=="trace" then add("--max-filesize","65536","--write-out","\n%{http_code}")
 else
  add("--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}")
  if mode=="head"then add("--head")end
  if mode=="up"then add("--header","Content-Type: application/octet-stream","--data-binary","@"..payload)end
 end
 add(o.base..path)
 local ok,out=child(a);assert(ok,"HTTP failure")
 return out
end
local function transfer(o,path,mode,t,payload)
 local out=request(o,path,mode,t,payload)
 local c,d,u,l=out:match("^(%d+) (%d+) (%d+) ([%d.]+)%s*$")
 c=tonumber(c);assert(c and c>=200 and c<300,"HTTP failure")
 return tonumber(mode=="up" and u or d),tonumber(l)*1000
end
local function probe(o,t)local _,l=transfer(o,"/__down?bytes=0","head",t);return l end
local function phase(o,upload,payload)
 local start=now();local deadline=start+o.duration;local total,failed,remaining=0,0,o.parallel
 local values={};local done=false;local probeDone=false
 local p=coroutine.create(function()
  while not done and deadline-now()>0.5 do
   sleep(0.5);local r=deadline-now();if done or r<=0 then break end
   local ok,l=pcall(probe,o,math.min(o.timeout,r));if ok then values[#values+1]=l end
  end
  probeDone=true
 end)
 resume(p)
 for _=1,o.parallel do
  local w=coroutine.create(function()
   while deadline-now()>0.002 do
    local n=nonce()
    local path=upload and ("/__up?nocache="..n) or ("/__down?bytes="..o.down.."&nocache="..n)
    local ok,b=pcall(transfer,o,path,upload and "up" or "down",math.min(o.timeout,deadline-now()),payload)
    if not ok then if deadline-now()>0.002 then failed=failed+1 end;break end
    total=total+b
   end
   remaining=remaining-1
  end)
  resume(w)
 end
 while remaining>0 do sleep(0.001)end
 local elapsed=now()-start;done=true
 while not probeDone do sleep(0.001)end
 assert(total>0,"Zero bytes")
 return total,total*8/elapsed/1e6,median(values),failed
end
local function main()
 local o={parallel=4,samples=20,down=10485760,up=10485760,duration=10,timeout=30,base="https://speed.cloudflare.com",outputJson=false}
 local i=1
 while i<=#arg do
  local k=arg[i];i=i+1
  if k=="--help"or k=="-h"then print("cfspeed-lua --parallel N --duration SEC --base-url URL --json");return end
  if k=="--json"or k=="-j"then o.outputJson=true
  else
   local v=assert(arg[i],"Missing option");i=i+1
   if k=="--parallel"or k=="-p"then o.parallel=math.max(1,math.min(64,assert(math.tointeger(tonumber(v)))))
   elseif k=="--duration"or k=="-d"then o.duration=assert(tonumber(v))
   elseif k=="--http-timeout"then o.timeout=assert(tonumber(v))
   elseif k=="--latency-samples"then o.samples=assert(math.tointeger(tonumber(v)))
   elseif k=="--download-size"then o.down=size(v)
   elseif k=="--upload-size"then o.up=size(v)
   elseif k=="--base-url"then o.base=v
   else error("Unsupported option")end
  end
 end
 assert(o.duration>0 and o.duration<=86400 and o.timeout>0 and o.timeout<=86400 and o.samples>=1 and o.samples<=10000)
 assert(o.base:match("^https?://[^/@?#%s]+") and not o.base:find("[@?#%s]"))
 o.base=o.base:gsub("/+$","")
 local stamp=os.date("!%Y-%m-%dT%H:%M:%SZ");local colo,server="","unknown"
 local ok,trace=pcall(request,o,"/cdn-cgi/trace","trace",o.timeout)
 if ok and trace:match("\n2%d%d%s*$") then
  colo=trace:match("colo=([^\r\n]+)")or"";server=trace:match("loc=([^\r\n]+)")or"unknown"
 end
 local idle={}
 for _=1,o.samples do local ok,l=pcall(probe,o,o.timeout);if ok then idle[#idle+1]=l end end
 assert(#idle>0,"No probes")
 local m=median(idle);for i,v in ipairs(idle)do idle[i]=math.abs(v-m)end;local j=median(idle)
 local dir=assert(uv.fs_mkdtemp("/tmp/cfspeed-lua-XXXXXX"));local path=dir.."/upload"
 local ok,res=pcall(function()
  local f=assert(io.open(path,"wb"));local n=o.up
  while n>0 do local k=math.min(n,65536);assert(f:write(random(k)));n=n-k end;f:close()
  local db,dm,dl,df=phase(o,false,path);local ub,um,ul,uf=phase(o,true,path)
  return {download_mbps=dm,upload_mbps=um,latency_ms=m,jitter_ms=j,loaded_latency_ms=dl,upload_loaded_latency_ms=ul,colo=colo,server=server,timestamp=stamp,download_bytes=db,upload_bytes=ub,parallel_streams=o.parallel,failed_streams=df+uf}
 end)
 os.remove(path);uv.fs_rmdir(dir);assert(ok,res)
 if o.outputJson then print(json.encode(res))else print(string.format("Download: %.2f Mbps\nUpload: %.2f Mbps\nLatency: %.2f ms",res.download_mbps,res.upload_mbps,m))end
end
local failed=false
local co=coroutine.create(function()
 local ok=pcall(main)
 if not ok then failed=true;io.stderr:write("Speed test failed (check options and connectivity; explicit proxy is unsupported)\n")end
end)
resume(co);uv.run()
if failed then os.exit(1)end
