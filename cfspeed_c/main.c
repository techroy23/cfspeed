#define _POSIX_C_SOURCE 200809L
#include <curl/curl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include <math.h>
#include <time.h>
#include <errno.h>
#include <unistd.h>
typedef struct {int parallel,samples,json,insecure;double duration,timeout;size_t down,up;const char *base,*proxy;} Options;
static Options o={4,20,0,0,10,30,10485760,10485760,"https://speed.cloudflare.com",""};
static atomic_ullong nonce;
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec/1e9;}
static void pause_ms(long ms){struct timespec t={ms/1000,(ms%1000)*1000000};nanosleep(&t,NULL);}
static int cmp(const void *a,const void *b){double x=*(const double*)a,y=*(const double*)b;return (x>y)-(x<y);}
static double median(double *x,size_t n){if(!n)return 0;qsort(x,n,sizeof(*x),cmp);return (x[(n-1)/2]+x[n/2])/2;}
static size_t parse_size(const char *s){char *end;errno=0;unsigned long long n=strtoull(s,&end,10);if(errno||end==s||!n||!isdigit((unsigned char)*s))return 0;while(*end==' ')end++;const char *u[]={"B","KB","MB","GB","KiB","MiB","GiB"};size_t f[]={1,1000,1000000,1000000000,1024,1048576,1073741824};for(int i=0;i<7;i++)if(!strcasecmp(end,u[i])&&n<=2147483647/f[i])return n*f[i];return 0;}
static int starts(const char *s,const char *p){return !strncmp(s,p,strlen(p));}
static int valid_url(const char *s){CURLU *u=curl_url();char *host=NULL,*scheme=NULL,*user=NULL,*query=NULL,*fragment=NULL;int ok=0;if(u&&curl_url_set(u,CURLUPART_URL,s,0)==CURLUE_OK&&curl_url_get(u,CURLUPART_HOST,&host,0)==CURLUE_OK&&curl_url_get(u,CURLUPART_SCHEME,&scheme,0)==CURLUE_OK)ok=(!strcmp(scheme,"http")||!strcmp(scheme,"https"))&&curl_url_get(u,CURLUPART_USER,&user,0)!=CURLUE_OK&&curl_url_get(u,CURLUPART_QUERY,&query,0)!=CURLUE_OK&&curl_url_get(u,CURLUPART_FRAGMENT,&fragment,0)!=CURLUE_OK;curl_free(host);curl_free(scheme);curl_free(user);curl_free(query);curl_free(fragment);if(u)curl_url_cleanup(u);return ok;}
typedef struct {uint64_t bytes;int collect;char text[65537];} Reply;
static size_t write_cb(char *p,size_t a,size_t b,void *v){Reply *r=v;size_t n=a*b;if(r->collect){if(n>65536-r->bytes)return 0;memcpy(r->text+r->bytes,p,n);r->text[r->bytes+n]=0;}r->bytes+=n;return n;}
static int request(CURL *c,const char *path,int method,double timeout,const unsigned char *payload,Reply *r){
 if(!c||timeout<=0)return 0;
 char url[8192];int n=snprintf(url,sizeof(url),"%s%s",o.base,path);if(n<0||n>=(int)sizeof(url))return 0;
 r->bytes=0;r->text[0]=0;curl_easy_reset(c);curl_easy_setopt(c,CURLOPT_URL,url);curl_easy_setopt(c,CURLOPT_PROTOCOLS_STR,"http,https");curl_easy_setopt(c,CURLOPT_NOSIGNAL,1L);curl_easy_setopt(c,CURLOPT_TIMEOUT_MS,(long)fmax(1,timeout*1000));curl_easy_setopt(c,CURLOPT_PROXY,o.proxy);curl_easy_setopt(c,CURLOPT_NOPROXY,"");curl_easy_setopt(c,CURLOPT_SSL_VERIFYPEER,o.insecure?0L:1L);curl_easy_setopt(c,CURLOPT_SSL_VERIFYHOST,o.insecure?0L:2L);curl_easy_setopt(c,CURLOPT_USERAGENT,"cfspeed/1.0");curl_easy_setopt(c,CURLOPT_WRITEFUNCTION,write_cb);curl_easy_setopt(c,CURLOPT_WRITEDATA,r);
 if(method==1)curl_easy_setopt(c,CURLOPT_NOBODY,1L);
 if(method==2){curl_easy_setopt(c,CURLOPT_POST,1L);curl_easy_setopt(c,CURLOPT_POSTFIELDS,payload);curl_easy_setopt(c,CURLOPT_POSTFIELDSIZE_LARGE,(curl_off_t)o.up);}
 struct curl_slist *headers=NULL;headers=curl_slist_append(headers,"Accept-Encoding: identity");if(!headers)return 0;struct curl_slist *h=curl_slist_append(headers,"Expect:");if(!h){curl_slist_free_all(headers);return 0;}headers=h;curl_easy_setopt(c,CURLOPT_HTTPHEADER,headers);
 CURLcode code=curl_easy_perform(c);long status=0;curl_easy_getinfo(c,CURLINFO_RESPONSE_CODE,&status);curl_slist_free_all(headers);return code==CURLE_OK&&status>=200&&status<300;
}
static double probe(CURL *c,double limit){Reply r={0};double t=now();return request(c,"/__down?bytes=0",1,limit,NULL,&r)?(now()-t)*1000:-1;}
typedef struct {double deadline;const unsigned char *payload;int upload;uint64_t bytes;int failed;} Worker;
static void *worker(void *arg){Worker *w=arg;CURL *c=curl_easy_init();if(!c){w->failed=1;return NULL;}Reply r={0};while(w->deadline-now()>.002){char path[160];unsigned long long id=atomic_fetch_add(&nonce,1);if(w->upload)snprintf(path,sizeof(path),"/__up?nocache=%llu",id);else snprintf(path,sizeof(path),"/__down?bytes=%zu&nocache=%llu",o.down,id);if(!request(c,path,w->upload?2:0,fmin(o.timeout,w->deadline-now()),w->payload,&r)){if(w->deadline-now()>.002)w->failed=1;break;}w->bytes+=w->upload?o.up:r.bytes;}curl_easy_cleanup(c);return NULL;}
typedef struct{double deadline;atomic_bool done;double *values;size_t n,cap;} Probe;
static void *loaded(void *arg){Probe *p=arg;CURL *c=curl_easy_init();if(!c)return NULL;while(!atomic_load(&p->done)&&p->deadline-now()>.5){pause_ms(500);double r=p->deadline-now();if(r<=0||atomic_load(&p->done))break;double x=probe(c,fmin(r,o.timeout));if(x>=0&&p->n<p->cap)p->values[p->n++]=x;}curl_easy_cleanup(c);return NULL;}
typedef struct{uint64_t bytes;double mbps,loaded;int failed;} Phase;
static int phase(int upload,Phase *out){
 unsigned char *payload=NULL;if(upload){payload=malloc(o.up);if(!payload)return 0;FILE *f=fopen("/dev/urandom","rb");if(!f||fread(payload,1,o.up,f)!=o.up){if(f)fclose(f);free(payload);return 0;}fclose(f);}
 size_t cap=(size_t)(o.duration*2)+2;double *samples=calloc(cap,sizeof(double));if(!samples){free(payload);return 0;}
 Worker w[64]={0};pthread_t threads[64],pt;double start=now(),end=start+o.duration;Probe p={.deadline=end,.values=samples,.cap=cap};atomic_init(&p.done,0);int has_probe=pthread_create(&pt,NULL,loaded,&p)==0;
 int count=0;for(int i=0;i<o.parallel;i++){w[i]=(Worker){.deadline=end,.payload=payload,.upload=upload};if(pthread_create(&threads[i],NULL,worker,&w[i]))break;count++;}
 for(int i=0;i<count;i++){pthread_join(threads[i],NULL);out->bytes+=w[i].bytes;out->failed+=w[i].failed;}
 double elapsed=now()-start;atomic_store(&p.done,1);if(has_probe)pthread_join(pt,NULL);out->loaded=median(samples,p.n);out->mbps=out->bytes*8.0/elapsed/1e6;free(samples);free(payload);return count==o.parallel&&has_probe&&out->bytes>0;
}
static void token(char *out,size_t max,const char *s){size_t i=0;while(i+1<max&&(isalnum((unsigned char)s[i])||s[i]=='-'||s[i]=='_')){out[i]=s[i];i++;}out[i]=0;}
static int run(void){CURL *c=curl_easy_init();if(!c)return 0;Reply r={.collect=1};char colo[64]="",server[64]="unknown",stamp[40];time_t t=time(NULL);struct tm tm;gmtime_r(&t,&tm);strftime(stamp,sizeof(stamp),"%Y-%m-%dT%H:%M:%SZ",&tm);
 if(request(c,"/cdn-cgi/trace",0,o.timeout,NULL,&r)){char *save=NULL;for(char *l=strtok_r(r.text,"\n",&save);l;l=strtok_r(NULL,"\n",&save)){if(starts(l,"colo="))token(colo,sizeof(colo),l+5);if(starts(l,"loc="))token(server,sizeof(server),l+4);}}
 double *idle=calloc(o.samples,sizeof(double));if(!idle){curl_easy_cleanup(c);return 0;}size_t n=0;for(int i=0;i<o.samples;i++){double x=probe(c,o.timeout);if(x>=0)idle[n++]=x;}curl_easy_cleanup(c);if(!n){free(idle);return 0;}double m=median(idle,n);for(size_t i=0;i<n;i++)idle[i]=fabs(idle[i]-m);double j=median(idle,n);free(idle);Phase d={0},u={0};if(!phase(0,&d)||!phase(1,&u))return 0;
 if(o.json)printf("{\"download_mbps\":%.9g,\"upload_mbps\":%.9g,\"latency_ms\":%.9g,\"jitter_ms\":%.9g,\"loaded_latency_ms\":%.9g,\"upload_loaded_latency_ms\":%.9g,\"colo\":\"%s\",\"server\":\"%s\",\"timestamp\":\"%s\",\"download_bytes\":%llu,\"upload_bytes\":%llu,\"parallel_streams\":%d,\"failed_streams\":%d}\n",d.mbps,u.mbps,m,j,d.loaded,u.loaded,colo,server,stamp,(unsigned long long)d.bytes,(unsigned long long)u.bytes,o.parallel,d.failed+u.failed);
 else printf("Download: %.2f Mbps\nUpload: %.2f Mbps\nLatency: %.2f ms\nJitter: %.2f ms\n",d.mbps,u.mbps,m,j);return 1;}
