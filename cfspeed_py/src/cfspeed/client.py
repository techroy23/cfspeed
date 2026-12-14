"""Core cfspeed client — HTTP speed test against Cloudflare's endpoints.

Zero core dependencies. Explicit HTTP proxies only; unsupported transports fail closed.
"""

from __future__ import annotations

import base64
import concurrent.futures
import contextlib
import dataclasses
import io
import http.client
import json
import logging
import math
import os
import random
import re
import signal
import ssl
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

__all__ = ["Client", "Options", "Result", "parse_size", "CfspeedError"]

logger = logging.getLogger("cfspeed")

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

DEFAULT_BASE_URL = "https://speed.cloudflare.com"
USER_AGENT = "cfspeed/1.0"
MIB = 1_048_576
Mbit = 1_000_000
DEFAULT_PAYLOAD = 10 * MIB  # 10 MiB per stream
DEFAULT_PARALLEL = 4
DEFAULT_MEASURE_SECS = 10.0
DEFAULT_LATENCY_SAMPLES = 20
DEFAULT_HTTP_TIMEOUT = 30.0
MAX_PARALLEL = 64

# ---------------------------------------------------------------------------
# Exceptions
# ---------------------------------------------------------------------------


class CfspeedError(Exception):
    """Raised when a speed-test operation fails."""

    def __init__(self, message: str, code: str = "E_TRANSPORT", phase: str = "run"):
        super().__init__(message)
        self.code = code
        self.phase = phase


class ProxyError(CfspeedError):
    """Raised when proxy configuration is invalid."""


# ---------------------------------------------------------------------------
# parse_size
# ---------------------------------------------------------------------------

_SIZE_RE = re.compile(
    r"^\s*(\d+)\s*(KB|KiB|MB|MiB|GB|GiB|B)\s*$", re.IGNORECASE
)

_SIZE_MAP: dict[str, int] = {
    "B": 1,
    "KB": 1_000,
    "KIB": 1_024,
    "MB": 1_000_000,
    "MIB": 1_048_576,
    "GB": 1_000_000_000,
    "GIB": 1_073_741_824,
}


def parse_size(size_str: str) -> int:
    """Parse a human-readable size string into bytes.

    Examples:
        >>> parse_size("10MB")
        10000000
        >>> parse_size("1GiB")
        1073741824
        >>> parse_size("500KB")
        500000
    """
    stripped = size_str.strip()
    if len(stripped) < 2:
        raise ValueError(
            f"invalid size: {size_str!r} (use e.g. 10MB, 1GB, 500MiB)"
        )
    m = _SIZE_RE.match(stripped)
    if not m:
        raise ValueError(f"invalid size string: {size_str!r}")
    val = int(m.group(1))
    unit = m.group(2).upper()
    return val * _SIZE_MAP[unit]


# ---------------------------------------------------------------------------
# Options
# ---------------------------------------------------------------------------


