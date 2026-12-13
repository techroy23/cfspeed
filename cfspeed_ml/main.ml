type options = { mutable parallel:int; mutable samples:int; mutable down:int; mutable up:int; mutable duration:float; mutable timeout:float; mutable base:string; mutable output_json:bool }
let bad () = failwith "Invalid options or HTTP failure"
let now () = Mtime_clock.elapsed () |> Mtime.Span.to_uint64_ns |> Int64.to_float |> fun x -> x /. 1e9
let median v = match List.sort compare v with [] -> 0. | l -> let a=Array.of_list l in let n=Array.length a in (a.((n-1)/2)+.a.(n/2))/.2.
let size s =
 let s=String.trim s in let i=ref 0 in
 while !i<String.length s && s.[!i]>='0' && s.[!i]<='9' do incr i done;
 let n=Int64.of_string (String.sub s 0 !i) in
 let f=List.assoc (String.uppercase_ascii (String.trim (String.sub s !i (String.length s- !i)))) ["B",1L;"KB",1000L;"MB",1000000L;"GB",1000000000L;"KIB",1024L;"MIB",1048576L;"GIB",1073741824L] in
 if n<=0L || n>Int64.div 2147483647L f then bad ();Int64.to_int (Int64.mul n f)
let random_bytes n =
 let f=open_in_bin "/dev/urandom" in Fun.protect ~finally:(fun()->close_in_noerr f) (fun()->really_input_string f n)
let nonce () = let b=random_bytes 12 in String.concat "" (List.init 12 (fun i->Printf.sprintf "%02x" (Char.code b.[i])))
let read_file path = let f=open_in_bin path in Fun.protect ~finally:(fun()->close_in_noerr f) (fun()->really_input_string f (in_channel_length f))
let request o path mode t payload =
 if t<=0. then bad ();
 let file=Filename.temp_file "cfspeed-ml-" ".out" in
 Fun.protect ~finally:(fun()->Sys.remove file) (fun()->
  let common=["timeout";"--kill-after=1s";Printf.sprintf "%.6fs" (t+.0.25);"curl";"-q";"--globoff";"--silent";"--fail";"--proto";"=http,https";"--noproxy";"*";"--proxy";"";"--max-time";Printf.sprintf "%.6f" (max 0.001 t);"--header";"Accept-Encoding: identity"] in
  let extra=if mode="trace" then ["--max-filesize";"65536";"--write-out";"\n%{http_code}"] else ["--output";"/dev/null";"--write-out";"%{http_code} %{size_download} %{size_upload} %{time_total}"]@(if mode="head" then ["--head"] else if mode="up" then ["--header";"Content-Type: application/octet-stream";"--data-binary";"@"^payload] else []) in
  let fd=Unix.openfile file [Unix.O_WRONLY;Unix.O_TRUNC;Unix.O_CLOEXEC] 0o600 and null=Unix.openfile "/dev/null" [Unix.O_RDWR;Unix.O_CLOEXEC] 0 in
  let pid=Fun.protect ~finally:(fun()->Unix.close fd;Unix.close null) (fun()->Unix.create_process "timeout" (Array.of_list (common@extra@[o.base^path])) null fd null) in
  let _,status=Unix.waitpid [] pid in if status<>Unix.WEXITED 0 then bad ();read_file file)
let transfer o path mode t payload =
 match String.split_on_char ' ' (String.trim (request o path mode t payload)) with
 | [c;d;u;l] when int_of_string c>=200 && int_of_string c<300 -> (Int64.of_string (if mode="up" then u else d),float_of_string l *. 1000.)
 | _ -> bad ()
let probe o t = snd (transfer o "/__down?bytes=0" "head" t "")
let spawn f =
 let result=ref None in let th=Thread.create (fun()->result:=Some (try Ok (f ()) with e->Error e)) () in (th,result)
