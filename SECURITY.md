# Security policy

Report suspected vulnerabilities privately through the repository owner's private vulnerability reporting channel (GitHub Security tab, if enabled). Do not post proxy credentials, private endpoints, access tokens, or exploit details in public issues. Provide the affected version/commit, port, runtime, impact and a minimal local reproduction without third-party traffic.

All 30 ports are undergoing release-readiness review; passing smoke tests is not a security certification. Use supported and fully patched runtimes, OS packages and TLS libraries. Never rely on unverified proxy routing for privacy. See [release-readiness audit](SECURITY_AUDIT.md) for the current security gate.

Only use authorized endpoints and networks. For embedding in a service, enforce a trusted endpoint allowlist, egress controls, caller authorization and resource limits.
