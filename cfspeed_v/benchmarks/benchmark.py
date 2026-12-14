"""Offline controlled benchmark; reports observations, not release thresholds."""
import importlib.util
import json
import subprocess
import sys
import threading
from pathlib import Path
spec = importlib.util.spec_from_file_location("fixture", Path(__file__).resolve().parents[2] / "tests/conformance/cli_test.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)
server = fixture.StrictFixtureServer(("127.0.0.1", 0), fixture.Fixture)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
try:
    for workers in (1, 2, 4):
        p = subprocess.run([sys.argv[1], "--base-url", f"http://127.0.0.1:{server.server_port}", "--parallel", str(workers), "--duration", "2", "--latency-samples", "3", "--download-size", "64KiB", "--upload-size", "64KiB", "--json"], capture_output=True, text=True, timeout=20, check=True)
        r = json.loads(p.stdout)
        print(json.dumps({"workers": workers, **r}))
finally:
    server.shutdown()
    server.server_close()
    thread.join()
assert not server.errors, server.errors
