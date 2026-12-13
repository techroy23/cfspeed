"""Local CLI smoke tests for experimental ports. No Cloudflare traffic."""
import argparse
import http.server
import json
import math
import subprocess
import threading
import urllib.parse
from pathlib import Path
import jsonschema

ROOT = Path(__file__).resolve().parents[2]
SCHEMA = json.loads((ROOT / "specs/result.schema.json").read_text())

class Fixture(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    fail = False
    def log_message(self, *_):
        pass
    def reply(self, code, body=b""):
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            try:
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                pass
    def do_HEAD(self):
        self.reply(200)
    def do_GET(self):
        if self.path.startswith("/cdn-cgi/trace"):
            self.reply(200,b"colo=TEST\nloc=US\n")
        elif self.fail:
            self.reply(503,b"not throughput")
        else:
            size = int(urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)["bytes"][0])
            self.reply(200, b"x" * size)
    def do_POST(self):
        length = int(self.headers["Content-Length"])
        self.rfile.read(length)
        self.reply(503 if self.fail else 200,b"ok")

def check(command):
    server = http.server.ThreadingHTTPServer(("127.0.0.1",0),Fixture)
    thread = threading.Thread(target=server.serve_forever,daemon=True)
    thread.start()
    base=f"http://127.0.0.1:{server.server_port}"
    args=["--base-url",base,"--parallel","2","--duration","1.2","--latency-samples","3",
          "--http-timeout","2","--download-size","64KiB","--upload-size","64KiB","--json"]
    try:
        p=subprocess.run(command+args,cwd=ROOT,capture_output=True,text=True,timeout=40)
        assert p.returncode==0,(p.returncode,p.stderr,p.stdout)
        r=json.loads(p.stdout)
        jsonschema.validate(r,SCHEMA,format_checker=jsonschema.Draft202012Validator.FORMAT_CHECKER)
        assert r["colo"]=="TEST" and r["server"]=="US",r
        assert r["parallel_streams"]==2,r
        for key in ("download_mbps","upload_mbps","download_bytes","upload_bytes"):
            assert math.isfinite(r[key]) and r[key]>0,(key,r)
        for key in ("download_bytes","upload_bytes"):
            assert r[key]%65536==0,(key,r)
        Fixture.fail=True
        p=subprocess.run(command+args,cwd=ROOT,capture_output=True,text=True,timeout=40)
        assert p.returncode!=0,(p.stdout,p.stderr)
        Fixture.fail=False
        p=subprocess.run(command+args+["--proxy","invalid"],cwd=ROOT,capture_output=True,text=True,timeout=40)
        assert p.returncode!=0,(p.stdout,p.stderr)
        print("Local conformance smoke tests passed:",command)
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("command",nargs=argparse.REMAINDER)
    args=p.parse_args().command
    check(args[1:] if args and args[0]=="--" else args)
