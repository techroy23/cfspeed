use time::{OffsetDateTime, format_description::well_known::Rfc3339};
use rand::RngCore;
use reqwest::blocking::{Body, Client, ClientBuilder};
use std::io::Read;
use std::sync::Arc;
use reqwest::{Method, Proxy, Url};
use serde::Serialize;
use std::{error::Error, io, sync::atomic::{AtomicU64, Ordering}, thread, time::{Duration, Instant}};

pub type TestResult<T> = Result<T, Box<dyn Error + Send + Sync>>;
#[derive(Clone, Debug)]
pub struct Options {
    pub parallel: usize, pub duration: Duration, pub timeout: Duration,
    pub samples: usize, pub download_size: usize, pub upload_size: usize,
    pub base_url: String, pub proxy: Option<String>, pub insecure: bool,
}
impl Default for Options {
    fn default() -> Self { Self { parallel: 4, duration: Duration::from_secs(10), timeout: Duration::from_secs(30),
        samples: 20, download_size: 10*1048576, upload_size: 10*1048576,
        base_url: "https://speed.cloudflare.com".into(), proxy: None, insecure: false } }
}
#[derive(Debug, Serialize)]
pub struct ResultData {
    pub download_mbps: f64, pub upload_mbps: f64, pub latency_ms: f64, pub jitter_ms: f64,
    pub loaded_latency_ms: f64, pub upload_loaded_latency_ms: f64, pub colo: String, pub server: String,
    pub timestamp: String, pub download_bytes: u64, pub upload_bytes: u64, pub parallel_streams: usize, pub failed_streams: usize,
}
pub fn median(xs: &[f64]) -> f64 {
    if xs.is_empty() {return 0.0;}
    let mut s=xs.to_vec(); s.sort_by(f64::total_cmp); (s[(s.len()-1)/2]+s[s.len()/2])/2.0
}
pub fn jitter(xs: &[f64]) -> f64 {
    let m=median(xs); median(&xs.iter().map(|x|(x-m).abs()).collect::<Vec<_>>())
}
pub fn parse_size(s: &str) -> TestResult<usize> {
    let s=s.trim().to_ascii_uppercase();
    let i=s.find(|c:char| !c.is_ascii_digit()).ok_or("size suffix required")?;
    let n=s[..i].parse::<usize>()?;
    let multiplier=match s[i..].trim() {"B"=>1,"KB"=>1000,"MB"=>1000000,"GB"=>1000000000,
        "KIB"=>1024,"MIB"=>1048576,"GIB"=>1073741824,_=>return Err("invalid size suffix".into())};
    n.checked_mul(multiplier).filter(|n|*n>0).ok_or_else(||"invalid size".into())
}
pub struct SpeedClient { opts: Options, client: Client, nonce: AtomicU64, run_id: u64 }
struct Phase { bytes:u64, mbps:f64, loaded:f64, failed:usize }
impl SpeedClient {
    pub fn new(mut opts: Options) -> TestResult<Self> {
        opts.parallel=opts.parallel.clamp(1,64);
        if opts.duration.is_zero() || opts.timeout.is_zero() || opts.samples==0 || opts.samples>10000 || opts.download_size==0 || opts.download_size>2147483647 || opts.upload_size==0 || opts.upload_size>256*1048576 || opts.duration>Duration::from_secs(86400) || opts.timeout>Duration::from_secs(86400) {
            return Err("options must be positive".into());
        }
        if opts.base_url.chars().any(|c|c.is_whitespace()||c.is_control()){return Err("invalid base URL".into());}
        let url=Url::parse(&opts.base_url).map_err(|_|"invalid base URL")?;
        if !matches!(url.scheme(),"http"|"https") || !url.username().is_empty() || url.password().is_some() || url.query().is_some() || url.fragment().is_some() {
            return Err("invalid base URL".into());
        }
        opts.base_url=opts.base_url.trim_end_matches('/').to_string();
        let mut builder=ClientBuilder::new().no_proxy().redirect(reqwest::redirect::Policy::none())
            .tls_danger_accept_invalid_certs(opts.insecure).timeout(opts.timeout).user_agent("cfspeed/1.0");
        if let Some(p)=&opts.proxy {
            let url=Url::parse(p).map_err(|_|"invalid proxy URL")?;
            if !matches!(url.scheme(),"http"|"https"|"socks5"|"socks5h") || url.host_str().is_none() || !matches!(url.path(),""|"/") || url.query().is_some() || url.fragment().is_some() || p.chars().any(|c|c.is_control()||c.is_whitespace()){return Err("invalid proxy URL".into());}
            builder=builder.proxy(Proxy::all(p).map_err(|_|"invalid proxy configuration")?);
        }
        Ok(Self{opts,client:builder.build()?,nonce:AtomicU64::new(0),run_id:rand::random()})
    }
    fn url(&self,path:&str)->String {format!("{}{}",self.opts.base_url,path)}
    fn probe(&self,timeout:Duration)->TestResult<f64> {
        let start=Instant::now();
        let r=self.client.head(self.url("/__down?bytes=0")).timeout(timeout).send()?;
        if !r.status().is_success(){return Err("latency HTTP error".into());}
        Ok(start.elapsed().as_secs_f64()*1000.0)
    }
    fn phase(&self,upload:bool)->TestResult<Phase> {
        let payload:Arc<[u8]>=if upload {let mut b=Vec::new();b.try_reserve_exact(self.opts.upload_size)?;b.resize(self.opts.upload_size,0);rand::thread_rng().fill_bytes(&mut b);Arc::from(b)} else {Arc::from(Vec::<u8>::new())};
        let start=Instant::now();let deadline=start+self.opts.duration;
        let (bytes,failed,loaded,elapsed)=thread::scope(|scope|{
            let probe=scope.spawn(||{
                let mut values=Vec::new();
                loop {
                    let remain=deadline.saturating_duration_since(Instant::now());
                    if remain<=Duration::from_millis(500){break;}
                    thread::sleep(Duration::from_millis(500));
                    let remain=deadline.saturating_duration_since(Instant::now());
                    if remain.is_zero(){break;}
                    if let Ok(x)=self.probe(remain.min(self.opts.timeout)){values.push(x);}
                }
                values
            });
            let workers=(0..self.opts.parallel).map(|_|scope.spawn(||{
                let mut bytes=0;let mut failed=0;
                loop{
                    let remain=deadline.saturating_duration_since(Instant::now());
                    if remain.is_zero(){break;}
                    let id=self.nonce.fetch_add(1,Ordering::Relaxed);
                    let path=if upload{format!("/__up?nocache={}-{}",self.run_id,id)}else{format!("/__down?bytes={}&nocache={}-{}",self.opts.download_size,self.run_id,id)};
                    let request=self.client.request(if upload{Method::POST}else{Method::GET},self.url(&path))
                        .header("Accept-Encoding","identity").timeout(remain.min(self.opts.timeout));
                    let request=if upload{request.header("Content-Type","application/octet-stream").body(Body::sized(io::Cursor::new(Arc::clone(&payload)),payload.len() as u64))}else{request};
                    let done=(||->TestResult<u64>{
                        let r=request.send()?;
                        if !r.status().is_success(){return Err("HTTP error".into());}
                        let cap=if upload{65536}else{self.opts.download_size as u64};
                        let count=io::copy(&mut r.take(cap+1),&mut io::sink())?;
                        if count>cap{return Err("response exceeds limit".into());}
                        Ok(if upload{payload.len() as u64}else{count})
                    })();
                    match done{Ok(n)=>bytes+=n,Err(_)=>{if Instant::now()<deadline {failed=1;}break;}}
                }
                (bytes,failed)
            })).collect::<Vec<_>>();
            let mut bytes=0;let mut failed=0;
            for w in workers{let (n,f)=w.join().expect("worker panicked");bytes+=n;failed+=f;}
            let elapsed=start.elapsed().as_secs_f64();
            (bytes,failed,median(&probe.join().expect("probe panicked")),elapsed)
        });
        if bytes==0{return Err("zero successful transfer bytes".into());}
        Ok(Phase{bytes,mbps:bytes as f64*8.0/elapsed/1e6,loaded,failed})
    }
    pub fn run(&self)->TestResult<ResultData>{
        let timestamp=OffsetDateTime::now_utc().format(&Rfc3339)?;
        let mut colo=String::new();let mut server="unknown".to_string();
        if let Ok(r)=self.client.get(self.url("/cdn-cgi/trace")).send(){
            if r.status().is_success(){
                let mut body=String::new();
                if r.take(65537).read_to_string(&mut body).is_ok() && body.len()<=65536 {
                    for l in body.lines(){
                        let valid=|v:&str|!v.is_empty()&&v.len()<=64&&v.bytes().all(|b|b.is_ascii_alphanumeric()||matches!(b,b'_'|b'-'|b'.'));
                        if let Some(v)=l.strip_prefix("colo="){let v=v.trim();if valid(v){colo=v.into();}}
                        if let Some(v)=l.strip_prefix("loc="){let v=v.trim();if valid(v){server=v.into();}}
                    }
                }
            }
        }
        let idle=(0..self.opts.samples).filter_map(|_|self.probe(self.opts.timeout).ok()).collect::<Vec<_>>();
        if idle.is_empty(){return Err("all latency probes failed".into());}
        let d=self.phase(false)?;let u=self.phase(true)?;
        Ok(ResultData{download_mbps:d.mbps,upload_mbps:u.mbps,latency_ms:median(&idle),jitter_ms:jitter(&idle),
            loaded_latency_ms:d.loaded,upload_loaded_latency_ms:u.loaded,colo,server,timestamp,
            download_bytes:d.bytes,upload_bytes:u.bytes,parallel_streams:self.opts.parallel,failed_streams:d.failed+u.failed})
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn math(){assert_eq!(median(&[1.,3.,100.]),3.);assert_eq!(jitter(&[1.,3.,100.]),2.);assert_eq!(parse_size("10MiB").unwrap(),10485760);assert!(parse_size("0B").is_err());}
}