let join (t,r)=Thread.join t;match !r with Some (Ok v)->v|Some (Error e)->raise e|None->bad ()
let phase o upload payload =
 let start=now () in let deadline=start+.o.duration in let remaining ()=deadline-.now () in
 let rec worker bytes =
  let r=remaining () in if r<=0.002 then (bytes,0) else
  let n=nonce () in let path=if upload then "/__up?nocache="^n else "/__down?bytes="^string_of_int o.down^"&nocache="^n in
  match (try Some (transfer o path (if upload then "up" else "down") (min o.timeout r) payload) with _->None) with
  | Some (b,_)->worker (Int64.add bytes b)
  | None->(bytes,if remaining ()>0.002 then 1 else 0)
 in
 let rec loaded xs =
  if remaining ()<=0.5 then median xs else (Thread.delay 0.5;let r=remaining () in if r<=0. then median xs else let v=try Some (probe o (min r o.timeout)) with _->None in loaded (match v with None->xs|Some x->x::xs))
 in
 let p=spawn (fun()->loaded []) in
 let workers=List.init o.parallel (fun _->spawn (fun()->worker 0L)) in
 let results=List.map join workers in let elapsed=now ()-.start in let l=join p in
 let b=List.fold_left (fun a (b,_)->Int64.add a b) 0L results and f=List.fold_left (fun a (_,f)->a+f) 0 results in
 if b<=0L then bad ();(b,Int64.to_float b*.8./.elapsed/.1e6,l,f)
let starts s p=String.length s>=String.length p && String.sub s 0 (String.length p)=p
let run () =
 let o={parallel=4;samples=20;down=10485760;up=10485760;duration=10.;timeout=30.;base="https://speed.cloudflare.com";output_json=false} in
 let rec parse = function
 | []->()
 | ("--json"|"-j")::xs->o.output_json<-true;parse xs
 | k::v::xs->(match k with "--parallel"->o.parallel<-max 1 (min 64 (int_of_string v))|"--duration"->o.duration<-float_of_string v|"--http-timeout"->o.timeout<-float_of_string v|"--latency-samples"->o.samples<-int_of_string v|"--download-size"->o.down<-size v|"--upload-size"->o.up<-size v|"--base-url"->o.base<-v|_->bad ());parse xs
 | _->bad ()
 in
 parse (List.tl (Array.to_list Sys.argv));
 if not (o.duration>0.&&o.duration<=86400.&&o.timeout>0.&&o.timeout<=86400.&&o.samples>=1&&o.samples<=10000&&(starts o.base "http://"||starts o.base "https://")&&not (String.exists (fun c->c<=' '||List.mem c ['@';'?';'#']) o.base)) then bad ();
 while String.ends_with ~suffix:"/" o.base do o.base<-String.sub o.base 0 (String.length o.base-1) done;
 let tm=Unix.gmtime (Unix.time ()) in let stamp=Printf.sprintf "%04d-%02d-%02dT%02d:%02d:%02dZ" (tm.tm_year+1900) (tm.tm_mon+1) tm.tm_mday tm.tm_hour tm.tm_min tm.tm_sec in
 let colo=ref "" and server=ref "unknown" in
 (try let ls=String.split_on_char '\n' (String.trim (request o "/cdn-cgi/trace" "trace" o.timeout "")) in
  if starts (List.hd (List.rev ls)) "2" then List.iter (fun l->if starts l "colo=" then colo:=String.trim (String.sub l 5 (String.length l-5));if starts l "loc=" then server:=String.trim (String.sub l 4 (String.length l-4))) ls with _->());
 let idle=List.filter_map Fun.id (List.init o.samples (fun _->try Some (probe o o.timeout) with _->None)) in
 if idle=[] then bad ();let m=median idle in let j=median (List.map (fun x->abs_float (x-.m)) idle) in
 let p=Filename.temp_file "cfspeed-ml-" ".payload" in
 Fun.protect ~finally:(fun()->Sys.remove p) (fun()->
  let f=open_out_bin p in Fun.protect ~finally:(fun()->close_out_noerr f) (fun()->let rec fill n=if n>0 then let k=min n 65536 in (output_string f (random_bytes k);fill (n-k)) in fill o.up);
  let db,dm,dl,df=phase o false p in let ub,um,ul,uf=phase o true p in
  if o.output_json then print_endline (Yojson.Safe.to_string (`Assoc ["download_mbps",`Float dm;"upload_mbps",`Float um;"latency_ms",`Float m;"jitter_ms",`Float j;"loaded_latency_ms",`Float dl;"upload_loaded_latency_ms",`Float ul;"colo",`String !colo;"server",`String !server;"timestamp",`String stamp;"download_bytes",`Intlit (Int64.to_string db);"upload_bytes",`Intlit (Int64.to_string ub);"parallel_streams",`Int o.parallel;"failed_streams",`Int (df+uf)]))
  else Printf.printf "Download: %.2f Mbps\nUpload: %.2f Mbps\nLatency: %.2f ms\n" dm um m)
let () = if Array.exists (fun x->x="--help"||x="-h") Sys.argv then print_endline "cfspeed-ocaml --parallel N --duration SEC --base-url URL --json" else try run () with _->prerr_endline "Speed test failed (check options and connectivity; explicit proxy is unsupported)";exit 1