@dataclasses.dataclass(frozen=False)
class Options:
    """Configuration for a :class:`Client`.

    Parameters
    ----------
    parallel_streams : int
        Number of simultaneous download/upload streams (clamped 1–64).
    measure_duration_secs : float
        Per-phase measurement duration in seconds.
    latency_sample_count : int
        Number of HEAD probes for idle latency measurement.
    download_payload_bytes : int
        Bytes to request per download stream per iteration.
    upload_payload_bytes : int
        Bytes to upload per stream per iteration.
    http_timeout_secs : float
        Per-request HTTP timeout.
    insecure : bool
        If True, skip TLS certificate verification.
    base_url : str
        Base URL of the Cloudflare speed-test endpoint.
    proxy_url : str | None
        HTTP proxy URL (e.g. ``http://127.0.0.1:3128``). None means direct.
        SOCKS5 and HTTPS-to-proxy transports are rejected until implemented and tested.
    """

    parallel_streams: int = DEFAULT_PARALLEL
    measure_duration_secs: float = DEFAULT_MEASURE_SECS
    latency_sample_count: int = DEFAULT_LATENCY_SAMPLES
    download_payload_bytes: int = DEFAULT_PAYLOAD
    upload_payload_bytes: int = DEFAULT_PAYLOAD
    http_timeout_secs: float = DEFAULT_HTTP_TIMEOUT
    insecure: bool = False
    base_url: str = DEFAULT_BASE_URL
    proxy_url: str | None = None

    def __post_init__(self) -> None:
        # Clamp parallel streams.
        if self.parallel_streams < 1:
            self.parallel_streams = 1
        elif self.parallel_streams > MAX_PARALLEL:
            self.parallel_streams = MAX_PARALLEL

    @property
    def parallel_count(self) -> int:
        """Effective parallel stream count (already clamped)."""
        return self.parallel_streams

    @property
    def upload_payload(self) -> int:
        """Upload payload per stream, at least 1 byte."""
        return max(self.upload_payload_bytes, 1)

    @property
    def download_payload(self) -> int:
        """Download payload per stream, at least 1 byte."""
        return max(self.download_payload_bytes, 1)


# ---------------------------------------------------------------------------
# Result
# ---------------------------------------------------------------------------


@dataclasses.dataclass
class Result:
    """Result of a completed speed test."""

    download_mbps: float = 0.0
    upload_mbps: float = 0.0
    latency_ms: float = 0.0
    jitter_ms: float = 0.0
    loaded_latency_ms: float = 0.0
    upload_loaded_latency_ms: float = 0.0
    colo: str = ""
    server: str = ""
    timestamp: str = ""
    download_bytes: int = 0
    upload_bytes: int = 0
    parallel_streams: int = 0
    failed_streams: int = 0
    _error: str | None = None

    def validate(self) -> None:
        import math
        metrics = (self.download_mbps, self.upload_mbps, self.latency_ms, self.jitter_ms,
                   self.loaded_latency_ms, self.upload_loaded_latency_ms)
        if (any(not math.isfinite(v) or v < 0 for v in metrics)
                or self.download_bytes <= 0 or self.upload_bytes <= 0
                or not 1 <= self.parallel_streams <= 64
                or not 0 <= self.failed_streams <= 2*self.parallel_streams
                or not self.timestamp):
            raise CfspeedError("invalid result", "E_INVALID_RESULT", "output")

    def json(self) -> str:
        """Return a JSON string of this result."""
        return json.dumps(
            {
                "download_mbps": round(self.download_mbps, 2),
                "upload_mbps": round(self.upload_mbps, 2),
                "latency_ms": round(self.latency_ms, 3),
                "jitter_ms": round(self.jitter_ms, 3),
                "loaded_latency_ms": round(self.loaded_latency_ms, 3),
                "upload_loaded_latency_ms": round(self.upload_loaded_latency_ms, 3),
                "colo": self.colo,
                "server": self.server,
                "timestamp": self.timestamp,
                "download_bytes": self.download_bytes,
                "upload_bytes": self.upload_bytes,
                "parallel_streams": self.parallel_streams,
                "failed_streams": self.failed_streams,
            },
            indent=2,
            allow_nan=False,
        )

    def _fmt_mbps(self, val: float) -> str:
        if val >= 10_000:
            return f"{val:,.0f}"
        if val >= 1_000:
            return f"{val:,.1f}"
        return f"{val:,.2f}"

    def _fmt_latency(self, val: float) -> str:
        if val < 1.0:
            return f"{val * 1000:.2f} µs"
        return f"{val:.2f} ms"

    def __str__(self) -> str:
        # Convert Mbps → bits, then to decimal bytes for human-readable data.
        # Use same decimal unit as Go version for consistency.
        def _fmt_bytes(n: int) -> str:
            val: float = float(n)
            for unit in ("B", "KB", "MB", "GB", "TB"):
                if abs(val) < 1000:
                    return f"{val:.1f} {unit}" if unit != "B" else f"{n} {unit}"
                val /= 1000
            return f"{val:.1f} PB"

        down_str = _fmt_bytes(self.download_bytes)
        up_str = _fmt_bytes(self.upload_bytes)

        lines = [
            "╔══════════════════════════════════╗",
            "║  Cloudflare Speed Test Result     ║",
            "╠══════════════════════════════════╣",
            f"║  Download:    {self._fmt_mbps(self.download_mbps):>12} Mbps      ║",
            f"║  Upload:      {self._fmt_mbps(self.upload_mbps):>12} Mbps      ║",
            f"║  Latency:         {self.latency_ms:<8.2f} ms        ║",
            f"║  Jitter:          {self.jitter_ms:<8.2f} ms        ║",
            f"║  Loaded Lat:  {self.loaded_latency_ms:<6.2f} / {self.upload_loaded_latency_ms:<6.2f}         ║",
        ]

        if self.colo:
            lines.append(f"║  Server:      {self.colo:<18} ║")
            lines.append(f"║  Colo:        {self.colo:<18} ║")

        data_label = f"{down_str} / {up_str}"
        if self.failed_streams > 0:
            data_label += f" ({self.failed_streams} failed)"
        lines.append(f"║  Data:        {data_label:<22} ║")
        lines.append("╚══════════════════════════════════╝")
        return "\n".join(lines)


