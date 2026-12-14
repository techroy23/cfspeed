"""Measure sustained aggregate resource use in both transfer phases."""
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import threading
import time

spec = importlib.util.spec_from_file_location("fixture", Path(__file__).resolve().parents[1] / "tests/conformance/cli_test.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)
class Server(fixture.StrictFixtureServer):
    request_queue_size = 128
class Slow(fixture.Fixture):
    def do_GET(self):
        if self.path.startswith("/__down"):
            time.sleep(0.08)
        super().do_GET()
    def do_POST(self):
        time.sleep(0.08)
        super().do_POST()

server = Server(("127.0.0.1", 0), Slow)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
before = set(Path("/tmp").glob("cfspeed-v-*"))
peaks = dict(children=0, rss_kib=0, descriptors=0, sockets=0, disk_bytes=0)
p = subprocess.Popen([sys.argv[1], "--base-url", f"http://127.0.0.1:{server.server_port}",
                      "--parallel", "64", "--duration", "3", "--http-timeout", "2",
                      "--latency-samples", "1", "--download-size", "64KiB", "--upload-size", "64KiB",
                      "--data-cap", "256MiB", "--json"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
seen = set()
complete_concurrent_samples = 0
inaccessible_samples = 0
try:
    until = time.monotonic() + 20
    while p.poll() is None:
        assert time.monotonic() < until, "sustained stress deadline"
        try:
            children = (Path(f"/proc/{p.pid}/task/{p.pid}/children").read_text().split())
        except FileNotFoundError:
            break
        seen.update(children)
        totals = dict(children=len(children), rss_kib=0, descriptors=0, sockets=0, disk_bytes=0)
        complete = True
        for pid in [str(p.pid), *children]:
            proc = Path("/proc") / pid
            try:
                totals["rss_kib"] += next((int(l.split()[1]) for l in (proc/"status").read_text().splitlines() if l.startswith("VmRSS:")),0)
                for fd in (proc/"fd").iterdir():
                    totals["descriptors"] += 1
                    try:
                        totals["sockets"] += str(fd.readlink()).startswith("socket:")
                    except (FileNotFoundError, PermissionError):
                        complete = False
            except (FileNotFoundError, ProcessLookupError, PermissionError):
                complete = False
                continue
        for d in set(Path("/tmp").glob("cfspeed-v-*")) - before:
            try:
                files = list(d.iterdir())
            except FileNotFoundError:
                continue
            for f in files:
                try:
                    totals["disk_bytes"] += f.stat().st_size
                except FileNotFoundError:
                    pass
        if complete and len(children) >= 32:
            complete_concurrent_samples += 1
        if not complete:
            inaccessible_samples += 1
        for k in peaks:
            peaks[k] = max(peaks[k], totals[k])
        assert totals["children"] <= 65, totals
        assert totals["rss_kib"] < 2 * 1024 * 1024, totals
        assert totals["descriptors"] < 4096 and totals["sockets"] < 512, totals
        assert totals["disk_bytes"] < 2 * 1024 * 1024, totals
        time.sleep(0.05)
    out, err = p.communicate(timeout=5)
    assert p.returncode == 0, (out, err)
    r = json.loads(out)
    assert r["download_peak_streams"] >= 32 and r["upload_peak_streams"] >= 32, r
    assert peaks["children"] >= 32 and r["download_bytes"] > 0 and r["upload_bytes"] > 0, (peaks, r)
    assert complete_concurrent_samples > 0, ("no complete concurrent resource sample", peaks, inaccessible_samples)
    assert peaks["sockets"] > 0, peaks
    assert r["download_bytes"] + r["upload_bytes"] <= r["reserved_payload_bytes"] <= 256 * 1024**2, r
    assert all(not Path(f"/proc/{pid}").exists() for pid in seen), seen
finally:
    if p.poll() is None:
        p.kill()
        p.communicate()
    server.shutdown()
    server.server_close()
    thread.join()
assert not server.errors, server.errors
assert set(Path("/tmp").glob("cfspeed-v-*")) == before
print("Sustained 64-worker sampled aggregate peaks:", json.dumps(peaks, sort_keys=True))
print("Complete concurrent samples:", complete_concurrent_samples, "raced/inaccessible samples:", inaccessible_samples)
