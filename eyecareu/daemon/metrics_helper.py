"""Optional privileged Unix-socket metrics helper daemon.

Runs with minimal read-only capabilities (never the Qt GUI itself) to supply:
* System-process Disk R/W via ``/proc/<pid>/io`` (all PIDs, incl. root services)
* Per-app Network RX/TX B/s via ``bcc``/eBPF when installed, falling back to
  ``ss -tinpH`` cumulative TCP byte deltas (zero extra packages required)
* Per-app DRM ``fdinfo`` GPU engine busy % & VRAM bytes across all PIDs

Protocol: newline-delimited JSON over ``/run/eyecareu-metrics.sock`` (mode 0660).
Send ``{"cmd": "snapshot"}\\n`` (or connect & close) to receive one snapshot.
"""

from __future__ import annotations

import argparse
import grp
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

DEFAULT_SOCKET_PATH = "/run/eyecareu-metrics.sock"

_LOOPBACK_ADDRS = ("127.", "::1", "[::1]", "::ffff:127.")
_SS_PID_RE = re.compile(r'pid=(\d+)')
_SS_RECV_RE = re.compile(r"\bbytes_received:(\d+)\b")
_SS_SENT_RE = re.compile(r"\bbytes_sent:(\d+)\b")
_SS_ACK_RE = re.compile(r"\bbytes_acked:(\d+)\b")

_FDINFO_ENGINE_RE = re.compile(r"^drm-engine-([a-zA-Z0-9_-]+):\s*(\d+)\s*ns")
_FDINFO_MEM_RE = re.compile(
    r"^drm-(?:memory|resident)-([a-zA-Z0-9_-]+):\s*(\d+)\s*(KiB|MiB|GiB|bytes|B)?"
)
_UNIT_MULT = {
    "b": 1,
    "bytes": 1,
    "": 1,
    "kib": 1024,
    "mib": 1024 * 1024,
    "gib": 1024 * 1024 * 1024,
}


def parse_fdinfo_gpu(pid_dir: Path) -> tuple[dict[str, float], float]:
    """Read DRM ``fdinfo`` GPU engine nanoseconds and VRAM bytes for one PID.

    Returns ``({engine_key: total_ns}, total_vram_bytes)``.  Deduplicates shared
    DRM client IDs via ``drm-client-id`` so duped fds are never double-counted.
    """
    fdinfo_dir = pid_dir / "fdinfo"
    fd_dir = pid_dir / "fd"
    try:
        entries = list(fdinfo_dir.iterdir())
    except OSError:
        return {}, 0.0

    engines: dict[str, float] = {}
    vram_bytes = 0.0
    seen_clients: set[tuple[str, str]] = set()

    for fpath in entries:
        try:
            target = os.readlink(fd_dir / fpath.name)
        except OSError:
            continue
        if not target.startswith("/dev/dri/"):
            continue
        try:
            text = fpath.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        if "drm-driver:" not in text and "drm-engine-" not in text:
            continue

        driver = ""
        client_id = ""
        local_engines: list[tuple[str, int]] = []
        local_vram = 0.0

        for line in text.splitlines():
            if line.startswith("drm-driver:"):
                driver = line.split(":", 1)[1].strip()
            elif line.startswith("drm-client-id:"):
                client_id = line.split(":", 1)[1].strip()
            else:
                em = _FDINFO_ENGINE_RE.match(line)
                if em:
                    local_engines.append((em.group(1), int(em.group(2))))
                    continue
                mm = _FDINFO_MEM_RE.match(line)
                if mm:
                    kind = mm.group(1).lower()
                    if kind in ("vram", "memory", "local"):
                        val = int(mm.group(2))
                        unit = (mm.group(3) or "").lower()
                        local_vram += val * _UNIT_MULT.get(unit, 1)

        if client_id:
            ckey = (driver, client_id)
            if ckey in seen_clients:
                continue
            seen_clients.add(ckey)

        for eng, ns in local_engines:
            key = f"{driver}:{eng}" if driver else eng
            engines[key] = engines.get(key, 0.0) + ns
        vram_bytes += local_vram

    return engines, vram_bytes


