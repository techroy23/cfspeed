# Bash (experimental)

**Release status: Pending — stable verification not yet complete.** See the [language queue](../LANGUAGE_QUEUE.md) and [readiness checklist](RELEASE_READINESS.md).
Linux, Bash 4+, curl, jq, GNU coreutils and awk. Run:
    bash cfspeed_sh/cfspeed.sh --duration 5 --json
Independent CLI (not a wrapper for another cfspeed port). Uses curl subprocesses, concurrent workers and a temporary random upload file. HTTP(S) and SOCKS5 proxy configuration is supported by curl; proxy integration and interruption cleanup are not yet tested. The wall clock is used for phase timing; clock adjustments and per-request process overhead affect accuracy. Counts complete successful transfers only. No shell SDK or package publication.
