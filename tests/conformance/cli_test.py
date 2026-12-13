"""Local CLI smoke tests for experimental ports. No Cloudflare traffic."""
import argparse
import http.server
import json
import math
import subprocess
import sys
import threading
import traceback
import urllib.parse
from pathlib import Path
import jsonschema

ROOT = Path(__file__).resolve().parents[2]
SCHEMA = json.loads((ROOT / "specs/result.schema.json").read_text())

class StrictFixtureServer(http.server.ThreadingHTTPServer):
    # Join request threads before evaluating recorded exceptions.
    daemon_threads = False
    block_on_close = True

    def __init__(self, *args, **kwargs):
        self.fail = False
        self.disconnects = 0
        self.errors = []
        self.requests = 0
        self.redirects = 0
        self.redirect = False
        self.lock = threading.Lock()
        super().__init__(*args, **kwargs)

    def handle_error(self, request, client_address):
        exc = sys.exc_info()[1]
        # A deadline can close a client socket while the fixture is reading
        # or writing. Count these explicitly; never ignore other exceptions.
        with self.lock:
            if isinstance(exc, (ConnectionResetError, BrokenPipeError)):
                self.disconnects += 1
            else:
                self.errors.append(traceback.format_exc())
                super().handle_error(request, client_address)


class Fixture(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    timeout = 5
    def log_message(self, *_):
        pass
    def reply(self, code, body=b""):
        self.send_response(code)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)
    def record(self):
        with self.server.lock:
            self.server.requests += 1
            if self.path.startswith('/redirect-target'):
                self.server.redirects += 1
        if self.server.redirect and not self.path.startswith('/redirect-target'):
            self.send_response(302)
            self.send_header('Location', '/redirect-target')
            self.send_header('Content-Length', '0')
            self.end_headers()
            return True
        if self.path.startswith('/redirect-target'):
            self.reply(200)
            return True
        return False
    def do_HEAD(self):
        if not self.record():
            self.reply(200)
    def do_GET(self):
        if self.record():
            return
        if self.path.startswith("/cdn-cgi/trace"):
            self.reply(200,b"colo=TEST\nloc=US\n")
        elif self.server.fail:
            self.reply(503,b"not throughput")
        else:
            size = int(urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)["bytes"][0])
            self.reply(200, b"x" * size)
    def do_POST(self):
        length = int(self.headers["Content-Length"])
        self.rfile.read(length)
        if self.record():
            return
        self.reply(503 if self.server.fail else 200,b"ok")

def check(command):
    server = StrictFixtureServer(("127.0.0.1",0),Fixture)
    thread = threading.Thread(target=server.serve_forever,daemon=True)
    thread.start()
    base=f"http://127.0.0.1:{server.server_port}"
    args=["--base-url",base,"--parallel","2","--duration","1.2","--latency-samples","3",
          "--http-timeout","2","--download-size","64KiB","--upload-size","64KiB","--json"]
    try:
        p=subprocess.run(command+args,cwd=ROOT,capture_output=True,text=True,timeout=40)
        assert p.returncode==0,(p.returncode,p.stderr,p.stdout)
        assert not p.stderr.strip(), ("Unexpected stderr on successful test", p.stderr)
        r=json.loads(p.stdout)
        jsonschema.validate(r,SCHEMA,format_checker=jsonschema.Draft202012Validator.FORMAT_CHECKER)
        assert r["colo"]=="TEST" and r["server"]=="US",r
        assert r["parallel_streams"]==2,r
        for key in ("download_mbps","upload_mbps","download_bytes","upload_bytes"):
            assert math.isfinite(r[key]) and r[key]>0,(key,r)
        for key in ("download_bytes","upload_bytes"):
            assert r[key]%65536==0,(key,r)
        server.fail=True
        p=subprocess.run(command+args,cwd=ROOT,capture_output=True,text=True,timeout=40)
        assert p.returncode==1,("Expected controlled failure, not a crash",p.returncode,p.stdout,p.stderr)
        assert not p.stdout.strip(),("Unexpected stdout on failure",p.stdout)
        assert p.stderr.strip(), "Expected diagnostic on stderr"
        assert not any(s in p.stderr.lower() for s in ("traceback (most recent call last)", "panic:", "thread 'main' panicked", "unhandled exception", "segmentation fault", "fatal error:")),p.stderr
        server.fail=False
        # Refuse redirects even if the target is reachable.
        server.redirect=True
        p=subprocess.run(command+args,cwd=ROOT,capture_output=True,text=True,timeout=40)
        assert p.returncode==1 and not p.stdout.strip() and p.stderr.strip(), (p.returncode,p.stdout,p.stderr)
        assert server.redirects==0, "Redirect followed by client"
        server.redirect=False

        # Every invalid configuration must fail before making any request.
        for invalid in (["--proxy","invalid"], ["--proxy",""], ["--duration","0"],
                        ["--duration","nan"], ["--upload-size","0B"]):
            before=server.requests
            p=subprocess.run(command+args+invalid,cwd=ROOT,capture_output=True,text=True,timeout=40)
            assert p.returncode==1,("Expected controlled failure, not a crash",invalid,p.returncode,p.stdout,p.stderr)
            assert not p.stdout.strip(),("Unexpected stdout on failure",invalid,p.stdout)
            assert p.stderr.strip(),("Expected diagnostic on stderr",invalid)
            assert not any(s in p.stderr.lower() for s in ("traceback (most recent call last)", "panic:", "thread 'main' panicked", "unhandled exception", "segmentation fault", "fatal error:")),p.stderr
            assert server.requests==before,("Invalid options made network requests",invalid)
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
        print(f"Fixture client disconnects (expected during deadlines): {server.disconnects}")
        if server.errors:
            raise AssertionError("Unexpected fixture thread exceptions:\n" + "\n".join(server.errors))
    print("Local conformance smoke tests passed:",command)
if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("command",nargs=argparse.REMAINDER)
    args=p.parse_args().command
    check(args[1:] if args and args[0]=="--" else args)