static int number(const char *s,double *v){char *end;errno=0;*v=strtod(s,&end);return !errno&&end!=s&&!*end&&isfinite(*v);}
int main(int argc,char **argv){int ok=0;char *base=NULL;if(curl_global_init(CURL_GLOBAL_DEFAULT)!=CURLE_OK)return 1;atomic_init(&nonce,(unsigned long long)time(NULL)*1000000+(unsigned long long)getpid());
 for(int i=1;i<argc;i++){const char *k=argv[i];if(!strcmp(k,"--help")||!strcmp(k,"-h")){puts("cfspeed-c --parallel N --duration SEC --base-url URL --json");ok=1;goto finish;}if(!strcmp(k,"--json")||!strcmp(k,"-j")){o.json=1;continue;}if(!strcmp(k,"--insecure")||!strcmp(k,"-k")){o.insecure=1;continue;}if(++i>=argc)goto finish;const char *v=argv[i];double x;
 if(!strcmp(k,"--parallel")||!strcmp(k,"-p")){if(!number(v,&x)||floor(x)!=x)goto finish;o.parallel=(int)fmax(1,fmin(64,x));}
 else if(!strcmp(k,"--latency-samples")){if(!number(v,&x)||floor(x)!=x||x<1||x>10000)goto finish;o.samples=(int)x;}
 else if(!strcmp(k,"--duration")||!strcmp(k,"-d")){if(!number(v,&o.duration))goto finish;}
 else if(!strcmp(k,"--http-timeout")){if(!number(v,&o.timeout))goto finish;}
 else if(!strcmp(k,"--download-size")){if(!(o.down=parse_size(v)))goto finish;}
 else if(!strcmp(k,"--upload-size")){if(!(o.up=parse_size(v)))goto finish;}
 else if(!strcmp(k,"--base-url"))o.base=v;
 else if(!strcmp(k,"--proxy")){if(!*v||!(starts(v,"http://")||starts(v,"https://")||starts(v,"socks5://")||starts(v,"socks5h://")))goto finish;o.proxy=v;}
 else goto finish;
 }if(o.duration<=0||o.timeout<=0||o.duration>86400||o.timeout>86400||!valid_url(o.base))goto finish;
 base=strdup(o.base);if(!base)goto finish;size_t n=strlen(base);while(n&&base[n-1]=='/')base[--n]=0;o.base=base;ok=run();
 finish:free(base);curl_global_cleanup();if(!ok)fputs("Speed test failed (check options, proxy and connectivity)\n",stderr);return ok?0:1;}
