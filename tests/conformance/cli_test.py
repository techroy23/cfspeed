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
        self.resource_mode = None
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
            if self.server.resource_mode=="oversized-trace":
                self.reply(200,b"colo=BAD\nloc=BAD\n"+b"x"*65536)
            elif self.server.resource_mode=="unsafe-trace":
                self.reply(200,b"colo=\x1b[31mBAD\nloc="+b"x"*65+b"\n")
            else:
                self.reply(200,b"colo=TEST\nloc=US\n")
        elif self.server.fail:
            self.reply(503,b"not throughput")
        else:
            size = int(urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)["bytes"][0])
            if self.server.resource_mode=="oversized-download":
                self.reply(200,b"x"*(size+1))
            elif self.server.resource_mode=="truncated-download":
                self.send_response(200)
                self.send_header("Content-Length",str(size))
                self.send_header("Connection","close")
                self.end_headers()
                self.wfile.write(b"x"*(size//2))
                self.close_connection=True
            else:
                self.reply(200, b"x" * size)
    def do_POST(self):
        length = int(self.headers["Content-Length"])
        self.rfile.read(length)
        if self.record():
            return
        self.reply(503 if self.server.fail else 200,b"x"*65537 if self.server.resource_mode=="oversized-upload-response" else b"ok")

def check(command, resource_gates=False, diagnostic_gates=False, discovery_warning_port=None):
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

        if resource_gates:
            for invalid in (["--duration","86401"],["--http-timeout","86401"],
                            ["--latency-samples","10001"],["--upload-size","257MiB"],
                            ["--download-size","2GiB"]):
                before=server.requests
                p=subprocess.run(command+args+invalid,cwd=ROOT,capture_output=True,text=True,timeout=40)
                assert p.returncode==1 and not p.stdout.strip() and p.stderr.strip(),(invalid,p.returncode,p.stdout,p.stderr)
                assert not any(s in p.stderr.lower() for s in ("traceback (most recent call last)","panic:","thread 'main' panicked","unhandled exception","segmentation fault","fatal error:")),p.stderr
                assert server.requests==before,("Out-of-range option made network requests",invalid)
            for mode in ("oversized-download","truncated-download","oversized-upload-response"):
                server.resource_mode=mode
                p=subprocess.run(command+args,cwd=ROOT,capture_output=True,text=True,timeout=40)
                assert p.returncode==1 and not p.stdout.strip() and p.stderr.strip(),(mode,p.returncode,p.stdout,p.stderr)
                assert not any(s in p.stderr.lower() for s in ("traceback (most recent call last)","panic:","thread 'main' panicked","unhandled exception","segmentation fault","fatal error:")),p.stderr
            for mode in ("oversized-trace","unsafe-trace"):
                server.resource_mode=mode
                p=subprocess.run(command+args,cwd=ROOT,capture_output=True,text=True,timeout=40)
                assert p.returncode==0,(mode,p.returncode,p.stdout,p.stderr)
                if discovery_warning_port is None:
                    assert not p.stderr.strip(), (mode,p.stderr)
                else:
                    assert p.stderr.strip()==f'cfspeed WARN W_DISCOVERY_INVALID port={discovery_warning_port} phase=discovery reason=invalid_or_missing_identifier', (mode,p.stderr)
                result=json.loads(p.stdout)
                jsonschema.validate(result,SCHEMA,format_checker=jsonschema.Draft202012Validator.FORMAT_CHECKER)
                # Both absent/empty and the historical Python "unknown" sentinel are safe.
                assert result.get("colo","") in ("","unknown") and result.get("server","unknown")=="unknown",(mode,result)
                assert all(result[k]>0 and result[k]%65536==0 for k in ("download_bytes","upload_bytes")),(mode,result)
            server.resource_mode=None
            print("Resource safety regression checks passed:",command)

        if diagnostic_gates:
            def diagnostic(p, codes, phase):
                assert p.returncode==1 and not p.stdout.strip(),(p.returncode,p.stdout,p.stderr)
                lines=p.stderr.strip().splitlines()
                assert len(lines)==1 and len(lines[0])<=512,lines
                assert lines[0].startswith("cfspeed ERROR "),lines
                assert any(" "+code+" " in lines[0] for code in codes),lines
                assert "phase="+phase in lines[0],lines
                assert all(32<=ord(c)<127 for c in lines[0]),lines
                assert "redact-test-secret" not in p.stderr and "127.0.0.1" not in p.stderr,lines
            before=server.requests
            bad=subprocess.run(command+args+["--proxy","http://redact-test-secret@127.0.0.1:1/?invalid=1"],cwd=ROOT,capture_output=True,text=True,timeout=40)
            diagnostic(bad,["E_INVALID_CONFIG"],"config")
            assert server.requests==before
            for mode,phase,codes in (("oversized-download","download",["E_RESPONSE_LIMIT"]),
                                     ("truncated-download","download",["E_RESPONSE_INVALID","E_TRANSPORT"]),
                                     ("oversized-upload-response","upload",["E_RESPONSE_LIMIT"])):
                server.resource_mode=mode
                bad=subprocess.run(command+args,cwd=ROOT,capture_output=True,text=True,timeout=40)
                diagnostic(bad,codes,phase)
            server.resource_mode=None
            print("Fatal diagnostic regression checks passed:",command)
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
    p.add_argument("--resource-gates",action="store_true")
    p.add_argument("--diagnostic-gates",action="store_true")
    p.add_argument("command",nargs=argparse.REMAINDER)
    options=p.parse_args()
    args=options.command
    check(args[1:] if args and args[0]=="--" else args,options.resource_gates,options.diagnostic_gates)
