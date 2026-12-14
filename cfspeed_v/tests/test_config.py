"""V-specific offline configuration regression tests."""
import subprocess
import sys

binary = sys.argv[1]
cases = [
    ["--source-ip", ""],
    ["--http-version", ""],
    ["--ipv4", "--ipv6"],
    ["--source-ip", "not-an-ip"],
    ["--source-ip", "999.999.999.999"],
    ["--ipv4", "--source-ip", "::1"],
    ["--ipv6", "--source-ip", "127.0.0.1"],
    ["--http-version", "9"],
    ["--upload-size", "257MiB"],
    ["--duration", "NaN"],
    ["--duration", "not-a-number"],
    ["--http-timeout", "invalid"],
    ["--parallel", "invalid"],
    ["--latency-samples", "invalid"],
    ["--download-size", ""],
    ["--upload-size", "999999999999999999999999999999GiB"],
    ["--data-cap", "invalid"],
    ["--base-url", "https://"],
    ["--base-url", "http:///missing-host"],
    ["--base-url", "http://127.0.0.1/\x1b"],
    ["--proxy", "http://secret:password@127.0.0.1:9"],
]
for args in cases:
    result = subprocess.run([binary, *args, "--json"], capture_output=True, text=True, timeout=5)
    assert result.returncode != 0, (args, result)
    assert not result.stdout.strip(), (args, result.stdout)
    assert "cfspeed ERROR E_INVALID_CONFIG port=v" in result.stderr, (args, result.stderr)
    assert "secret" not in result.stderr and "password" not in result.stderr
print("V configuration regression tests passed")