# ---------------------------------------------------------------------------
# Proxy helpers
# ---------------------------------------------------------------------------


def _proxy_validation(proxy_url: str | None) -> str | None:
    if proxy_url is None:
        return None
    try:
        u = urllib.parse.urlsplit(proxy_url)
        if not u.scheme:
            return "proxy URL missing scheme"
        if u.scheme != "http":
            return "unsupported proxy scheme (only HTTP proxy transport is supported)"
        if not u.hostname or u.port == 0 or u.query or u.fragment or u.path not in ("", "/") or any(c.isspace() or ord(c) < 32 for c in proxy_url):
            return "invalid proxy URL"
        if u.username is not None and u.password is None:
            return "proxy credentials require a username and password"
    except (ValueError, TypeError):
        return "invalid proxy URL"
    return None


class _ExplicitProxyHandler(urllib.request.ProxyHandler):
    """An explicit proxy must not be bypassed by NO_PROXY or OS settings."""
    def proxy_open(self, req, proxy, type):
        u = urllib.parse.urlsplit(proxy)
        if u.username is not None:
            user = urllib.parse.unquote(u.username)
            password = urllib.parse.unquote(u.password or "")
            token = base64.b64encode(f"{user}:{password}".encode()).decode("ascii")
            req.add_unredirected_header("Proxy-Authorization", "Basic " + token)
        host = u.netloc.rsplit("@", 1)[-1]
        req.set_proxy(host, "http")
        return None


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _build_proxy_handler(proxy_url: str | None) -> urllib.request.ProxyHandler:
    error = _proxy_validation(proxy_url)
    if error:
        raise ProxyError(error)
    if proxy_url is None:
        return urllib.request.ProxyHandler({})
    return _ExplicitProxyHandler({"http": proxy_url, "https": proxy_url})


# ---------------------------------------------------------------------------
# HTTP utilities
# ---------------------------------------------------------------------------


def _make_opener(opts: Options) -> urllib.request.OpenerDirector:
    """Build a :class:`urllib.request.OpenerDirector` respecting *opts*."""
    handlers: list[urllib.request.BaseHandler] = [_NoRedirect()]

    # Proxy
    proxy_handler = _build_proxy_handler(opts.proxy_url)
    if proxy_handler is not None:
        handlers.append(proxy_handler)

    # TLS
    if opts.insecure:
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        handlers.append(urllib.request.HTTPSHandler(context=ctx))

    if not handlers:
        return urllib.request.build_opener()
    return urllib.request.build_opener(*handlers)


