"""Offline TLS rejection tests; no external traffic."""
import subprocess, sys, tempfile, ssl, threading, importlib.util
from pathlib import Path
spec = importlib.util.spec_from_file_location("fixture", Path(__file__).resolve().parents[1] / "tests/conformance/cli_test.py")
fixture = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fixture)
with tempfile.TemporaryDirectory() as tmp:
    cert, key = Path(tmp)/"cert.pem", Path(tmp)/"key.pem"
    subprocess.run(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-days","1","-subj","/CN=localhost","-addext","subjectAltName=DNS:localhost","-keyout",str(key),"-out",str(cert)],check=True,capture_output=True)
    server = fixture.StrictFixtureServer(("127.0.0.1",0),fixture.Fixture)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert,key)
    server.socket = context.wrap_socket(server.socket,server_side=True)
    thread = threading.Thread(target=server.serve_forever,daemon=True)
    thread.start()
    try:
        import os
        for trusted in (False, True):
            env = os.environ.copy()
            if trusted:
                env["CURL_CA_BUNDLE"] = str(cert)
            p = subprocess.run([sys.argv[1],"--base-url",f"https://127.0.0.1:{server.server_port}","--latency-samples","1","--http-timeout","2","--upload-size","64KiB","--json"],env=env,capture_output=True,text=True,timeout=10)
            assert p.returncode == 1 and not p.stdout.strip(),p
            assert "E_TRANSPORT" in p.stderr,p.stderr
        assert server.requests == 0,server.requests
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
print("TLS untrusted certificate and hostname rejection passed")
