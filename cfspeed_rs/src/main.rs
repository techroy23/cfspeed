use cfspeed_rs::{Options,SpeedClient,TestResult,parse_size};
use std::time::Duration;
fn run()->TestResult<()>{
    let mut o=Options::default();let mut json=false;let mut args=std::env::args().skip(1);
    while let Some(arg)=args.next(){
        match arg.as_str(){
            "--help"|"-h"=>{println!("cfspeed-rs --parallel N --duration SECONDS --download-size SIZE --upload-size SIZE --latency-samples N --http-timeout SECONDS --base-url URL --proxy URL --json");return Ok(());},
            "--json"|"-j"=>json=true,"--insecure"|"-k"=>o.insecure=true,
            _=>{let v=args.next().ok_or("missing option value")?;match arg.as_str(){
                "--parallel"|"-p"=>o.parallel=v.parse()?,
                "--duration"|"-d"=>o.duration=Duration::try_from_secs_f64(v.parse()?)?,
                "--http-timeout"=>o.timeout=Duration::try_from_secs_f64(v.parse()?)?,
                "--latency-samples"=>o.samples=v.parse()?,
                "--download-size"=>o.download_size=parse_size(&v)?,
                "--upload-size"=>o.upload_size=parse_size(&v)?,
                "--base-url"=>o.base_url=v,"--proxy"=>o.proxy=Some(v),
                _=>return Err("unknown option".into()),
            }}
        }
    }
    let r=SpeedClient::new(o)?.run()?;
    if json{println!("{}",serde_json::to_string_pretty(&r)?);}else{println!("Download: {:.2} Mbps\nUpload: {:.2} Mbps\nLatency: {:.2} ms\nJitter: {:.2} ms\nLoaded: {:.2} / {:.2} ms\nColo: {}\nBytes: {} / {}\nFailed workers: {}",r.download_mbps,r.upload_mbps,r.latency_ms,r.jitter_ms,r.loaded_latency_ms,r.upload_loaded_latency_ms,r.colo,r.download_bytes,r.upload_bytes,r.failed_streams);}
    Ok(())
}
fn main(){if run().is_err(){eprintln!("Speed test failed (check options, proxy and connectivity)");std::process::exit(1);}}
