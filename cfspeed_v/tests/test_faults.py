"""Deterministic Linux syscall fault injection; requires a separately compiled test shim."""
import os
from pathlib import Path
import subprocess
import sys
import time

binary, shim = map(lambda p: str(Path(p).resolve()), sys.argv[1:3])
before = set(Path("/tmp").glob("cfspeed-v-*"))
args = [binary, "--base-url", "http://127.0.0.1:1", "--parallel", "1",
        "--duration", "0.5", "--http-timeout", "0.2", "--latency-samples", "1",
        "--upload-size", "64KiB", "--download-size", "64KiB", "--json"]

def run(argv, env, code, phase):
    start = time.monotonic()
    p = subprocess.run(argv, env=env, capture_output=True, text=True, timeout=8)
    assert p.returncode == 1 and not p.stdout.strip(), (p.returncode, p.stdout, p.stderr)
    assert code in p.stderr and phase in p.stderr, p.stderr
    assert len(p.stderr) < 1024, p.stderr
    assert time.monotonic() - start < 5, (phase, p.stderr)
    assert set(Path("/tmp").glob("cfspeed-v-*")) == before

for mode in ("enospc", "spawn"):
    env = dict(os.environ, LD_PRELOAD=shim, CFSPEED_TEST_FAULT=mode)
    run(args, env, "E_RESOURCE", "phase=setup")
run(["prlimit", "--nofile=16:16", "--", *args], os.environ.copy(), "E_RESOURCE", "phase=setup")
env = dict(os.environ, LD_PRELOAD=shim, CFSPEED_TEST_FAULT="dns")
run(args + ["--base-url", "http://cfspeed-test.invalid"], env, "E_TRANSPORT", "phase=latency")
print("Injected ENOSPC, spawn EAGAIN, descriptor limit and stuck DNS failure regressions passed")
