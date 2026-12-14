"""Audit resolved Ubuntu source package revisions using Canonical's data in OSV."""
import concurrent.futures
import datetime
import json
from pathlib import Path
import sys
import time
import urllib.request

inventory = Path(sys.argv[1])
data = json.loads(inventory.read_text())
report = inventory.with_name("ubuntu-osv-review.json")
ecosystem = "Ubuntu:24.04:LTS"
url = "https://api.osv.dev/v1/query"

def query(package, version):
    payload = {"package": {"name": package, "ecosystem": ecosystem}, "version": version}
    findings = []
    for _ in range(20):
        body = json.dumps(payload).encode()
        req = urllib.request.Request(url, data=body, headers={"Content-Type": "application/json"})
        for attempt in range(3):
            try:
                with urllib.request.urlopen(req, timeout=30) as response:
                    result = json.load(response)
                break
            except (OSError, ValueError):
                if attempt == 2:
                    raise
                time.sleep(attempt + 1)
        findings.extend(v for v in result.get("vulns", []) if not v.get("withdrawn"))
        token = result.get("next_page_token")
        if not token:
            return findings
        payload["page_token"] = token
    raise RuntimeError("OSV pagination exceeded safety limit")

def review(item):
    package, version = item
    findings = []
    for vuln in query(package, version):
        priority = next((s["score"].lower() for s in vuln.get("severity", [])
                         if s.get("type") == "Ubuntu"), None)
        findings.append({"id": vuln["id"], "ubuntu_priority": priority,
                         "upstream": vuln.get("upstream", []),
                         "references": vuln.get("references", [])})
    return {"source_package": package, "version": version, "findings": findings}

result = {"source": url, "ecosystem": ecosystem,
          "created": datetime.datetime.now(datetime.timezone.utc).isoformat(),
          "results": [], "status": "incomplete",
          "limitations": "Ubuntu source-package version matching; no reachability analysis, V compiler or Python test dependency clearance"}
try:
    if "VERSION_ID=\"24.04\"" not in data["os_release"]:
        raise RuntimeError("Unexpected OS release")
    if any(p[0].startswith("unresolved:") for p in data["resolved_libraries"].values()):
        raise RuntimeError("Unresolved runtime package ownership")
    packages = sorted(set(tuple(p) for p in data["source_packages"].values()))
    if not packages:
        raise RuntimeError("Empty package inventory")
    # Known affected earlier revision: detect missing Ubuntu ecosystem data.
    control = query("curl", "8.5.0-2ubuntu10.15")
    if not any(v["id"] == "USN-8932-1" or v["id"] == "UBUNTU-CVE-2026-92392" for v in control):
        raise RuntimeError("Ubuntu advisory feed positive control not found")
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        result["results"] = list(pool.map(review, packages))
    blocking = []
    unknown = []
    for package in result["results"]:
        for finding in package["findings"]:
            entry = {"package": package["source_package"], "version": package["version"], **finding}
            if finding["ubuntu_priority"] in ("high", "critical"):
                blocking.append(entry)
            elif finding["ubuntu_priority"] is None:
                unknown.append(entry)
    result.update(status="review-required" if blocking or unknown else "scanned",
                  high_critical=blocking, unclassified=unknown)
finally:
    report.write_text(json.dumps(result, indent=2) + "\n")
print("Ubuntu OSV review:", json.dumps({"status": result["status"], "packages": len(result["results"]),
      "high_critical": result.get("high_critical", []), "unclassified": result.get("unclassified", [])}))
if result["status"] != "scanned":
    raise SystemExit("Unresolved Ubuntu OSV findings require review; see evidence artifact")
