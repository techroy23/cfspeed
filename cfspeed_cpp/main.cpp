#include <curl/curl.h>
#include <nlohmann/json.hpp>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <ctime>
#include <future>
#include <iostream>
#include <sstream>
#include <cctype>
#include <cstdint>
#include <random>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>
using Clock=std::chrono::steady_clock;
using json=nlohmann::json;
using namespace std::chrono_literals;
struct Options {
 int parallel=4,samples=20; double duration=10,timeout=30;
 size_t down=10485760,up=10485760;
 std::string base="https://speed.cloudflare.com",proxy;
 bool insecure=false,output_json=false;
};
double median(std::vector<double> v){if(v.empty())return 0;std::sort(v.begin(),v.end());return (v[(v.size()-1)/2]+v[v.size()/2])/2;}
size_t size_arg(std::string s){
 size_t pos=0;auto n=std::stoull(s,&pos);auto unit=s.substr(pos);
 for(auto& c:unit)c=std::toupper(static_cast<unsigned char>(c));
 size_t m=unit=="B"?1:unit=="KB"?1000:unit=="MB"?1000000:unit=="GB"?1000000000:unit=="KIB"?1024:unit=="MIB"?1048576:unit=="GIB"?1073741824:0;
 if(!m||!n||n>2147483647/m)throw std::runtime_error("Invalid size");return n*m;
}
struct Response {uint64_t bytes=0;std::string trace;bool collect=false;};
size_t receive(char* p,size_t size,size_t count,void* data){
 auto& r=*static_cast<Response*>(data);size_t n=size*count;
 if(r.collect){if(r.trace.size()+n>65536)return 0;r.trace.append(p,n);}
 r.bytes+=n;return n;
}
struct Curl {
 CURL* h=curl_easy_init(); Curl(){if(!h)throw std::runtime_error("curl initialization failed");}
 ~Curl(){curl_easy_cleanup(h);} Curl(const Curl&)=delete; Curl& operator=(const Curl&)=delete;
};
class SpeedClient {
 Options o; std::atomic<uint64_t> seq{0};std::string id=std::to_string(std::random_device{}());
 Response request(Curl& c,const std::string& path,const char* method,double seconds,const std::vector<char>* payload=nullptr,bool collect=false){
  curl_easy_reset(c.h);Response r;r.collect=collect;auto url=o.base+path;
  curl_easy_setopt(c.h,CURLOPT_URL,url.c_str());curl_easy_setopt(c.h,CURLOPT_PROTOCOLS_STR,"http,https");
  curl_easy_setopt(c.h,CURLOPT_NOSIGNAL,1L);curl_easy_setopt(c.h,CURLOPT_TIMEOUT_MS,std::max(1L,static_cast<long>(seconds*1000)));
  curl_easy_setopt(c.h,CURLOPT_PROXY,o.proxy.c_str());curl_easy_setopt(c.h,CURLOPT_NOPROXY,"");
  curl_easy_setopt(c.h,CURLOPT_USERAGENT,"cfspeed/1.0");curl_easy_setopt(c.h,CURLOPT_SSL_VERIFYPEER,o.insecure?0L:1L);
  curl_easy_setopt(c.h,CURLOPT_SSL_VERIFYHOST,o.insecure?0L:2L);
  curl_easy_setopt(c.h,CURLOPT_WRITEFUNCTION,receive);curl_easy_setopt(c.h,CURLOPT_WRITEDATA,&r);
  if(std::string(method)=="HEAD")curl_easy_setopt(c.h,CURLOPT_NOBODY,1L);
  if(payload){curl_easy_setopt(c.h,CURLOPT_POST,1L);curl_easy_setopt(c.h,CURLOPT_POSTFIELDS,payload->data());curl_easy_setopt(c.h,CURLOPT_POSTFIELDSIZE_LARGE,static_cast<curl_off_t>(payload->size()));}
  auto code=curl_easy_perform(c.h);long status=0;curl_easy_getinfo(c.h,CURLINFO_RESPONSE_CODE,&status);
  if(code!=CURLE_OK||status<200||status>=300)throw std::runtime_error("HTTP request failed");
  return r;
 }
 double probe(Curl& c,double seconds){auto t=Clock::now();request(c,"/__down?bytes=0","HEAD",seconds);return std::chrono::duration<double,std::milli>(Clock::now()-t).count();}
 struct Phase{uint64_t bytes;double speed,loaded;int failures;};
 Phase phase(bool upload){
  std::vector<char> payload(upload?o.up:0);
  if(upload){std::mt19937 gen(std::random_device{}());for(auto& b:payload)b=static_cast<char>(gen()&255);}
  auto start=Clock::now();auto deadline=start+std::chrono::duration<double>(o.duration);
  auto remaining=[&]{return std::chrono::duration<double>(deadline-Clock::now()).count();};
  std::atomic<bool> done{false};
  auto loaded=std::async(std::launch::async,[&]{std::vector<double> v;Curl c;while(!done&&remaining()>.5){std::this_thread::sleep_for(500ms);auto r=remaining();if(done||r<=0)break;try{v.push_back(probe(c,std::min(r,o.timeout)));}catch(...){} }return median(v);});
  std::vector<std::future<std::pair<uint64_t,int>>> workers;
  for(int i=0;i<o.parallel;i++)workers.push_back(std::async(std::launch::async,[&]{Curl c;uint64_t bytes=0;int failed=0;
    while(remaining()>0.002){auto nonce=id+"-"+std::to_string(seq++);try{
      auto r=request(c,upload?"/__up?nocache="+nonce:"/__down?bytes="+std::to_string(o.down)+"&nocache="+nonce,upload?"POST":"GET",std::min(remaining(),o.timeout),upload?&payload:nullptr);
      bytes+=upload?payload.size():r.bytes;
    }catch(...){if(remaining()>.002)failed=1;break;}}return std::make_pair(bytes,failed);}));
  uint64_t bytes=0;int failures=0;for(auto& w:workers){auto [n,f]=w.get();bytes+=n;failures+=f;}
  auto elapsed=std::chrono::duration<double>(Clock::now()-start).count();done=true;double l=loaded.get();
  if(!bytes)throw std::runtime_error("Zero successful transfer bytes");return {bytes,bytes*8.0/elapsed/1e6,l,failures};
 }
 public:
 explicit SpeedClient(Options opts):o(std::move(opts)){
  o.parallel=std::clamp(o.parallel,1,64);
  if(!std::isfinite(o.duration)||!std::isfinite(o.timeout)||o.duration<=0||o.timeout<=0||o.duration>86400||o.timeout>86400||o.samples<1||o.samples>10000)throw std::runtime_error("Invalid options");
  if(!(o.base.starts_with("http://")||o.base.starts_with("https://"))||o.base.find_first_of("@?#")!=std::string::npos)throw std::runtime_error("Invalid URL");
  while(o.base.back()=='/')o.base.pop_back();
  if(!o.proxy.empty()&&!(o.proxy.starts_with("http://")||o.proxy.starts_with("https://")||o.proxy.starts_with("socks5://")||o.proxy.starts_with("socks5h://")))throw std::runtime_error("Invalid proxy");
 }
 json run(){
  Curl c;std::string colo,server="unknown";auto now=std::time(nullptr);char ts[32];std::strftime(ts,sizeof(ts),"%FT%TZ",std::gmtime(&now));
  try{auto r=request(c,"/cdn-cgi/trace","GET",o.timeout,nullptr,true);std::istringstream lines(r.trace);std::string line;while(std::getline(lines,line)){if(line.starts_with("colo="))colo=line.substr(5);if(line.starts_with("loc="))server=line.substr(4);}}catch(...){}
  std::vector<double> idle;for(int i=0;i<o.samples;i++){try{idle.push_back(probe(c,o.timeout));}catch(...){}}
  if(idle.empty())throw std::runtime_error("All latency probes failed");auto m=median(idle);for(auto& v:idle)v=std::abs(v-m);auto j=median(idle);
  auto d=phase(false),u=phase(true);
  return {{"download_mbps",d.speed},{"upload_mbps",u.speed},{"latency_ms",m},{"jitter_ms",j},{"loaded_latency_ms",d.loaded},{"upload_loaded_latency_ms",u.loaded},{"colo",colo},{"server",server},{"timestamp",ts},{"download_bytes",d.bytes},{"upload_bytes",u.bytes},{"parallel_streams",o.parallel},{"failed_streams",d.failures+u.failures}};
 }
};
int main(int argc,char** argv){
 if(curl_global_init(CURL_GLOBAL_DEFAULT)!=CURLE_OK)return 1;
 int rc=0;try{Options o;for(int i=1;i<argc;i++){std::string a=argv[i];
 if(a=="--help"||a=="-h"){std::cout<<"cfspeed-cpp [--parallel N] [--duration SEC] [--base-url URL] [--json]\n";curl_global_cleanup();return 0;}
 if(a=="--json"||a=="-j"){o.output_json=true;continue;}if(a=="--insecure"||a=="-k"){o.insecure=true;continue;}
 if(++i==argc)throw std::runtime_error("Missing option value");std::string v=argv[i];
 if(a=="--parallel"||a=="-p")o.parallel=std::stoi(v);else if(a=="--duration"||a=="-d")o.duration=std::stod(v);
 else if(a=="--http-timeout")o.timeout=std::stod(v);else if(a=="--latency-samples")o.samples=std::stoi(v);else if(a=="--download-size")o.down=size_arg(v);else if(a=="--upload-size")o.up=size_arg(v);
 else if(a=="--base-url")o.base=v;else if(a=="--proxy"){if(v.empty())throw std::runtime_error("Invalid proxy");o.proxy=v;}else throw std::runtime_error("Unknown option");
 }auto r=SpeedClient(o).run();if(o.output_json)std::cout<<r.dump(2)<<'\n';else std::cout<<"Download: "<<r["download_mbps"]<<" Mbps\nUpload: "<<r["upload_mbps"]<<" Mbps\nLatency: "<<r["latency_ms"]<<" ms\nJitter: "<<r["jitter_ms"]<<" ms\nColo: "<<r["colo"]<<'\n';
 }catch(...){std::cerr<<"Speed test failed (check options, proxy and connectivity)\n";rc=1;}curl_global_cleanup();return rc;
}
