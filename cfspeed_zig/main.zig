const std = @import("std");
const A = std.heap.page_allocator;
const Options = struct {
    parallel: usize = 4, samples: usize = 20, down: usize = 10485760, up: usize = 10485760,
    duration: f64 = 10, timeout: f64 = 30, base: []const u8 = "https://speed.cloudflare.com",
    proxy: []const u8 = "", insecure: bool = false, json: bool = false,
};
const eq = std.mem.eql;
fn same(a: []const u8, b: []const u8) bool { return eq(u8,a,b); }
fn starts(a: []const u8,b: []const u8) bool {return std.mem.startsWith(u8,a,b);}
fn size(s: []const u8) !usize {
    var i:usize=0;while(i<s.len and std.ascii.isDigit(s[i])): (i+=1){}
    const n=try std.fmt.parseInt(usize,s[0..i],10);
    const u=std.mem.trim(u8,s[i..]," ");
    const units=[_] []const u8{"B","KB","MB","GB","KiB","MiB","GiB"};
    const factors=[_]usize{1,1000,1000000,1000000000,1024,1048576,1073741824};
    for(units,factors)|unit,f|{if(std.ascii.eqlIgnoreCase(u,unit)){const x=try std.math.mul(usize,n,f);if(x==0 or x>2147483647)return error.InvalidSize;return x;}}
    return error.InvalidSize;
}
fn elapsed(start: std.time.Instant) f64 {const now=std.time.Instant.now() catch unreachable;return @as(f64,@floatFromInt(now.since(start)))/1e9;}
fn median(v: []f64) f64 {if(v.len==0)return 0;std.mem.sort(f64,v,{},comptime std.sort.asc(f64));return (v[(v.len-1)/2]+v[v.len/2])/2;}
fn child(args: []const []const u8, allocator: std.mem.Allocator) ![]const u8 {
    const r=try std.process.Child.run(.{.allocator=allocator,.argv=args,.max_output_bytes=131072});
    defer allocator.free(r.stderr);
    switch(r.term){.Exited=>|code|{if(code!=0){allocator.free(r.stdout);return error.RequestFailed;}},else=>{allocator.free(r.stdout);return error.RequestFailed;}}
    return r.stdout;
}
const Mode=enum{trace,probe,down,up};
const Reply=struct{bytes:u64=0,latency:f64=0,trace:[]const u8=""};
fn request(o: Options,mode:Mode,limit:f64,nonce:u64,payload:[]const u8, allocator:std.mem.Allocator) !Reply {
    var arena=std.heap.ArenaAllocator.init(A);defer arena.deinit();const a=arena.allocator();
    var args=std.ArrayList([]const u8).init(a);
    const time=try std.fmt.allocPrint(a,"{d:.6}",.{@max(0.001,limit)});
    try args.appendSlice(&.{"curl","-q","--globoff","--silent","--fail","--proto","=http,https","--noproxy","","--proxy",o.proxy,"--max-time",time,"--user-agent","cfspeed/1.0","--header","Accept-Encoding: identity"});
    if(o.insecure)try args.append("--insecure");
    const path= switch(mode){
        .trace=>"/cdn-cgi/trace",.probe=>"/__down?bytes=0",
        .down=>try std.fmt.allocPrint(a,"/__down?bytes={d}&nocache={d}",.{o.down,nonce}),
        .up=>try std.fmt.allocPrint(a,"/__up?nocache={d}",.{nonce}),
    };
    if(mode==.trace){try args.appendSlice(&.{"--max-filesize","65536","--write-out","\n%{http_code}"});}
    else{
        try args.appendSlice(&.{"--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}"});
        if(mode==.probe)try args.append("--head");
        if(mode==.up)try args.appendSlice(&.{"--header","Content-Type: application/octet-stream","--data-binary",try std.fmt.allocPrint(a,"@{s}",.{payload})});
    }
    try args.append(try std.fmt.allocPrint(a,"{s}{s}",.{o.base,path}));
    const out=try child(args.items,a);
    if(mode==.trace){
        const idx=std.mem.lastIndexOfScalar(u8,out,'\n') orelse return error.RequestFailed;
        const code=try std.fmt.parseInt(u16,out[idx+1..],10);
        if(code<200 or code>=300)return error.RequestFailed;
        return .{.trace=try allocator.dupe(u8,out[0..idx])};
    }
    var it=std.mem.tokenizeScalar(u8,out,' ');
    const status=try std.fmt.parseInt(u16,it.next() orelse return error.RequestFailed,10);
    if(status<200 or status>=300)return error.RequestFailed;
    const d=try std.fmt.parseInt(u64,it.next() orelse return error.RequestFailed,10);
    const u=try std.fmt.parseInt(u64,it.next() orelse return error.RequestFailed,10);
    const lat=try std.fmt.parseFloat(f64,it.next() orelse return error.RequestFailed);
    return .{.bytes=if(mode==.up)u else d,.latency=lat*1000};
}
const Worker=struct {
    o:Options,start:std.time.Instant,mode:Mode,payload:[]const u8,bytes:u64=0,failed:usize=0,
    fn run(w:*Worker) void {
        while(true){
            const remain=w.o.duration-elapsed(w.start);if(remain<0.002)break;
            const r=request(w.o,w.mode,@min(w.o.timeout,remain),std.crypto.random.int(u64),w.payload,A) catch {if(elapsed(w.start)<w.o.duration-0.002)w.failed=1;break;};
            w.bytes+=r.bytes;
        }
    }
};
const Probe=struct {
    o:Options,start:std.time.Instant,done:*std.atomic.Value(bool),samples:std.ArrayList(f64),
    fn run(p:*Probe) void {
        while(!p.done.load(.acquire) and elapsed(p.start)+0.5<p.o.duration){
            std.Thread.sleep(500*std.time.ns_per_ms);
            const remain=p.o.duration-elapsed(p.start);if(remain<0.002 or p.done.load(.acquire))break;
            const r=request(p.o,.probe,@min(p.o.timeout,remain),0,"",A) catch continue;
            p.samples.append(r.latency) catch break;
        }
    }
};
const Phase=struct{bytes:u64,speed:f64,loaded:f64,failed:usize};
fn phaseMeasured(o:Options,mode:Mode,payload:[]const u8)!Phase{
    var workers:[64]Worker=undefined;var threads:[64]std.Thread=undefined;
    var done=std.atomic.Value(bool).init(false);const start=try std.time.Instant.now();
    var p=Probe{.o=o,.start=start,.done=&done,.samples=std.ArrayList(f64).init(A)};defer p.samples.deinit();
    const pt=try std.Thread.spawn(.{},Probe.run,.{&p});
    var started:usize=0;
    errdefer {done.store(true,.release);for(threads[0..started])|t|t.join();pt.join();}
    for(0..o.parallel)|i|{workers[i]=.{.o=o,.start=start,.mode=mode,.payload=payload};threads[i]=try std.Thread.spawn(.{},Worker.run,.{&workers[i]});started+=1;}
    var bytes:u64=0;var failed:usize=0;
    for(threads[0..started],workers[0..started])|t,*w|{t.join();bytes+=w.bytes;failed+=w.failed;}
    const seconds=elapsed(start);done.store(true,.release);pt.join();
    // No error can be returned after joining unless the errdefer is disarmed.
    if(bytes==0)return .{.bytes=0,.speed=0,.loaded=median(p.samples.items),.failed=failed};
    return .{.bytes=bytes,.speed=@as(f64,@floatFromInt(bytes))*8/seconds/1e6,.loaded=median(p.samples.items),.failed=failed};
}
fn run()!void{
    var arena=std.heap.ArenaAllocator.init(A);defer arena.deinit();const a=arena.allocator();
    const argv=try std.process.argsAlloc(a);var o=Options{};var i:usize=1;
    while(i<argv.len):(i+=1){
        const k=argv[i];
        if(same(k,"--help") or same(k,"-h")){try std.io.getStdOut().writer().writeAll("cfspeed-zig --parallel N --duration SEC --base-url URL --json\n");return;}
        if(same(k,"--json") or same(k,"-j")){o.json=true;continue;}
        if(same(k,"--insecure") or same(k,"-k")){o.insecure=true;continue;}
        i+=1;if(i>=argv.len)return error.InvalidOption;const v=argv[i];
        if(same(k,"--parallel") or same(k,"-p"))o.parallel=try std.fmt.parseInt(usize,v,10)
        else if(same(k,"--duration") or same(k,"-d"))o.duration=try std.fmt.parseFloat(f64,v)
        else if(same(k,"--http-timeout"))o.timeout=try std.fmt.parseFloat(f64,v)
        else if(same(k,"--latency-samples"))o.samples=try std.fmt.parseInt(usize,v,10)
        else if(same(k,"--download-size"))o.down=try size(v)
        else if(same(k,"--upload-size"))o.up=try size(v)
        else if(same(k,"--base-url"))o.base=v
        else if(same(k,"--proxy")){if(v.len==0)return error.InvalidOption;o.proxy=v;}
        else return error.InvalidOption;
    }
    o.parallel=std.math.clamp(o.parallel,1,64);
    if(!std.math.isFinite(o.duration) or !std.math.isFinite(o.timeout) or o.duration<=0 or o.timeout<=0 or o.duration>86400 or o.timeout>86400 or o.samples==0 or o.samples>10000)return error.InvalidOption;
    if(!(starts(o.base,"http://") or starts(o.base,"https://")) or std.mem.indexOfAny(u8,o.base,"@?#")!=null)return error.InvalidOption;
    o.base=std.mem.trimRight(u8,o.base,"/");
    if(o.proxy.len>0 and !(starts(o.proxy,"http://") or starts(o.proxy,"https://") or starts(o.proxy,"socks5://") or starts(o.proxy,"socks5h://")))return error.InvalidOption;
    const stamp=std.mem.trim(u8,try child(&.{"date","-u","+%Y-%m-%dT%H:%M:%SZ"},a)," \r\n");
    var colo:[]const u8="";var server:[]const u8="unknown";
    if(request(o,.trace,o.timeout,0,"",a))|r|{var lines=std.mem.tokenizeScalar(u8,r.trace,'\n');while(lines.next())|l|{if(starts(l,"colo="))colo=std.mem.trim(u8,l[5..]," \r");if(starts(l,"loc="))server=std.mem.trim(u8,l[4..]," \r");}}else |_|{}
    var idle=std.ArrayList(f64).init(a);for(0..o.samples)|_|{const r=request(o,.probe,o.timeout,0,"",a) catch continue;try idle.append(r.latency);}
    if(idle.items.len==0)return error.ZeroBytes;const lat=median(idle.items);for(idle.items)|*v|v.*=@abs(v.*-lat);const jit=median(idle.items);
    const payload=try std.fmt.allocPrint(a,"/tmp/cfspeed-zig-{x}",.{std.crypto.random.int(u128)});
    const f=try std.fs.createFileAbsolute(payload,.{.exclusive=true,.mode=0o600});defer std.fs.deleteFileAbsolute(payload) catch {};
    {defer f.close();var buf:[65536]u8=undefined;var remain=o.up;while(remain>0){const n=@min(remain,buf.len);std.crypto.random.bytes(buf[0..n]);try f.writeAll(buf[0..n]);remain-=n;}}
    const d=try phaseMeasured(o,.down,payload);if(d.bytes==0)return error.ZeroBytes;
    const u=try phaseMeasured(o,.up,payload);if(u.bytes==0)return error.ZeroBytes;
    const stdout=std.io.getStdOut().writer();
    if(o.json){try std.json.stringify(.{.download_mbps=d.speed,.upload_mbps=u.speed,.latency_ms=lat,.jitter_ms=jit,.loaded_latency_ms=d.loaded,.upload_loaded_latency_ms=u.loaded,.colo=colo,.server=server,.timestamp=stamp,.download_bytes=d.bytes,.upload_bytes=u.bytes,.parallel_streams=o.parallel,.failed_streams=d.failed+u.failed},.{},stdout);try stdout.writeByte('\n');}
    else try stdout.print("Download: {d:.2} Mbps\nUpload: {d:.2} Mbps\nLatency: {d:.2} ms\nColo: {s}\n",.{d.speed,u.speed,lat,colo});
}
pub fn main() void {run() catch {std.debug.print("Speed test failed (check options, proxy and connectivity)\n",.{});std.process.exit(1);};}