def _request(
    opts: Options,
    method: str,
    path: str,
    body: bytes | None = None,
    *,
    collect: bool = False,
    limit: float | None = None,
) -> tuple[int, bytes | int, dict[str, str]]:
    """Stream successful response bytes; retain only bounded discovery data."""
    timeout = min(opts.http_timeout_secs, limit) if limit is not None else opts.http_timeout_secs
    if timeout <= 0:
        raise CfspeedError("request deadline")
    deadline = time.perf_counter() + timeout
    url = opts.base_url.rstrip("/") + "/" + path.lstrip("/")
    req = urllib.request.Request(url, data=body, method=method,
        headers={"User-Agent": USER_AGENT, "Accept-Encoding": "identity"})
    opener = _make_opener(opts)
    try:
        with opener.open(req, timeout=timeout) as resp:
            if not 200 <= resp.status < 300:
                raise CfspeedError("HTTP request failed")
            chunks = []
            count = 0
            cap = 65536 if collect or method != "GET" else opts.download_payload
            while True:
                if time.perf_counter() >= deadline:
                    raise CfspeedError("request deadline")
                chunk = resp.read1(65536)
                if not chunk:
                    break
                count += len(chunk)
                if count > cap:
                    raise CfspeedError("response exceeds limit", "E_RESPONSE_LIMIT")
                if collect:
                    chunks.append(chunk)
            expected = resp.headers.get('Content-Length')
            if method != 'HEAD' and expected is not None and not resp.headers.get('Transfer-Encoding') and count != int(expected):
                raise CfspeedError('incomplete HTTP response', 'E_RESPONSE_INVALID')
            return resp.status, b"".join(chunks) if collect else count, dict(resp.headers)
    except urllib.error.HTTPError as exc:
        exc.close()
        raise CfspeedError("HTTP status %d" % exc.code) from None
    except (OSError, ValueError, http.client.HTTPException):
        raise CfspeedError("HTTP request failed") from None


def _head(opts: Options, path: str, limit: float | None = None) -> float:
    """Perform a HEAD request and return round-trip time in seconds."""
    t0 = time.perf_counter()
    _request(opts, "HEAD", path, limit=limit)
    return time.perf_counter() - t0


# ---------------------------------------------------------------------------
# Loaded-latency helpers
# ---------------------------------------------------------------------------


def _loaded_latency_loop(opts, cancel, results, lock, deadline):
    while not cancel.wait(0.5):
        remaining = deadline - time.perf_counter()
        if remaining <= 0:
            break
        try:
            elapsed = _head(opts, "/__down?bytes=0", remaining)
            with lock:
                results.append(elapsed * 1000)
        except CfspeedError:
            pass


# ---------------------------------------------------------------------------
# Client
# ---------------------------------------------------------------------------


