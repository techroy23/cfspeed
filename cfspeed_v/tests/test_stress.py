"""Offline SDK, output failure, and bounded concurrent process regressions."""
import importlib.util
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import threading
import time

spec = importlib.util.spec_from_file_location("fixture", Path(__file__).resolve().parents[2] / "tests/conformance/cli_test.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)
binary, sdk = sys.argv[1:3]

class StressServer(fixture.StrictFixtureServer):
    request_queue_size = 128

class StressFixture(fixture.Fixture):
    def do_GET(self):
        if getattr(self.server, "slow", False) and self.path.startswith("/__down"):
            time.sleep(0.15)
        super().do_GET()

server = StressServer(("127.0.0.1", 0), StressFixture)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
base = f"http://127.0.0.1:{server.server_port}"
args = [binary, "--base-url", base, "--latency-samples", "1", "--duration", "2",
        "--parallel", "1", "--http-timeout", "2", "--download-size", "64KiB",
        "--upload-size", "64KiB", "--data-cap", "128KiB", "--json"]
before = set(Path("/tmp").glob("cfspeed-v-*"))
try:
    p = subprocess.run([sdk, base], capture_output=True, text=True, timeout=15)
    assert p.returncode == 0, p.stderr
    r = json.loads(p.stdout)
    assert r["download_bytes"] == r["upload_bytes"] == 65536, r

    with open("/dev/full", "wb", buffering=0) as sink:
        p = subprocess.run(args, stdout=sink, stderr=subprocess.PIPE, text=True, timeout=15)
    assert p.returncode == 1 and "E_OUTPUT_WRITE port=v phase=output" in p.stderr, p

    # Broken pipe must be reported rather than exiting with SIGPIPE.
    p = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    p.stdout.close()
    try:
        p.stdout = None
        _, err = p.communicate(timeout=15)
        assert p.returncode == 1 and "E_OUTPUT_WRITE port=v phase=output" in err, err
    finally:
        if p.poll() is None:
            p.kill()
            p.wait()
        if p.stderr:
            p.stderr.close()

    # Sample child count, RSS and descriptors under high concurrency, then cancel.
    server.slow = True
    stress = args + ["--parallel", "64", "--duration", "10", "--data-cap", "64MiB"]
    for sig in (signal.SIGINT, signal.SIGTERM):
        p = subprocess.Popen(stress, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        observed = set()
        peak = 0
        try:
            until = time.monotonic() + 1.0
            while time.monotonic() < until and p.poll() is None:
                proc = Path(f"/proc/{p.pid}")
                try:
                    children = set((proc / "task" / str(p.pid) / "children").read_text().split())
                    observed.update(children)
                    peak = max(peak, len(children))
                    rss = next(int(line.split()[1]) for line in (proc / "status").read_text().splitlines() if line.startswith("VmRSS:"))
                    assert rss < 256 * 1024, rss
                    assert len(list((proc / "fd").iterdir())) < 256
                    assert len(children) <= 65, children
                except (FileNotFoundError, ProcessLookupError):
                    break
                time.sleep(0.01)
            assert p.poll() is None, "stress ended before cancellation"
            p.send_signal(sig)
            out, err = p.communicate(timeout=10)
            assert p.returncode == 1 and not out.strip() and "E_CANCELLED" in err, (p.returncode, out, err)
            assert all(not Path(f"/proc/{pid}").exists() for pid in observed), observed
            assert peak >= 2, "concurrent children were not observed"
            print("Sampled peak child count:", peak)
        finally:
            if p.poll() is None:
                p.kill()
                p.communicate()
finally:
    server.shutdown()
    server.server_close()
    thread.join()
assert not server.errors, server.errors
assert set(Path("/tmp").glob("cfspeed-v-*")) == before
print("SDK integration, output I/O errors, and 64-worker cancellation stress passed")
