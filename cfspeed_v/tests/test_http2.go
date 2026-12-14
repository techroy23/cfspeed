// Offline HTTP/2 positive and downgrade rejection test; Go standard library only.
package main

import (
 "crypto/tls"
 "encoding/json"
 "encoding/pem"
 "fmt"
 "io"
 "net/http"
 "net/http/httptest"
 "os"
 "os/exec"
 "path/filepath"
 "strconv"
 "strings"
 "sync/atomic"
)

func run(binary string, h2 bool) error {
 var gets, posts, heads, wrong atomic.Int64
 handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
  if (r.ProtoMajor == 2) != h2 { wrong.Add(1) }
  switch {
  case r.URL.Path == "/cdn-cgi/trace":
   fmt.Fprint(w, "colo=TEST\nloc=US\n")
  case r.Method == "HEAD" && r.URL.Path == "/__down":
   heads.Add(1)
   w.Header().Set("Content-Length", "0")
  case r.Method == "GET" && r.URL.Path == "/__down":
   n, err := strconv.Atoi(r.URL.Query().Get("bytes"))
   if err != nil || n != 65536 { http.Error(w,"bad length",400); return }
   gets.Add(1)
   w.Header().Set("Content-Length",strconv.Itoa(n))
   w.Write(make([]byte,n))
  case r.Method == "POST" && r.URL.Path == "/__up":
   n, err := io.Copy(io.Discard,io.LimitReader(r.Body,65537))
   if err != nil || n != 65536 { http.Error(w,"bad upload",400); return }
   posts.Add(1)
   fmt.Fprint(w,"ok")
  default: http.NotFound(w,r)
  }
 })
 server:=httptest.NewUnstartedServer(handler)
 server.EnableHTTP2=h2
 server.TLS=&tls.Config{MinVersion:tls.VersionTLS12}
 server.StartTLS()
 defer server.Close()
 dir,err:=os.MkdirTemp("","cfspeed-v-h2-")
 if err!=nil{return err}
 defer os.RemoveAll(dir)
 cert:=filepath.Join(dir,"ca.pem")
 if err=os.WriteFile(cert,pem.EncodeToMemory(&pem.Block{Type:"CERTIFICATE",Bytes:server.Certificate().Raw}),0600);err!=nil{return err}
 cmd:=exec.Command(binary,"--base-url",server.URL,"--http-version","2","--parallel","1","--duration","2","--latency-samples","1","--http-timeout","2","--download-size","64KiB","--upload-size","64KiB","--data-cap","128KiB","--json")
 for _,e:=range os.Environ(){if !strings.HasPrefix(e,"CURL_CA_BUNDLE="){cmd.Env=append(cmd.Env,e)}}
 cmd.Env=append(cmd.Env,"CURL_CA_BUNDLE="+cert)
 var stderr strings.Builder
 cmd.Stderr=&stderr
 out,err:=cmd.Output()
 if !h2 {
  if err==nil || len(strings.TrimSpace(string(out)))!=0 || !strings.Contains(stderr.String(),"E_TRANSPORT") { return fmt.Errorf("downgrade not rejected: %v %s %s",err,out,stderr.String()) }
  if gets.Load()!=0 || posts.Load()!=0 { return fmt.Errorf("transfer after rejected negotiation") }
  return nil
 }
 if err!=nil{return fmt.Errorf("HTTP/2 failed: %w: %s",err,stderr.String())}
 var result struct { Protocol string `json:"http_version"`; Down int64 `json:"download_bytes"`; Up int64 `json:"upload_bytes"` }
 if err=json.Unmarshal(out,&result);err!=nil{return err}
 if result.Protocol!="2" || result.Down!=65536 || result.Up!=65536 || gets.Load()!=1 || posts.Load()!=1 || heads.Load()<1 || wrong.Load()!=0 {return fmt.Errorf("unexpected HTTP/2 evidence: %s",out)}
 return nil
}

func main(){
 if len(os.Args)!=2 {panic("usage: go run test_http2.go BINARY")}
 for _,h2:=range []bool{true,false}{if err:=run(os.Args[1],h2);err!=nil{fmt.Fprintln(os.Stderr,err);os.Exit(1)}}
 fmt.Println("HTTP/2 negotiated for discovery, latency, download and upload; HTTP/1.1 downgrade rejected")
}
