"""Explicit opt-in sequential Cloudflare benchmark; never invoked by CI."""
import argparse
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("binary", type=Path)
parser.add_argument("--reference", type=Path, required=True, help="another CLI supporting the same options, including --data-cap")
parser.add_argument("--allow-network", action="store_true", required=True)
parser.add_argument("--repetitions", type=int, choices=range(1, 4), default=1)
a = parser.parse_args()
for i in range(a.repetitions):
    for label, binary in (("v", a.binary), ("reference", a.reference)):
        p = subprocess.run([str(binary.resolve()), "--base-url", "https://speed.cloudflare.com",
            "--parallel", "4", "--duration", "5", "--http-timeout", "5", "--latency-samples", "3",
            "--download-size", "1MiB", "--upload-size", "1MiB", "--data-cap", "64MiB", "--json"],
            capture_output=True, text=True, timeout=45)
        if p.returncode != 0:
            raise SystemExit(f"{label} failed; no retry or uncapped fallback")
        result = json.loads(p.stdout)
        if result["download_bytes"] + result["upload_bytes"] > 64 * 1024**2:
            raise SystemExit(f"{label} exceeded advertised payload budget")
        print(json.dumps({"implementation": label, "iteration": i+1, "result": result}))
