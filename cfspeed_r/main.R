suppressPackageStartupMessages(library(jsonlite))
now_s <- function() proc.time()[["elapsed"]]
bad <- function() stop("Invalid options or HTTP failure",call.=FALSE)
med <- function(x) if(length(x)) median(x) else 0
random_bytes <- function(n) {
  f <- file("/dev/urandom","rb",raw=TRUE)
  on.exit(close(f))
  b <- readBin(f,"raw",n=n)
  if(length(b)!=n) bad()
  b
}
nonce <- function() paste(sprintf("%02x",as.integer(random_bytes(12))),collapse="")
number <- function(s) {
  v <- suppressWarnings(as.numeric(s))
  if(length(v)!=1L || !is.finite(v)) bad()
  v
}
size_arg <- function(s) {
  m <- regmatches(s,regexec("^([0-9]+)[[:space:]]*(B|KB|MB|GB|KiB|MiB|GiB)$",s,ignore.case=TRUE))[[1]]
  if(length(m)!=3) bad()
  f <- c(B=1,KB=1000,MB=1000000,GB=1000000000,KIB=1024,MIB=1048576,GIB=1073741824)
  v <- number(m[2])*f[[toupper(m[3])]]
  if(v<=0 || v>2147483647) bad()
  v
}
opts <- function(args) {
  o <- list(parallel=4L,samples=20L,down=10485760,up=10485760,duration=10,timeout=30,base="https://speed.cloudflare.com",json=FALSE)
  i <- 1
  while(i<=length(args)) {
    k<-args[i];i<-i+1
    if(k %in% c("--json","-j")) { o$json<-TRUE;next }
    if(i>length(args)) bad()
    v<-args[i];i<-i+1
    if(k=="--parallel") { x<-number(v);if(x!=trunc(x))bad();o$parallel<-as.integer(max(1,min(64,x))) }
    else if(k=="--duration") o$duration<-number(v)
    else if(k=="--http-timeout") o$timeout<-number(v)
    else if(k=="--latency-samples") { x<-number(v);if(x!=trunc(x)||x<1||x>10000)bad();o$samples<-as.integer(x) }
    else if(k=="--download-size") o$down<-size_arg(v)
    else if(k=="--upload-size") o$up<-size_arg(v)
    else if(k=="--base-url") o$base<-v
    else bad()
  }
  if(o$duration<=0||o$duration>86400||o$timeout<=0||o$timeout>86400||o$samples<1||o$samples>10000) bad()
  if(!grepl("^https?://[^/@?#[:space:]]+",o$base)||grepl("[@?#[:space:]]",o$base)) bad()
  o$base<-sub("/+$","",o$base)
  o
}
request <- function(o,path,mode,t,payload="") {
  if(t<=0) bad()
  a<-c("--kill-after=1s",sprintf("%.6fs",t+0.25),"/usr/bin/curl","-q","--globoff","--silent","--fail","--proto","=http,https","--noproxy","*","--max-time",sprintf("%.6f",max(t,0.001)),"--header","Accept-Encoding: identity")
  if(mode=="trace") a<-c(a,"--max-filesize","65536","--write-out","\n%{http_code}")
  else {
    a<-c(a,"--output","/dev/null","--write-out","%{http_code} %{size_download} %{size_upload} %{time_total}")
    if(mode=="head") a<-c(a,"--head")
    if(mode=="up") a<-c(a,"--header","Content-Type: application/octet-stream","--data-binary",paste0("@",payload))
  }
  a<-c(a,paste0(o$base,path))
  # system2 invokes a shell on Unix; quote each literal argument separately.
  x<-suppressWarnings(system2("/usr/bin/timeout",shQuote(a,type="sh"),stdout=TRUE,stderr=FALSE))
  if(!is.null(attr(x,"status"))||sum(nchar(x,type="bytes"))>131072) bad()
  x
}
transfer <- function(o,path,mode,t,payload="") {
  a<-strsplit(trimws(paste(request(o,path,mode,t,payload),collapse=" ")), "[[:space:]]+")[[1]]
  if(length(a)!=4||!grepl("^2[0-9][0-9]$",a[1])) bad()
  c(bytes=number(a[if(mode=="up")3 else 2]),lat=number(a[4])*1000)
}
probe <- function(o,t) unname(transfer(o,"/__down?bytes=0","head",t)[2])
attempt <- function(f) tryCatch(f(),error=function(e)NULL)
worker <- function(o,upload,payload,duration) {
  end<-now_s()+duration;b<-0
  while(end-now_s()>0.002) {
    n<-nonce()
    path<-if(upload)paste0("/__up?nocache=",n) else paste0("/__down?bytes=",format(o$down,scientific=FALSE,trim=TRUE),"&nocache=",n)
    r<-attempt(function()transfer(o,path,if(upload)"up" else "down",min(o$timeout,end-now_s()),payload))
    if(is.null(r)) return(c(bytes=b,failed=as.integer(end-now_s()>0.002)))
    b<-b+r[1]
  }
  c(bytes=unname(b),failed=0)
}
loaded <- function(o,duration) {
  end<-now_s()+duration;v<-numeric()
  while(end-now_s()>0.5) {
    Sys.sleep(0.5);r<-end-now_s();if(r<=0)break
    x<-attempt(function()probe(o,min(r,o$timeout)))
    if(!is.null(x))v<-c(v,x)
  }
  med(v)
}
phase <- function(o,upload,payload) {
  # Forked R processes have independent elapsed clocks. Pass a common wall
  # deadline to calculate their remaining phase budget on entry.
  start<-now_s();deadline<-as.numeric(Sys.time())+o$duration
  p<-parallel::mcparallel(loaded(o,max(0,deadline-as.numeric(Sys.time()))),silent=TRUE)
  w<-lapply(seq_len(o$parallel),function(i)parallel::mcparallel(worker(o,upload,payload,max(0,deadline-as.numeric(Sys.time()))),silent=TRUE))
  res<-parallel::mccollect(w,wait=TRUE)
  elapsed<-now_s()-start
  l<-parallel::mccollect(p,wait=TRUE)[[1]]
  if(length(res)!=o$parallel||!is.numeric(l)||length(l)!=1||any(!vapply(res,function(x)is.numeric(x)&&length(x)==2,logical(1))))bad()
  b<-sum(vapply(res,function(x)unname(x[1]),numeric(1)))
  f<-sum(vapply(res,function(x)unname(x[2]),numeric(1)))
  if(b<=0)bad()
  list(bytes=b,mbps=b*8/elapsed/1e6,loaded=l,failed=f)
}
trace_info <- function(o) {
  ls<-attempt(function()request(o,"/cdn-cgi/trace","trace",o$timeout))
  if(is.null(ls)||!length(ls)||!grepl("^2[0-9][0-9]$",tail(ls,1)))return(c("","unknown"))
  field<-function(k,d){x<-ls[startsWith(ls,k)];if(length(x))trimws(substring(x[1],nchar(k)+1))else d}
  c(field("colo=",""),field("loc=","unknown"))
}
main <- function(args) {
  if(any(args %in% c("--help","-h"))){cat("cfspeed-r --parallel N --duration SEC --base-url URL --json\n");return(invisible(NULL))}
  o<-opts(args);stamp<-format(Sys.time(),"%Y-%m-%dT%H:%M:%SZ",tz="UTC")
  tr<-trace_info(o)
  idle<-unlist(lapply(seq_len(o$samples),function(i)attempt(function()probe(o,o$timeout))))
  if(!length(idle))bad()
  m<-med(idle);j<-med(abs(idle-m))
  dir<-tempfile("cfspeed-r-")
  if(!dir.create(dir,mode="0700"))bad()
  on.exit(unlink(dir,recursive=TRUE),add=TRUE)
  payload<-file.path(dir,"upload")
  f<-file(payload,"wb")
  tryCatch({n<-o$up;while(n>0){k<-min(n,65536);writeBin(random_bytes(k),f);n<-n-k}},finally=close(f))
  d<-phase(o,FALSE,payload);u<-phase(o,TRUE,payload)
  r<-list(download_mbps=d$mbps,upload_mbps=u$mbps,latency_ms=m,jitter_ms=j,loaded_latency_ms=d$loaded,upload_loaded_latency_ms=u$loaded,colo=tr[1],server=tr[2],timestamp=stamp,download_bytes=d$bytes,upload_bytes=u$bytes,parallel_streams=o$parallel,failed_streams=d$failed+u$failed)
  if(o$json)cat(jsonlite::toJSON(r,auto_unbox=TRUE,digits=NA),"\n",sep="")
  else cat(sprintf("Download: %.2f Mbps\nUpload: %.2f Mbps\nLatency: %.2f ms\n",d$mbps,u$mbps,m))
}
tryCatch(main(commandArgs(trailingOnly=TRUE)),error=function(e){cat("Speed test failed (check options and connectivity; explicit proxy is unsupported)\n",file=stderr());quit(save="no",status=1,runLast=FALSE)})
