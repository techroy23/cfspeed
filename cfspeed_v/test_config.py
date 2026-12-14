"""V-specific offline configuration regression tests."""
import subprocess
import sys

binary = sys.argv[1]
cases = [
    ["--ipv4", "--ipv6"],
    ["--source-ip", "not-an-ip"],
    ["--source-ip", "999.999.999.999"],
    ["--ipv4", "--source-ip", "::1"],
    ["--ipv6", "--source-ip", "127.0.0.1"],
    ["--http-version", "9"],
    ["--upload-size", "257MiB"],
    ["--duration", "NaN"],
    ["--proxy", "http://secret:password@127.0.0.1:9"],
]
for args in cases:
    result = subprocess.run([binary, *args, "--json"], capture_output=True, text=True, timeout=5)
    assert result.returncode != 0, (args, result)
    assert not result.stdout.strip(), (args, result.stdout)
    assert "cfspeed ERROR E_INVALID_CONFIG port=v" in result.stderr, (args, result.stderr)
    assert "secret" not in result.stderr and "password" not in result.stderr
print("V configuration regression tests passed")