class Client:
    """Cloudflare speed-test client.

    Parameters
    ----------
    **kwargs
        Any field from :class:`Options` can be passed as a keyword argument
        (e.g. ``parallel_streams=8``, ``insecure=True``).
    """

    def __init__(self, **kwargs: Any) -> None:
        self._opts = Options(**kwargs)
        self._proxy_error: str | None = None
        self._validate_proxy()
        self._cancel = threading.Event()

    # -- proxy ----------------------------------------------------------------

    def _validate_proxy(self) -> None:
        self._proxy_error = _proxy_validation(self._opts.proxy_url)

    def _validate(self, timeout: float | None = None) -> None:
        if self._proxy_error:
            raise ProxyError(self._proxy_error)
        o = self._opts
        try:
            u = urllib.parse.urlsplit(o.base_url)
            _ = u.port
            valid = (u.scheme in ("http", "https") and u.hostname and u.username is None
                     and not u.query and not u.fragment and not any(c.isspace() or ord(c) < 32 or ord(c) == 127 for c in o.base_url))
            if not valid:
                raise ValueError()
            if not (isinstance(o.parallel_streams, int) and isinstance(o.latency_sample_count, int)
                    and 1 <= o.latency_sample_count <= 10000
                    and isinstance(o.download_payload_bytes, int) and 1 <= o.download_payload_bytes <= 2147483647
                    and isinstance(o.upload_payload_bytes, int) and 1 <= o.upload_payload_bytes <= 256*MIB
                    and 0 < o.measure_duration_secs <= 86400 and 0 < o.http_timeout_secs <= 86400
                    and (timeout is None or 0 < timeout <= 86400)):
                raise ValueError()
        except (ValueError, TypeError, OverflowError):
            raise CfspeedError("invalid measurement options (upload limit 256 MiB)", "E_INVALID_CONFIG", "config") from None
        if self._cancel.is_set():
            raise CfspeedError("test cancelled", "E_CANCELLED")

    @property
    def proxy_error(self) -> str | None:
        """Return a description of the proxy configuration error, or ``None``."""
        return self._proxy_error

    # -- cancellation ---------------------------------------------------------

    def cancel(self) -> None:
        """Signal cancellation to all in-flight operations."""
        self._cancel.set()

    @property
    def is_cancelled(self) -> bool:
        """Return True if cancellation was requested."""
        return self._cancel.is_set()

    # -- discovery ------------------------------------------------------------

    def _discover(self) -> tuple[str, str]:
        """Query /cdn-cgi/trace and return ``(colo, server)``."""
        try:
            _, body, _ = _request(self._opts, "GET", "/cdn-cgi/trace", collect=True)
            text = body.decode("utf-8", errors="replace")
            colo = ""
            server = "unknown"
            for line in text.split("\n"):
                if "=" in line:
                    k, v = line.split("=", 1)
                    v = v.strip()
                    if re.fullmatch(r"[A-Za-z0-9_.-]{1,64}", v) is None:
                        continue
                    if k == "colo":
                        colo = v
                    elif k == "loc":
                        server = v
            return colo, server
        except Exception:
            return "unknown", "unknown"

    # -- latency --------------------------------------------------------------

    def run_latency(self, timeout: float | None = None) -> tuple[float, float]:
        """Measure idle latency and jitter via HEAD probes.

        Returns
        -------
        tuple[float, float]
            ``(median_latency_ms, jitter_ms)`` — jitter is median absolute deviation.
        """
        self._validate(timeout)
        samples: list[float] = []
        n = self._opts.latency_sample_count

        deadline = (time.perf_counter() + timeout) if timeout else float("inf")

        for _ in range(n):
            if self._cancel.is_set() or time.perf_counter() >= deadline:
                break
            try:
                rtt = _head(self._opts, "/__down?bytes=0", deadline-time.perf_counter())
                samples.append(rtt * 1000)  # ms
            except Exception:
                pass

        if self._cancel.is_set():
            raise CfspeedError("test cancelled", "E_CANCELLED")
        if not samples:
            raise CfspeedError("all latency probes failed", "E_TRANSPORT", "latency")

        median = _median(samples)
        mad = _mad(samples, median)
        return median, mad

    # -- download -------------------------------------------------------------

    def _phase(self, upload: bool, timeout: float | None) -> tuple[float, float, int, int]:
        self._validate(timeout)
        payload = os.urandom(self._opts.upload_payload) if upload else None
        start = time.perf_counter()
        duration = self._opts.measure_duration_secs
        deadline = start + (min(duration, timeout) if timeout is not None else duration)
        loaded_latencies: list[float] = []
        loaded_lock = threading.Lock()
        loaded_done = threading.Event()
        bg = threading.Thread(target=_loaded_latency_loop,
            args=(self._opts, loaded_done, loaded_latencies, loaded_lock, deadline))
        bg.start()

        phase = 'upload' if upload else 'download'
        def worker() -> tuple[int, int, str | None]:
            total = 0
            while not self._cancel.is_set():
                remaining = deadline-time.perf_counter()
                if remaining <= 0.002:
                    break
                nonce = os.urandom(12).hex()
                try:
                    if upload:
                        _request(self._opts, "POST", "/__up?nocache="+nonce, body=payload, limit=remaining)
                        total += len(payload)
                    else:
                        _, count, _ = _request(self._opts, "GET",
                            f"/__down?bytes={self._opts.download_payload}&nocache={nonce}", limit=remaining)
                        total += count
                except CfspeedError as e:
                    failed = int(not self._cancel.is_set() and deadline-time.perf_counter()>0.002)
                    return total, failed, e.code if failed else None
            return total, 0, None

        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=self._opts.parallel_count) as pool:
                futures = [pool.submit(worker) for _ in range(self._opts.parallel_count)]
                results = [f.result() for f in futures]
            elapsed = time.perf_counter()-start
        finally:
            loaded_done.set()
            bg.join()
        if self._cancel.is_set():
            raise CfspeedError("test cancelled", "E_CANCELLED")
        total = sum(r[0] for r in results)
        if not total:
            code = next((r[2] for r in results if r[2]), "E_TRANSPORT")
            raise CfspeedError("zero successful transfer bytes", code, phase)
        if not __import__("math").isfinite(elapsed) or elapsed <= 0:
            raise CfspeedError("invalid elapsed time", "E_INVALID_RESULT", phase)
        return total*8/elapsed/Mbit, _median(loaded_latencies), total, sum(r[1] for r in results)

    def run_download(self, timeout: float | None = None) -> tuple[float, float, int, int]:
        """Run a download phase; return Mbps, loaded latency, bytes and failed workers."""
        return self._phase(False, timeout)

    def run_upload(self, timeout: float | None = None) -> tuple[float, float, int, int]:
        """Run an upload phase; return Mbps, loaded latency, bytes and failed workers."""
        return self._phase(True, timeout)

    # -- full run -------------------------------------------------------------

    def run(self, timeout: float | None = None) -> Result:
        """Run the full speed test (latency → discovery → download → upload).

        Parameters
        ----------
        timeout : float, optional
            Overall timeout in seconds.  Passed through to each phase.

        Returns
        -------
        Result
        """
        res = Result()

        # 1. Latency
        lat_ms, jit_ms = self.run_latency(timeout=timeout)
        res.latency_ms = lat_ms
        res.jitter_ms = jit_ms

        # 2. Discovery
        self._validate(timeout)
        res.colo, res.server = self._discover()

        # 3. Download
        down_mbps, down_loaded, down_bytes, down_fails = self.run_download(
            timeout=timeout,
        )
        res.download_mbps = down_mbps
        res.loaded_latency_ms = down_loaded
        res.download_bytes = down_bytes
        res.failed_streams += down_fails

        # 4. Upload
        up_mbps, up_loaded, up_bytes, up_fails = self.run_upload(timeout=timeout)
        res.upload_mbps = up_mbps
        res.upload_loaded_latency_ms = up_loaded
        res.upload_bytes = up_bytes
        res.failed_streams += up_fails

        res.parallel_streams = self._opts.parallel_count
        res.timestamp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        res.validate()
        return res


# ---------------------------------------------------------------------------
# Statistics helpers
# ---------------------------------------------------------------------------


def _median(samples: list[float]) -> float:
    """Return the median of *samples*."""
    if not samples:
        return 0.0
    sorted_vals = sorted(samples)
    n = len(sorted_vals)
    if n % 2 == 1:
        return sorted_vals[n // 2]
    return (sorted_vals[n // 2 - 1] + sorted_vals[n // 2]) / 2


def _mad(samples: list[float], median: float) -> float:
    """Median absolute deviation (MAD) around *median*."""
    return _median([abs(s - median) for s in samples])