def parse_ss_tcp_bytes() -> dict[tuple[str, str, int], tuple[int, int]]:
    """Parse ``ss -tinpH`` and return non-loopback ``{(local, remote, pid): (rx, tx)}``."""
    ss = shutil.which("ss")
    if not ss:
        return {}
    try:
        proc = subprocess.run(
            [ss, "-tinpH"],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return {}
    if proc.returncode != 0 or not proc.stdout:
        return {}

    sockets: dict[tuple[str, str, int], tuple[int, int]] = {}
    lines = proc.stdout.splitlines()
    i = 0
    while i < len(lines):
        head = lines[i]
        i += 1
        if head.startswith((" ", "\t")):
            continue
        info = lines[i] if (i < len(lines) and lines[i].startswith((" ", "\t"))) else ""
        if info:
            i += 1

        parts = head.split()
        if len(parts) < 5:
            continue
        local_addr = parts[3]
        remote_addr = parts[4]
        if any(local_addr.startswith(p) for p in _LOOPBACK_ADDRS) and any(
            remote_addr.startswith(p) for p in _LOOPBACK_ADDRS
        ):
            continue

        pids = [int(m) for m in _SS_PID_RE.findall(head)]
        if not pids or not info:
            continue

        rx_m = _SS_RECV_RE.search(info)
        tx_m = _SS_SENT_RE.search(info) or _SS_ACK_RE.search(info)
        if not rx_m and not tx_m:
            continue
        rx_b = int(rx_m.group(1)) if rx_m else 0
        tx_b = int(tx_m.group(1)) if tx_m else 0

        # Attribute socket to its primary PID (avoid double-counting shared fds).
        sockets[(local_addr, remote_addr, pids[0])] = (rx_b, tx_b)

    return sockets


class _EbpfNetCollector:
    """Optional ``python3-bcc`` kernel tracepoint/kprobe TCP+UDP collector."""

    _BPF_PROGRAM = r"""
#include <uapi/linux/ptrace.h>
#include <linux/sched.h>
#include <net/sock.h>

BPF_HASH(rx_bytes, u32, u64);
BPF_HASH(tx_bytes, u32, u64);

static inline void add_val(void *map, u32 pid, u64 bytes) {
    u64 *cur = bpf_map_lookup_elem(map, &pid);
    if (cur) {
        __sync_fetch_and_add(cur, bytes);
    } else {
        bpf_map_update_elem(map, &pid, &bytes, BPF_ANY);
    }
}

int trace_tcp_send(struct pt_regs *ctx, struct sock *sk, struct msghdr *msg, size_t size) {
    u32 pid = bpf_get_current_pid_tgid() >> 32;
    if (pid > 0 && size > 0) add_val(&tx_bytes, pid, (u64)size);
    return 0;
}

int trace_tcp_recv(struct pt_regs *ctx, struct sock *sk, int copied) {
    u32 pid = bpf_get_current_pid_tgid() >> 32;
    if (pid > 0 && copied > 0) add_val(&rx_bytes, pid, (u64)copied);
    return 0;
}

int trace_udp_send(struct pt_regs *ctx, struct sock *sk, struct msghdr *msg, size_t len) {
    u32 pid = bpf_get_current_pid_tgid() >> 32;
    if (pid > 0 && len > 0) add_val(&tx_bytes, pid, (u64)len);
    return 0;
}
"""

    def __init__(self) -> None:
        from bcc import BPF  # type: ignore[import-not-found]

        self._bpf = BPF(text=self._BPF_PROGRAM)
        self._bpf.attach_kprobe(event="tcp_sendmsg", fn_name="trace_tcp_send")
        self._bpf.attach_kprobe(event="tcp_cleanup_rbuf", fn_name="trace_tcp_recv")
        self._bpf.attach_kprobe(event="udp_sendmsg", fn_name="trace_udp_send")
        self._last_rx: dict[int, int] = {}
        self._last_tx: dict[int, int] = {}

    def sample_rates(self, dt: float) -> dict[int, tuple[float, float]]:
        rx_map = self._bpf.get_table("rx_bytes")
        tx_map = self._bpf.get_table("tx_bytes")
        cur_rx = {int(k.value): int(v.value) for k, v in rx_map.items()}
        cur_tx = {int(k.value): int(v.value) for k, v in tx_map.items()}
        out: dict[int, tuple[float, float]] = {}
        if dt > 0.05:
            for pid in set(cur_rx) | set(cur_tx):
                dr = max(0, cur_rx.get(pid, 0) - self._last_rx.get(pid, 0))
                dx = max(0, cur_tx.get(pid, 0) - self._last_tx.get(pid, 0))
                if dr or dx:
                    out[pid] = (dr / dt, dx / dt)
        self._last_rx = cur_rx
        self._last_tx = cur_tx
        return out

    def close(self) -> None:
        try:
            self._bpf.cleanup()
        except Exception:
            pass


class PrivilegedMetricsCollector:
    """Collects system-wide per-PID IO, network, and DRM fdinfo GPU rates."""

    def __init__(self, net_backend: str = "auto") -> None:
        self._lock = threading.Lock()
        self._last_mono: float | None = None
        self._last_io: dict[int, tuple[int, int]] = {}
        self._last_fdinfo: dict[int, dict[str, float]] = {}
        self._last_ss: dict[tuple[str, str, int], tuple[int, int]] = {}
        self._ebpf: _EbpfNetCollector | None = None
        self.net_backend = "ss"

        if net_backend in ("auto", "ebpf"):
            try:
                self._ebpf = _EbpfNetCollector()
                self.net_backend = "ebpf"
            except Exception:
                self._ebpf = None
                self.net_backend = "ss"

    def _read_io(self, pid_dir: Path) -> tuple[int, int] | None:
        try:
            text = (pid_dir / "io").read_text(encoding="utf-8", errors="ignore")
        except OSError:
            return None
        r_val = 0
        w_val = 0
        for line in text.splitlines():
            if line.startswith("read_bytes:"):
                try:
                    r_val = int(line.split()[1])
                except (IndexError, ValueError):
                    pass
            elif line.startswith("write_bytes:"):
                try:
                    w_val = int(line.split()[1])
                except (IndexError, ValueError):
                    pass
        return r_val, w_val

    def _sample_ss_rates(self, dt: float) -> dict[int, tuple[float, float]]:
        cur = parse_ss_tcp_bytes()
        rates: dict[int, list[float]] = {}
        if self._last_ss and dt > 0.05:
            for key, (rx_b, tx_b) in cur.items():
                prev = self._last_ss.get(key)
                if prev is None:
                    continue
                dr = max(0, rx_b - prev[0])
                dx = max(0, tx_b - prev[1])
                if dr or dx:
                    pid = key[2]
                    bucket = rates.get(pid)
                    if bucket is None:
                        rates[pid] = [dr / dt, dx / dt]
                    else:
                        bucket[0] += dr / dt
                        bucket[1] += dx / dt
        self._last_ss = cur
        return {pid: (v[0], v[1]) for pid, v in rates.items()}

    def snapshot(self) -> dict:
        with self._lock:
            now_mono = time.monotonic()
            dt = (now_mono - self._last_mono) if self._last_mono is not None else 0.0
            self._last_mono = now_mono

            if self._ebpf is not None:
                net_rates = self._ebpf.sample_rates(dt)
            else:
                net_rates = self._sample_ss_rates(dt)

            new_io: dict[int, tuple[int, int]] = {}
            new_fdinfo: dict[int, dict[str, float]] = {}
            pids_out: dict[str, dict] = {}

            for entry in Path("/proc").iterdir():
                if not entry.name.isdigit():
                    continue
                pid = int(entry.name)
                row: dict = {}

                io_pair = self._read_io(entry)
                if io_pair is not None:
                    new_io[pid] = io_pair
                    if pid in self._last_io and dt > 0.05:
                        pr, pw = self._last_io[pid]
                        row["io_read_bps"] = round(max(0.0, (io_pair[0] - pr) / dt), 1)
                        row["io_write_bps"] = round(max(0.0, (io_pair[1] - pw) / dt), 1)
                    else:
                        row["io_read_bps"] = 0.0
                        row["io_write_bps"] = 0.0

                eng_ns, vram_b = parse_fdinfo_gpu(entry)
                if eng_ns or vram_b > 0:
                    new_fdinfo[pid] = eng_ns
                    if eng_ns and pid in self._last_fdinfo and dt > 0.05:
                        prev_e = self._last_fdinfo[pid]
                        best_pct = 0.0
                        for ek, ns in eng_ns.items():
                            d_ns = max(0.0, ns - prev_e.get(ek, ns))
                            pct = (d_ns / (dt * 1e9)) * 100.0
                            if pct > best_pct:
                                best_pct = pct
                        row["gpu_pct"] = round(min(100.0, best_pct), 1)
                    if vram_b > 0:
                        row["gpu_vram_mb"] = round(vram_b / (1024 * 1024), 1)

                nr = net_rates.get(pid)
                if nr is not None:
                    row["net_rx_bps"] = round(nr[0], 1)
                    row["net_tx_bps"] = round(nr[1], 1)

                if row:
                    pids_out[str(pid)] = row

            self._last_io = new_io
            self._last_fdinfo = new_fdinfo

            return {
                "ok": True,
                "ts": time.time(),
                "net_backend": self.net_backend,
                "pids": pids_out,
            }

    def close(self) -> None:
        if self._ebpf is not None:
            self._ebpf.close()


def _serve(sock_path: str, group_name: str, net_backend: str) -> int:
    collector = PrivilegedMetricsCollector(net_backend=net_backend)
    # Prime initial deltas.
    collector.snapshot()

    path = Path(sock_path)
    if path.exists():
        path.unlink()
    path.parent.mkdir(parents=True, exist_ok=True)

    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(sock_path)
    os.chmod(sock_path, 0o660)
    if group_name:
        try:
            gid = grp.getgrnam(group_name).gr_gid
            os.chown(sock_path, -1, gid)
        except (KeyError, PermissionError):
            pass
    server.listen(8)
    server.settimeout(1.0)

    stopping = False

    def _handle_stop(_signum, _frame) -> None:
        nonlocal stopping
        stopping = True

    signal.signal(signal.SIGTERM, _handle_stop)
    signal.signal(signal.SIGINT, _handle_stop)

    try:
        while not stopping:
            try:
                conn, _ = server.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            try:
                conn.settimeout(1.0)
                try:
                    conn.recv(256)
                except OSError:
                    pass
                payload = json.dumps(collector.snapshot(), separators=(",", ":")) + "\n"
                conn.sendall(payload.encode("utf-8"))
            except OSError:
                pass
            finally:
                conn.close()
    finally:
        server.close()
        collector.close()
        try:
            if path.exists():
                path.unlink()
        except OSError:
            pass
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Eye-CareU privileged metrics helper")
    parser.add_argument("--socket", default=DEFAULT_SOCKET_PATH)
    parser.add_argument("--group", default="", help="Group allowed to read the socket")
    parser.add_argument("--backend", choices=("auto", "ebpf", "ss"), default="auto")
    parser.add_argument("--once", action="store_true", help="Print one snapshot and exit")
    args = parser.parse_args(argv)

    if args.once:
        col = PrivilegedMetricsCollector(net_backend=args.backend)
        col.snapshot()
        time.sleep(0.5)
        print(json.dumps(col.snapshot(), indent=2))
        col.close()
        return 0
    return _serve(args.socket, args.group, args.backend)


if __name__ == "__main__":
    sys.exit(main())
