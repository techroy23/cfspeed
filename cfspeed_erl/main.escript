#!/usr/bin/env escript
-mode(compile).

main(Args) ->
    case lists:any(fun(A)-> A=:="--help" orelse A=:="-h" end,Args) of
        true -> io:format("cfspeed-erlang --parallel N --duration SEC --base-url URL --json~n");
        false -> try run(Args) catch _:_ -> io:format(standard_error,"Speed test failed (check options and connectivity; explicit proxy is unsupported)~n",[]), halt(1) end
    end.
now_s() -> erlang:monotonic_time(microsecond)/1000000.
median([])->0.0;
median(V)-> A=lists:sort(V),N=length(A),(lists:nth((N-1) div 2+1,A)+lists:nth(N div 2+1,A))/2.
num(S)-> case string:to_float(S) of {F,[]}->F;_->float(list_to_integer(S)) end.
size_arg(S)->
    {match,[N,U]}=re:run(S,"^([0-9]+)\\s*(B|KB|MB|GB|KiB|MiB|GiB)$",[caseless,{capture,[1,2],list}]),
    F=maps:get(string:uppercase(U),#{"B"=>1,"KB"=>1000,"MB"=>1000000,"GB"=>1000000000,"KIB"=>1024,"MIB"=>1048576,"GIB"=>1073741824}),
    V=list_to_integer(N)*F,true=V>0 andalso V=<2147483647,V.
parse([],O)->O;
parse(["--json"|Xs],O)->parse(Xs,O#{json=>true});
parse(["-j"|Xs],O)->parse(Xs,O#{json=>true});
parse([K,V|Xs],O)->
    N=case K of
        "--parallel"->O#{parallel=>max(1,min(64,list_to_integer(V)))};
        "--duration"->O#{duration=>num(V)};
        "--http-timeout"->O#{timeout=>num(V)};
        "--latency-samples"->O#{samples=>list_to_integer(V)};
        "--download-size"->O#{down=>size_arg(V)};
        "--upload-size"->O#{up=>size_arg(V)};
        "--base-url"->O#{base=>V};
        _->error(badarg)
    end,parse(Xs,N).
nonce()->lists:flatten([io_lib:format("~2.16.0b",[B])|| <<B>> <= crypto:strong_rand_bytes(12)]).
sec(T)->lists:flatten(io_lib:format("~.6f",[max(0.001,T*1.0)])).
command(Exe,Args,T)->
    P=open_port({spawn_executable,Exe},[binary,exit_status,use_stdio,stderr_to_stdout,{args,Args}]),
    try collect(P,[],erlang:monotonic_time(millisecond)+ceil((T+1.5)*1000),0)
    after catch port_close(P) end.
collect(P,Acc,Deadline,N)->
    receive
        {P,{data,B}} when N+byte_size(B)=<131072 -> collect(P,[B|Acc],Deadline,N+byte_size(B));
        {P,{data,_}} -> error(output_limit);
        {P,{exit_status,0}} -> binary_to_list(iolist_to_binary(lists:reverse(Acc)));
        {P,{exit_status,_}} -> error(http_failure)
    after max(0,Deadline-erlang:monotonic_time(millisecond)) -> error(timeout)
    end.
request(O,Path,Mode,T,Payload)->
    true=T>0,
    Common=["-q","--globoff","--silent","--fail","--proto","=http,https","--noproxy","*","--max-time",sec(T),"--header","Accept-Encoding: identity"],
    Extra=case Mode of
        trace->["--max-filesize","65536","--write-out","\n%{http_code}"];
        _->["--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}"]++
            case Mode of head->["--head"];up->["--header","Content-Type: application/octet-stream","--data-binary","@"++Payload];_->[] end
    end,
    command("/usr/bin/timeout",["--kill-after=1s",sec(T+0.25)++"s","/usr/bin/curl"]++Common++Extra++[maps:get(base,O)++Path],T).
transfer(O,Path,Mode,T,Payload)->
    [C,D,U,L]=string:lexemes(request(O,Path,Mode,T,Payload)," \r\n\t"),
    Status=list_to_integer(C),true=Status>=200 andalso Status<300,
    {list_to_integer(case Mode of up->U;_->D end),num(L)*1000}.
probe(O,T)->element(2,transfer(O,"/__down?bytes=0",head,T,"")).
attempt(F)->try {ok,F()} catch _:_ -> error end.
worker(O,Upload,Payload,End,Bytes)->
    R=End-now_s(),
    case R>0.002 of
        false->{Bytes,0};
        true->
            N=nonce(),Path=case Upload of true->"/__up?nocache="++N;false->"/__down?bytes="++integer_to_list(maps:get(down,O))++"&nocache="++N end,
            Mode=case Upload of true->up;false->down end,
            case attempt(fun()->transfer(O,Path,Mode,min(R,maps:get(timeout,O)),Payload) end) of
                {ok,{B,_}}->worker(O,Upload,Payload,End,Bytes+B);
                error->{Bytes,case End-now_s()>0.002 of true->1;false->0 end}
            end
    end.
loaded(O,End,V)->
    case End-now_s()>0.5 of
        false->median(V);
        true->timer:sleep(500),R=End-now_s(),
            case R>0 of
                false->median(V);
                true->case attempt(fun()->probe(O,min(R,maps:get(timeout,O))) end) of {ok,X}->loaded(O,End,[X|V]);error->loaded(O,End,V) end
            end
    end.
launch(F)->
    Parent=self(),Ref=make_ref(),
    {Pid,Mon}=spawn_monitor(fun()->Parent!{Ref,attempt(F)} end),{Pid,Mon,Ref}.
join_job({Pid,Mon,Ref})->
    receive
        {Ref,{ok,V}}->erlang:demonitor(Mon,[flush]),V;
        {Ref,error}->erlang:demonitor(Mon,[flush]),error(worker_failed);
        {'DOWN',Mon,process,Pid,_}->error(worker_failed)
    end.
phase(O,Upload,Payload)->
    Start=now_s(),End=Start+maps:get(duration,O),
    P=launch(fun()->loaded(O,End,[]) end),
    W=[launch(fun()->worker(O,Upload,Payload,End,0) end)||_<-lists:seq(1,maps:get(parallel,O))],
    Results=[join_job(X)||X<-W],Elapsed=now_s()-Start,L=join_job(P),
    B=lists:sum([X||{X,_}<-Results]),F=lists:sum([X||{_,X}<-Results]),true=B>0,
    {B,B*8/Elapsed/1.0e6,L,F}.
field(L,K,D)->
    case [string:trim(lists:nthtail(length(K),X))||X<-L,lists:prefix(K,X)] of [V|_]->V;_->D end.
trace_info(O)->
    case attempt(fun()->request(O,"/cdn-cgi/trace",trace,maps:get(timeout,O),"") end) of
        {ok,S}->L=string:lexemes(S,"\r\n"),case L=/=[] andalso lists:prefix("2",lists:last(L)) of true->{field(L,"colo=",""),field(L,"loc=","unknown")};false->{"","unknown"} end;
        error->{"","unknown"}
    end.
fill(_,0)->ok;
fill(F,N)-> K=min(N,65536),ok=file:write(F,crypto:strong_rand_bytes(K)),fill(F,N-K).
run(Args)->
    O0=parse(Args,#{parallel=>4,samples=>20,down=>10485760,up=>10485760,duration=>10.0,timeout=>30.0,base=>"https://speed.cloudflare.com",json=>false}),
    D=maps:get(duration,O0),T=maps:get(timeout,O0),S=maps:get(samples,O0),Base=maps:get(base,O0),
    true=D>0 andalso D=<86400 andalso T>0 andalso T=<86400 andalso S>=1 andalso S=<10000,
    true=(lists:prefix("http://",Base) orelse lists:prefix("https://",Base)) andalso re:run(Base,"[@?#\\s]",[{capture,none}])=:=nomatch,
    O=O0#{base=>string:trim(Base,trailing,"/")},
    Stamp=calendar:system_time_to_rfc3339(erlang:system_time(second),[{unit,second},{offset,"Z"}]),
    {Colo,Server}=trace_info(O),
    Idle=[X||{ok,X}<-[attempt(fun()->probe(O,T) end)||_<-lists:seq(1,S)]],true=Idle=/=[],
    M=median(Idle),J=median([abs(X-M)||X<-Idle]),
    Dir=string:trim(command("/usr/bin/mktemp",["-d","/tmp/cfspeed-erl-XXXXXXXX"],5.0)),
    Payload=filename:join(Dir,"upload"),
    try
        {ok,F}=file:open(Payload,[write,binary]),try fill(F,maps:get(up,O)) after file:close(F) end,
        {DB,DM,DL,DF}=phase(O,false,Payload),{UB,UM,UL,UF}=phase(O,true,Payload),
        R=#{download_mbps=>DM,upload_mbps=>UM,latency_ms=>M,jitter_ms=>J,loaded_latency_ms=>DL,upload_loaded_latency_ms=>UL,colo=>list_to_binary(Colo),server=>list_to_binary(Server),timestamp=>list_to_binary(Stamp),download_bytes=>DB,upload_bytes=>UB,parallel_streams=>maps:get(parallel,O),failed_streams=>DF+UF},
        case maps:get(json,O) of true->io:format("~s~n",[jiffy:encode(R)]);false->io:format("Download: ~.2f Mbps~nUpload: ~.2f Mbps~nLatency: ~.2f ms~n",[DM,UM,M]) end
    after file:delete(Payload),file:del_dir(Dir) end.