# Verify actual IPv4 binding and negotiated HTTP/1.1 against the shared fixture.
import importlib.util
from pathlib import Path
spec = importlib.util.spec_from_file_location("fixture", Path(__file__).resolve().parents[2] / "tests/conformance/cli_test.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)
fixture.check([binary, "--ipv4", "--source-ip", "127.0.0.1", "--http-version", "1.1"])

# Exercise cap accounting, adaptive bounds and cancellation against loopback.
import json
import threading
import time
import signal
from glob import glob
server = fixture.StrictFixtureServer(("127.0.0.1", 0), fixture.Fixture)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
args = [binary, "--base-url", f"http://127.0.0.1:{server.server_port}",
        "--parallel", "4", "--duration", "2", "--latency-samples", "2",
        "--download-size", "64KiB", "--upload-size", "64KiB", "--json"]
try:
    for invalid in (["--duration", "bad"], ["--parallel", "bad"], ["--upload-size", "bad"], ["--http-timeout", "bad"], ["--latency-samples", "bad"], ["--data-cap", "bad"]):
        before = server.requests
        rejected = subprocess.run(args + invalid, capture_output=True, text=True, timeout=5)
        assert rejected.returncode == 1 and not rejected.stdout.strip(), (invalid, rejected)
        assert "E_INVALID_CONFIG port=v phase=config" in rejected.stderr, (invalid, rejected.stderr)
        assert server.requests == before, invalid
    p = subprocess.run(args + ["--adaptive", "--data-cap", "512KiB"], capture_output=True, text=True, timeout=15)
    assert p.returncode == 0, p.stderr
    r = json.loads(p.stdout)
    assert 0 < r["download_bytes"] + r["upload_bytes"] <= r["reserved_payload_bytes"] <= 524288, r
    assert 1 <= r["download_peak_streams"] <= 4, r
    assert 1 <= r["upload_peak_streams"] <= 4, r
    for sig in (signal.SIGINT, signal.SIGTERM):
        with subprocess.Popen(args + ["--duration", "30"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) as p:
            try:
                time.sleep(0.5)
                children = Path(f'/proc/{p.pid}/task/{p.pid}/children').read_text().split()
                p.send_signal(sig)
                out, err = p.communicate(timeout=5)
                assert p.returncode == 1 and not out.strip() and "E_CANCELLED" in err, (p.returncode, out, err)
                assert all(not Path(f'/proc/{pid}').exists() for pid in children), children
            finally:
                if p.poll() is None:
                    p.kill()
                    p.communicate()
finally:
    server.shutdown()
    server.server_close()
    thread.join()
assert not server.errors, server.errors
print("V cap, adaptive bounds and signal cancellation regression tests passed")

# Exercise malformed response and diagnostic boundaries using the existing fixture.
# Keep shared fatal diagnostics, but test V-specific discovery warnings locally.
fixture.check([binary], diagnostic_gates=True)

# Equivalent resource gates, using the shared server and schema without modifying them.
command = [str(Path(binary).resolve())]
server = fixture.StrictFixtureServer(("127.0.0.1", 0), fixture.Fixture)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
args = ["--base-url", f"http://127.0.0.1:{server.server_port}", "--parallel", "2",
        "--duration", "1.2", "--latency-samples", "3", "--http-timeout", "2",
        "--download-size", "64KiB", "--upload-size", "64KiB", "--json"]
try:
    for invalid in (["--duration","86401"],["--http-timeout","86401"],
                    ["--latency-samples","10001"],["--upload-size","257MiB"],
                    ["--download-size","2GiB"]):
        before=server.requests
        p=subprocess.run(command+args+invalid,cwd=fixture.ROOT,capture_output=True,text=True,timeout=40)
        assert p.returncode==1 and not p.stdout.strip() and p.stderr.strip(),(invalid,p.returncode,p.stdout,p.stderr)
        assert not any(s in p.stderr.lower() for s in ("traceback (most recent call last)","panic:","thread 'main' panicked","unhandled exception","segmentation fault","fatal error:")),p.stderr
        assert server.requests==before,("Out-of-range option made network requests",invalid)
    for mode in ("oversized-download","truncated-download","oversized-upload-response"):
        server.resource_mode=mode
        p=subprocess.run(command+args,cwd=fixture.ROOT,capture_output=True,text=True,timeout=40)
        assert p.returncode==1 and not p.stdout.strip() and p.stderr.strip(),(mode,p.returncode,p.stdout,p.stderr)
        assert not any(s in p.stderr.lower() for s in ("traceback (most recent call last)","panic:","thread 'main' panicked","unhandled exception","segmentation fault","fatal error:")),p.stderr
    for mode in ("oversized-trace","unsafe-trace"):
        server.resource_mode=mode
        p=subprocess.run(command+args,cwd=fixture.ROOT,capture_output=True,text=True,timeout=40)
        assert p.returncode==0,(mode,p.returncode,p.stdout,p.stderr)
        assert p.stderr.strip() == 'cfspeed WARN W_DISCOVERY_INVALID port=v phase=discovery reason=invalid_or_missing_identifier', (mode,p.stderr)
        result=json.loads(p.stdout)
        fixture.jsonschema.validate(result,fixture.SCHEMA,format_checker=fixture.jsonschema.Draft202012Validator.FORMAT_CHECKER)
        # Both absent/empty and the historical Python "unknown" sentinel are safe.
        assert result.get("colo","") in ("","unknown") and result.get("server","unknown")=="unknown",(mode,result)
        assert all(result[k]>0 and result[k]%65536==0 for k in ("download_bytes","upload_bytes")),(mode,result)
    server.resource_mode=None
    print("V resource safety and discovery warning regression checks passed:",command)

finally:
    server.shutdown()
    server.server_close()
    thread.join()
assert not server.errors, server.errors

# IPv6 loopback and source binding (Linux runner must provide IPv6).
import socket
class IPv6Fixture(fixture.StrictFixtureServer):
    address_family = socket.AF_INET6
server = IPv6Fixture(("::1", 0), fixture.Fixture)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
try:
    p = subprocess.run([binary, "--base-url", f"http://[::1]:{server.server_port}",
        "--ipv6", "--source-ip", "::1", "--http-version", "1.1",
        "--duration", "1", "--parallel", "2", "--latency-samples", "2",
        "--download-size", "64KiB", "--upload-size", "64KiB", "--json"],
        capture_output=True, text=True, timeout=15)
    assert p.returncode == 0, p.stderr
    assert json.loads(p.stdout)["http_version"] == "1.1"
finally:
    server.shutdown()
    server.server_close()
    thread.join()
assert not server.errors, server.errors

# Repeated runs must not leave private work directories behind.
from glob import glob
before = set(glob("/tmp/cfspeed-v-*"))
for _ in range(3):
    p = subprocess.run([binary, "--base-url", "http://127.0.0.1:1",
        "--http-timeout", "0.2", "--latency-samples", "1",
        "--upload-size", "64KiB", "--json"], capture_output=True, text=True, timeout=5)
    assert p.returncode == 1 and not p.stdout.strip()
assert set(glob("/tmp/cfspeed-v-*")) == before
print("V IPv6 and repeated failure cleanup tests passed")
