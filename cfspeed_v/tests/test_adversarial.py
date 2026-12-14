"""Adversarial offline tests: transport deadlines, early ACK, proxy isolation, configuration and resource faults."""
import importlib.util
import json
import os
from pathlib import Path
import random
import resource
import signal
import socket
import struct
import subprocess
import sys
import threading
import time

spec = importlib.util.spec_from_file_location("fixture", Path(__file__).resolve().parents[2] / "tests/conformance/cli_test.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)
binary = str(Path(sys.argv[1]).resolve())

class Adversarial(fixture.Fixture):
    def handle_expect_100(self):
        if self.server.resource_mode == "early-ack" and self.command == "POST":
            with self.server.lock:
                self.server.early += 1
            self.send_response(200)
            self.send_header("Content-Length", "0")
            self.send_header("Connection", "close")
            self.end_headers()
            self.close_connection = True
            return False
        return super().handle_expect_100()

    def do_GET(self):
        mode = self.server.resource_mode
        if mode == 'partial-worker' and self.path.startswith('/__down'):
            with self.server.lock:
                self.server.download_attempts += 1
                fail = self.server.download_attempts == 1
            if fail:
                self.record()
                self.reply(503, b'not counted')
                return
        if self.path.startswith("/__down") and mode in ("slow-header", "slow-body", "reset"):
            self.record()
            if mode == "reset":
                self.connection.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
                self.close_connection = True
                return
            if mode == "slow-header":
                time.sleep(0.8)
                self.reply(200, b"x" * 65536)
            else:
                self.send_response(200)
                self.send_header("Content-Length", "65536")
                self.end_headers()
                self.wfile.write(b"x")
                self.wfile.flush()
                time.sleep(0.8)
                self.wfile.write(b"x" * 65535)
            return
        super().do_GET()

server = fixture.StrictFixtureServer(("127.0.0.1", 0), Adversarial)
server.early = 0
server.download_attempts = 0
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
base = f"http://127.0.0.1:{server.server_port}"
args = [binary, "--base-url", base, "--parallel", "1", "--duration", "1",
        "--latency-samples", "1", "--http-timeout", "0.3", "--download-size", "64KiB",
        "--upload-size", "64KiB", "--data-cap", "128KiB", "--json"]
before = set(Path("/tmp").glob("cfspeed-v-*"))

def fatal(p, code):
    assert p.returncode == 1 and not p.stdout.strip() and code in p.stderr, (p.returncode, p.stdout, p.stderr)
    assert len(p.stderr) < 1024, p.stderr

try:
    # Reachable origin plus reachable proxy trap. Neither env proxy nor NO_PROXY changes direct mode.
    proxy = fixture.StrictFixtureServer(("127.0.0.1", 0), fixture.Fixture)
    pt = threading.Thread(target=proxy.serve_forever, daemon=True)
    pt.start()
    try:
        url = f"http://127.0.0.1:{proxy.server_port}"
        env = dict(os.environ, http_proxy=url, HTTP_PROXY=url, https_proxy=url, HTTPS_PROXY=url,
                   all_proxy=url, ALL_PROXY=url, no_proxy="", NO_PROXY="")
        p = subprocess.run(args, env=env, capture_output=True, text=True, timeout=8)
        assert p.returncode == 0 and proxy.requests == 0, (p.stderr, proxy.requests)
        count = server.requests
        p = subprocess.run(args + ["--proxy", url], env=env, capture_output=True, text=True, timeout=5)
        fatal(p, "E_INVALID_CONFIG")
        assert proxy.requests == 0 and server.requests == count
    finally:
        proxy.shutdown()
        proxy.server_close()
        pt.join()

    # A final 2xx sent in response to Expect, with zero body received, is not successful upload.
    server.resource_mode = "early-ack"
    p = subprocess.run(args + ["--http-version", "1.1", "--upload-size", "8MiB",
                              "--data-cap", "9MiB", "--duration", "2", "--http-timeout", "2"],
                       capture_output=True, text=True, timeout=10)
    fatal(p, "phase=upload")
    assert server.early > 0, "early final response fixture not exercised"

    for mode in ("slow-header", "slow-body", "reset"):
        server.resource_mode = mode
        start = time.monotonic()
        p = subprocess.run(args, capture_output=True, text=True, timeout=5)
        fatal(p, "phase=download")
        assert time.monotonic() - start < 4, mode
    server.resource_mode = None

    # Exactly one transfer worker fails, the other completes valid data.
    server.resource_mode = "partial-worker"
    p = subprocess.run(args + ["--parallel", "2", "--duration", "1.2",
                              "--http-timeout", "2", "--data-cap", "256KiB"],
                       capture_output=True, text=True, timeout=10)
    assert p.returncode == 0, (p.returncode, p.stdout, p.stderr)
    r = json.loads(p.stdout)
    fixture.jsonschema.validate(r, fixture.SCHEMA, format_checker=fixture.jsonschema.Draft202012Validator.FORMAT_CHECKER)
    assert r["failed_streams"] == 1 and r["download_bytes"] > 0 and r["upload_bytes"] > 0, r
    assert r["download_bytes"] + r["upload_bytes"] < r["reserved_payload_bytes"] <= 262144, r
    assert p.stderr.strip() == "cfspeed WARN W_PARTIAL_WORKERS port=v phase=transfer count=1", p.stderr
    server.resource_mode = None
    print("V partial-worker warning and failed-reservation accounting passed")

    # Deterministic random malformed size strings, numeric bounds, contradictory protocol/source.
    rng = random.Random(35)
    invalid = [["--download-size", "bad" + "".join(rng.choices("0123456789abcdef", k=16))] for _ in range(40)]
    invalid += [["--upload-size", "2147483648"], ["--duration", "inf"], ["--http-timeout", "-1"],
                ["--http-version", "1.1", "--http-version", "2"],
                ["--source-ip", "127.0.0.1", "--source-ip", "::1"], ["--ipv4", "--ipv6"]]
    for case in invalid:
        count = server.requests
        p = subprocess.run(args + case, capture_output=True, text=True, timeout=5)
        fatal(p, "E_INVALID_CONFIG")
        assert server.requests == count, case

    # File-size limit reproduces upload-payload write failure without filling the runner disk.
    p = subprocess.run(["prlimit", "--fsize=1024:1024", "--", *args],
                       capture_output=True, text=True, timeout=8)
    fatal(p, "E_RESOURCE")
    assert set(Path("/tmp").glob("cfspeed-v-*")) == before
finally:
    server.shutdown()
    server.server_close()
    thread.join()
assert not server.errors, server.errors
print("V adversarial early ACK, deadline, reset, environment proxy, config fuzz and file-limit regressions passed")
