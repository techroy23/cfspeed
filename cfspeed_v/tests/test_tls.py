"""Offline TLS trust and hostname verification tests; no external traffic."""
import importlib.util
import json
import os
from pathlib import Path
import ssl
import subprocess
import sys
import tempfile
import threading

spec = importlib.util.spec_from_file_location("fixture", Path(__file__).resolve().parents[2] / "tests/conformance/cli_test.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)

with tempfile.TemporaryDirectory() as tmp:
    cert, key = Path(tmp) / "cert.pem", Path(tmp) / "key.pem"
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                    "-days", "1", "-subj", "/CN=localhost",
                    "-addext", "subjectAltName=DNS:localhost",
                    "-keyout", str(key), "-out", str(cert)],
                   check=True, capture_output=True)
    server = fixture.StrictFixtureServer(("127.0.0.1", 0), fixture.Fixture)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(cert, key)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        env = os.environ.copy()
        for name in ("CURL_CA_BUNDLE", "SSL_CERT_FILE", "SSL_CERT_DIR"):
            env.pop(name, None)
        trusted = dict(env, CURL_CA_BUNDLE=str(cert))
        def run(host, environment):
            return subprocess.run(
                [sys.argv[1], "--base-url", f"https://{host}:{server.server_port}",
                 "--ipv4", "--parallel", "1", "--duration", "2",
                 "--latency-samples", "1", "--http-timeout", "2",
                 "--download-size", "64KiB", "--upload-size", "64KiB",
                 "--data-cap", "128KiB", "--json"],
                env=environment, capture_output=True, text=True, timeout=15)

        # Valid hostname but unknown CA, then trusted CA but incorrect hostname.
        for host, environment in (("localhost", env), ("127.0.0.1", trusted)):
            p = run(host, environment)
            assert p.returncode == 1 and not p.stdout.strip(), p
            assert "E_TRANSPORT" in p.stderr, p.stderr
            assert server.requests == 0, server.requests

        # Positive control: prove the CA and fixture work when the name matches.
        p = run("localhost", trusted)
        assert p.returncode == 0, p.stderr
        result = json.loads(p.stdout)
        assert result["download_bytes"] == result["upload_bytes"] == 65536, result
        assert server.requests >= 4, server.requests
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
    assert not server.errors, server.errors

print("TLS untrusted certificate and hostname rejection, and trusted HTTPS success passed")
