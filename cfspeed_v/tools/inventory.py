"""Generate a scoped SPDX 2.3 inventory from resolved Linux build/runtime dependencies."""
import hashlib
import json
import pathlib
import re
import subprocess
import sys
import datetime

binary, destination = map(pathlib.Path, sys.argv[1:3])
destination.mkdir(parents=True, exist_ok=True)
def command(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT).strip()

tools = {name: command(*args) for name, args in {
    "v": ("v", "version"), "curl": ("/usr/bin/curl", "--version"),
    "coreutils": ("/usr/bin/dd", "--version"), "cc": ("cc", "--version"),
    "openssl": ("openssl", "version"), "go": ("go", "version"),
    "python": ("python", "--version")}.items()}
executables = [binary, pathlib.Path("/usr/bin/curl"), pathlib.Path("/usr/bin/dd"), pathlib.Path("/usr/bin/mktemp")]
dependencies = set()
for executable in executables:
    for line in command("ldd", str(executable.resolve())).splitlines():
        match = re.search(r"(/[^\s]+)", line)
        if match:
            dependencies.add(match.group(1))
        if "not found" in line:
            raise RuntimeError(line)
owners = {}
for path in sorted(dependencies | {str(p) for p in executables[1:]}):
    candidates = [path, str(pathlib.Path(path).resolve())]
    if path.startswith("/lib/"):
        candidates.append("/usr" + path)
    if path.startswith("/usr/lib/"):
        candidates.append(path[4:])
    for candidate in dict.fromkeys(candidates):
        try:
            owner = command("dpkg-query", "-S", candidate).splitlines()[0].split(": ", 1)[0]
            version = command("dpkg-query", "-W", "-f=${Version}", owner)
            owners[path] = (owner, version)
            break
        except subprocess.CalledProcessError:
            continue
    else:
        owners[path] = ("unresolved:" + path, "NOASSERTION")
source_packages = {}
for name, version in sorted(set(owners.values())):
    if name.startswith('unresolved:'):
        continue
    source, source_version = command('dpkg-query', '-W', '-f=${source:Package}\t${source:Version}', name).split('\t')
    source_packages[name] = [source, source_version]
digest = hashlib.sha256(binary.read_bytes()).hexdigest()
packages = [{"name": "cfspeed-v", "SPDXID": "SPDXRef-App", "downloadLocation": "NOASSERTION", "filesAnalyzed": False,
             "licenseConcluded": "NOASSERTION", "licenseDeclared": "NOASSERTION", "copyrightText": "NOASSERTION",
             "checksums": [{"algorithm": "SHA256", "checksumValue": digest}]}]
relationships = [{"spdxElementId": "SPDXRef-DOCUMENT", "relationshipType": "DESCRIBES", "relatedSpdxElement": "SPDXRef-App"}]
for i, (name, version) in enumerate(sorted(set(owners.values()))):
    sid = f"SPDXRef-Dependency-{i}"
    packages.append({"name": name, "versionInfo": version, "SPDXID": sid, "downloadLocation": "NOASSERTION", "filesAnalyzed": False,
                     "licenseConcluded": "NOASSERTION", "licenseDeclared": "NOASSERTION", "copyrightText": "NOASSERTION"})
    relationships.append({"spdxElementId": "SPDXRef-App", "relationshipType": "DEPENDS_ON", "relatedSpdxElement": sid})
sbom = {"spdxVersion": "SPDX-2.3", "dataLicense": "CC0-1.0", "SPDXID": "SPDXRef-DOCUMENT",
        "name": "cfspeed-v-linux-runtime", "documentNamespace": f"https://github.com/techroy23/cfspeed/sbom/v/{digest}",
        "creationInfo": {"creators": ["Tool: cfspeed-v-inventory"], "created": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")},
        "packages": packages, "relationships": relationships}
(destination / "runtime.spdx.json").write_text(json.dumps(sbom, indent=2) + "\n")
(destination / "inventory.json").write_text(json.dumps({"tool_versions": tools, "resolved_libraries": owners, "source_packages": source_packages,
    "os_release": pathlib.Path("/etc/os-release").read_text(), "architecture": command("uname", "-m"),
    "apt_package_policy": command("apt-cache", "policy", *sorted({name for name, _ in owners.values() if not name.startswith("unresolved:")})),
    "limitations": "ldd and dpkg inventory only; not a vulnerability scan or complete build/CI SBOM"}, indent=2) + "\n")
(destination / "python-test-dependencies.txt").write_text(command("python", "-m", "pip", "freeze") + "\n")
print("Resolved runtime package inventory:", json.dumps(sorted(set(owners.values()))))
print("Runtime SPDX SBOM and compiler/test dependency inventory generated")
