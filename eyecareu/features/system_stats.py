"""System-level PC uptime, live resource telemetry, and process monitoring.

Pure Python implementation reading Linux ``/proc`` and ``/sys`` directly (no
``psutil`` or root privileges required).  Optional vendor GPU tools such as
``nvidia-smi`` are used automatically when installed.

Provides:
* ``boot_uptime_by_day()`` - parses ``journalctl --list-boots`` and splits
  multi-day boots across midnight boundaries to return total PC-on seconds per
  ISO calendar date.
* ``SystemMonitor`` - stateful delta sampler producing Windows Task Manager
  style system totals (CPU, RAM, Swap, Disk R/W, Network Down/Up, GPUs),
  sparkline histories, and aggregated per-app process entries.
* ``sample_running_apps()`` - stateless convenience wrapper used as a fallback.
* ``end_processes()`` - safe SIGTERM / SIGKILL helper for End Task.
"""

from __future__ import annotations

import os
import re
import shutil
import signal
import subprocess
import time
from collections import deque
from datetime import datetime, time as dtime, timedelta
from pathlib import Path

_BOOT_LINE_RE = re.compile(
    r"^\s*-?\d+\s+[0-9a-f]+\s+"
    r"(?:[A-Za-z]{3}\s+)?(\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2})\s+\S+\s+"
    r"(?:[A-Za-z]{3}\s+)?(\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2})\s+\S+"
)

_IGNORED_COMMS = frozenset({
    "kthreadd", "kworker", "ksoftirqd", "rcu_sched", "rcu_preempt",
    "rcu_gp", "rcu_par_gp", "rcu_tasks_kthre", "rcu_tasks_trace",
    "migration", "idle_inject", "cpuhp", "kswapd0", "irq",
    "kcompactd0", "ksmd", "khugepaged", "ecryptfs-kthrea",
    "oom_reaper", "writeback", "kintegrityd", "kblockd",
    "blkcg_punt_bio", "tpm_dev_wq", "edac-poller", "devfreq_wq",
    "watchdogd", "kthrotld", "acpi_thermal_pm", "kauditd",
})

_GENERIC_COMMS = frozenset({
    "exe", "MainThread", "ThreadPoolForeg", "Web Content",
})

_VIRTUAL_NET_PREFIXES = ("lo", "veth", "docker", "br-", "virbr")

_PARTITION_RE = re.compile(
    r"^(?:sd[a-z]+\d+|hd[a-z]+\d+|vd[a-z]+\d+|nvme\d+n\d+p\d+|mmcblk\d+p\d+)$"
)
_IGNORED_DISK_PREFIXES = ("loop", "ram", "zram", "dm-", "sr")

_CLK_TCK = os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100
_PAGE_SIZE = os.sysconf("SC_PAGE_SIZE") if hasattr(os, "sysconf") else 4096
_CPU_COUNT = max(1, os.cpu_count() or 1)
_HISTORY_LEN = 60

_VENDOR_NAMES = {
    "0x10de": "NVIDIA",
    "0x8086": "Intel",
    "0x1002": "AMD",
}


def _add_span(totals: dict[str, float], start: datetime, end: datetime) -> None:
    if end <= start:
        return
    cur = start
    while cur.date() < end.date():
        next_midnight = datetime.combine(cur.date() + timedelta(days=1), dtime.min)
        key = cur.date().isoformat()
        totals[key] = totals.get(key, 0.0) + (next_midnight - cur).total_seconds()
        cur = next_midnight
    key = cur.date().isoformat()
    totals[key] = totals.get(key, 0.0) + (end - cur).total_seconds()


def boot_uptime_by_day(now: datetime | None = None) -> dict[str, float]:
    """Return ``{iso_date: seconds_on}`` parsed from ``journalctl --list-boots``."""
    journalctl = shutil.which("journalctl")
    if not journalctl:
        return {}
    try:
        proc = subprocess.run(
            [journalctl, "--list-boots", "--no-pager"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return {}
    if proc.returncode != 0 or not proc.stdout:
        return {}

    totals: dict[str, float] = {}
    ref_now = now or datetime.now()
    for line in proc.stdout.splitlines():
        match = _BOOT_LINE_RE.match(line)
        if not match:
            continue
        try:
            start = datetime.strptime(match.group(1), "%Y-%m-%d %H:%M:%S")
            end = datetime.strptime(match.group(2), "%Y-%m-%d %H:%M:%S")
        except ValueError:
            continue
        if line.lstrip().startswith("0 ") and end < ref_now:
            end = ref_now
        _add_span(totals, start, end)
    return totals


def format_duration(seconds: float) -> str:
    secs = max(0, int(seconds))
    minutes = secs // 60
    hours, rem = divmod(minutes, 60)
    if hours >= 24:
        days, rem_h = divmod(hours, 24)
        return f"{days}d {rem_h}h"
    if hours > 0:
        return f"{hours}h {rem:02d}m"
    if minutes > 0:
        return f"{rem}m"
    return f"{secs}s"


def format_rate(bps: float) -> str:
    if bps < 0:
        return "N/A"
    if bps < 1024:
        return f"{bps:.0f} B/s"
    if bps < 1024 * 1024:
        return f"{bps / 1024:.1f} KB/s"
    return f"{bps / (1024 * 1024):.2f} MB/s"


def _read_text(path: Path | str) -> str:
    try:
        return Path(path).read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return ""


def _read_cpu_model() -> str:
    text = _read_text("/proc/cpuinfo")
    for line in text.splitlines():
        if line.startswith("model name"):
            parts = line.split(":", 1)
            if len(parts) == 2:
                return parts[1].strip()
    return f"{_CPU_COUNT}-core CPU"


def _read_boot_time() -> float:
    text = _read_text("/proc/stat")
    for line in text.splitlines():
        if line.startswith("btime "):
            try:
                return float(line.split()[1])
            except (IndexError, ValueError):
                break
    return 0.0


def _read_cpu_totals() -> tuple[int, int]:
    text = _read_text("/proc/stat")
    for line in text.splitlines():
        if line.startswith("cpu "):
            parts = line.split()[1:]
            vals = [int(p) for p in parts if p.isdigit()]
            if len(vals) >= 4:
                total = sum(vals)
                idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
                return total, idle
    return 0, 0


def _read_meminfo() -> dict[str, float]:
    values: dict[str, int] = {}
    for line in _read_text("/proc/meminfo").splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1].isdigit():
            values[parts[0].rstrip(":")] = int(parts[1])  # kB
    total_kb = values.get("MemTotal", 0)
    avail_kb = values.get("MemAvailable", values.get("MemFree", 0))
    used_kb = max(0, total_kb - avail_kb)
    swap_total_kb = values.get("SwapTotal", 0)
    swap_free_kb = values.get("SwapFree", 0)
    swap_used_kb = max(0, swap_total_kb - swap_free_kb)
    return {
        "total_mb": round(total_kb / 1024.0, 1),
        "used_mb": round(used_kb / 1024.0, 1),
        "available_mb": round(avail_kb / 1024.0, 1),
        "percent": round((used_kb * 100.0 / total_kb), 1) if total_kb > 0 else 0.0,
        "swap_total_mb": round(swap_total_kb / 1024.0, 1),
        "swap_used_mb": round(swap_used_kb / 1024.0, 1),
    }


def _read_disk_bytes() -> tuple[int, int]:
    read_sectors = 0
    write_sectors = 0
    for line in _read_text("/proc/diskstats").splitlines():
        parts = line.split()
        if len(parts) < 10:
            continue
        name = parts[2]
        if name.startswith(_IGNORED_DISK_PREFIXES) or _PARTITION_RE.match(name):
            continue
        try:
            read_sectors += int(parts[5])
            write_sectors += int(parts[9])
        except ValueError:
            continue
    return read_sectors * 512, write_sectors * 512


def _read_net_bytes() -> tuple[int, int, list[str]]:
    rx_total = 0
    tx_total = 0
    ifaces: list[str] = []
    for line in _read_text("/proc/net/dev").splitlines()[2:]:
        if ":" not in line:
            continue
        name, rest = line.split(":", 1)
        iface = name.strip()
        if any(iface.startswith(p) for p in _VIRTUAL_NET_PREFIXES):
            continue
        parts = rest.split()
        if len(parts) < 9:
            continue
        try:
            rx = int(parts[0])
            tx = int(parts[8])
        except ValueError:
            continue
        rx_total += rx
        tx_total += tx
        ifaces.append(iface)
    return rx_total, tx_total, ifaces


def _sample_nvidia_smi() -> tuple[dict[str, float] | None, dict[int, float]]:
    smi = shutil.which("nvidia-smi")
    if not smi:
        return None, {}
    summary: dict[str, float] | None = None
    by_pid: dict[int, float] = {}
    try:
        proc = subprocess.run(
            [
                smi,
                "--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu",
                "--format=csv,noheader,nounits",
            ],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
        )
        if proc.returncode == 0 and proc.stdout.strip():
            first = proc.stdout.strip().splitlines()[0].split(",")
            if len(first) >= 4:
                summary = {
                    "percent": float(first[0].strip()),
                    "vram_used_mb": float(first[1].strip()),
                    "vram_total_mb": float(first[2].strip()),
                    "temp_c": float(first[3].strip()),
                }
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    try:
        proc = subprocess.run(
            [smi, "pmon", "-c", "1", "-s", "u"],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
        )
        if proc.returncode == 0:
            for line in proc.stdout.splitlines():
                s = line.strip()
                if not s or s.startswith("#"):
                    continue
                parts = s.split()
                if len(parts) >= 4:
                    try:
                        pid = int(parts[1])
                        sm = float(parts[3]) if parts[3] != "-" else 0.0
                        by_pid[pid] = sm
                    except ValueError:
                        continue
    except (OSError, subprocess.TimeoutExpired):
        pass
    return summary, by_pid


def _read_gpus(nvidia_summary: dict[str, float] | None) -> list[dict]:
    drm = Path("/sys/class/drm")
    if not drm.exists():
        return []
    gpus: list[dict] = []
    for card in sorted(drm.glob("card[0-9]*")):
        if "-" in card.name:
            continue
        dev = card / "device"
        vendor_hex = _read_text(dev / "vendor").strip().lower()
        vendor = _VENDOR_NAMES.get(vendor_hex, vendor_hex or "GPU")
        driver_path = dev / "driver"
        driver = ""
        if driver_path.exists():
            try:
                driver = os.path.basename(os.path.realpath(driver_path))
            except OSError:
                driver = ""

        entry: dict = {
            "card": card.name,
            "name": f"{vendor} ({driver})" if driver else vendor,
            "vendor": vendor,
            "driver": driver,
            "percent": -1.0,
            "percent_label": "N/A",
            "estimated": False,
            "freq_mhz": -1,
            "max_freq_mhz": -1,
            "vram_used_mb": -1.0,
            "vram_total_mb": -1.0,
            "temp_c": -1.0,
        }

        if vendor == "AMD":
            busy = _read_text(dev / "gpu_busy_percent").strip()
            if busy.isdigit():
                pct = float(busy)
                entry["percent"] = round(pct, 1)
                entry["percent_label"] = f"{pct:.0f}%"
            vram_used = _read_text(dev / "mem_info_vram_used").strip()
            vram_total = _read_text(dev / "mem_info_vram_total").strip()
            if vram_used.isdigit() and vram_total.isdigit():
                entry["vram_used_mb"] = round(int(vram_used) / (1024 * 1024), 0)
                entry["vram_total_mb"] = round(int(vram_total) / (1024 * 1024), 0)
        elif vendor == "Intel":
            act_s = _read_text(card / "gt_act_freq_mhz").strip()
            cur_s = _read_text(card / "gt_cur_freq_mhz").strip()
            max_s = (_read_text(card / "gt_RP0_freq_mhz").strip()
                     or _read_text(card / "gt_max_freq_mhz").strip())
            min_s = (_read_text(card / "gt_RPn_freq_mhz").strip()
                     or _read_text(card / "gt_min_freq_mhz").strip())
            freq_s = act_s if act_s.isdigit() else cur_s
            if freq_s.isdigit():
                freq = int(freq_s)
                max_f = int(max_s) if max_s.isdigit() else 0
                min_f = int(min_s) if min_s.isdigit() else 0
                entry["freq_mhz"] = freq
                entry["max_freq_mhz"] = max_f if max_f > 0 else -1
                if max_f > min_f:
                    pct = max(0.0, min(100.0, (freq - min_f) * 100.0 / (max_f - min_f)))
                    entry["percent"] = round(pct, 1)
                    entry["percent_label"] = f"~{pct:.0f}% ({freq} MHz)"
                    entry["estimated"] = True
                else:
                    entry["percent_label"] = f"{freq} MHz"
        elif vendor == "NVIDIA" and nvidia_summary is not None:
            pct = nvidia_summary["percent"]
            entry["percent"] = round(pct, 1)
            entry["percent_label"] = f"{pct:.0f}%"
            entry["vram_used_mb"] = nvidia_summary["vram_used_mb"]
            entry["vram_total_mb"] = nvidia_summary["vram_total_mb"]
            entry["temp_c"] = nvidia_summary["temp_c"]
        elif vendor == "NVIDIA" and driver == "nouveau":
            entry["percent_label"] = "N/A (nouveau)"

        gpus.append(entry)
    return gpus


def _read_proc_entry(pid_dir: Path) -> dict | None:
    try:
        pid = int(pid_dir.name)
    except ValueError:
        return None
    stat_text = _read_text(pid_dir / "stat")
    if not stat_text:
        return None
    rpar = stat_text.rfind(")")
    lpar = stat_text.find("(")
    if lpar < 0 or rpar <= lpar:
        return None
    raw_comm = stat_text[lpar + 1:rpar].strip()
    rest = stat_text[rpar + 2:].split()
    if len(rest) < 22:
        return None
    try:
        state = rest[0]
        utime = int(rest[11])
        stime = int(rest[12])
        starttime = int(rest[19])
        rss_pages = int(rest[21])
    except ValueError:
        return None

    # Identify owner UID via stat() on /proc/<pid> (very fast).
    try:
        uid = pid_dir.stat().st_uid
    except OSError:
        return None

    comm = _read_text(pid_dir / "comm").strip() or raw_comm
    if comm in _GENERIC_COMMS or comm.startswith(("kworker/", "irq/")):
        if comm.startswith(("kworker/", "irq/")):
            return None
        cmdline_raw = _read_text(pid_dir / "cmdline")
        if cmdline_raw:
            parts = [p for p in cmdline_raw.split("\x00") if p]
            if parts:
                base = os.path.basename(parts[0])
                if base and base not in _GENERIC_COMMS:
                    comm = base

    if comm in _IGNORED_COMMS:
        return None

    # Read per-process disk IO when permitted.
    io_read = -1
    io_write = -1
    io_text = _read_text(pid_dir / "io")
    if io_text:
        r_val = 0
        w_val = 0
        for line in io_text.splitlines():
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
        io_read = r_val
        io_write = w_val

    return {
        "pid": pid,
        "uid": uid,
        "name": comm,
        "state": state,
        "cpu_ticks": utime + stime,
        "starttime": starttime,
        "rss_mb": (rss_pages * _PAGE_SIZE) / (1024.0 * 1024.0),
        "io_read": io_read,
        "io_write": io_write,
    }


class SystemMonitor:
    """Stateful Windows Task Manager-style system and process sampler."""

    def __init__(self, history_len: int = _HISTORY_LEN) -> None:
        self._uid = os.getuid()
        self._btime = _read_boot_time()
        self._cpu_model = _read_cpu_model()
        self._has_nvidia_smi = bool(shutil.which("nvidia-smi"))
        self._last_mono: float | None = None
        self._last_cpu_total = 0
        self._last_cpu_idle = 0
        self._last_disk: tuple[int, int] | None = None
        self._last_net: tuple[int, int] | None = None
        self._last_proc_cpu: dict[int, int] = {}
        self._last_proc_io: dict[int, tuple[int, int]] = {}
        self._last_nvidia_at = 0.0
        self._nvidia_cache: tuple[dict[str, float] | None, dict[int, float]] = (None, {})

        self._cpu_history: deque[float] = deque(maxlen=history_len)
        self._ram_history: deque[float] = deque(maxlen=history_len)
        self._disk_history: deque[float] = deque(maxlen=history_len)
        self._net_rx_history: deque[float] = deque(maxlen=history_len)
        self._net_tx_history: deque[float] = deque(maxlen=history_len)
        self._gpu_history: deque[float] = deque(maxlen=history_len)

        self.last_summary: dict = {}
        self.last_apps: list[dict] = []

    def sample(self) -> tuple[dict, list[dict]]:
        """Collect one live snapshot of system totals and grouped processes."""
        now_mono = time.monotonic()
        now_wall = datetime.now()
        now_epoch = time.time()
        dt = (now_mono - self._last_mono) if self._last_mono is not None else 0.0
        self._last_mono = now_mono

        # -- CPU -----------------------------------------------------------
        cpu_total, cpu_idle = _read_cpu_totals()
        cpu_percent = 0.0
        if self._last_cpu_total > 0 and cpu_total > self._last_cpu_total:
            d_total = cpu_total - self._last_cpu_total
            d_idle = max(0, cpu_idle - self._last_cpu_idle)
            cpu_percent = max(0.0, min(100.0, (d_total - d_idle) * 100.0 / d_total))
        self._last_cpu_total = cpu_total
        self._last_cpu_idle = cpu_idle

        try:
            load1, load5, load15 = os.getloadavg()
        except OSError:
            load1 = load5 = load15 = 0.0

        # -- RAM -----------------------------------------------------------
        mem = _read_meminfo()
        total_ram_mb = max(1.0, mem["total_mb"])

        # -- Disk ----------------------------------------------------------
        disk_r, disk_w = _read_disk_bytes()
        disk_read_bps = 0.0
        disk_write_bps = 0.0
        if self._last_disk is not None and dt > 0.05:
            disk_read_bps = max(0.0, (disk_r - self._last_disk[0]) / dt)
            disk_write_bps = max(0.0, (disk_w - self._last_disk[1]) / dt)
        self._last_disk = (disk_r, disk_w)

        # -- Network -------------------------------------------------------
        net_rx, net_tx, ifaces = _read_net_bytes()
        net_rx_bps = 0.0
        net_tx_bps = 0.0
        if self._last_net is not None and dt > 0.05:
            net_rx_bps = max(0.0, (net_rx - self._last_net[0]) / dt)
            net_tx_bps = max(0.0, (net_tx - self._last_net[1]) / dt)
        self._last_net = (net_rx, net_tx)

        # -- GPUs ----------------------------------------------------------
        if self._has_nvidia_smi and (now_mono - self._last_nvidia_at >= 2.0):
            self._nvidia_cache = _sample_nvidia_smi()
            self._last_nvidia_at = now_mono
        nvidia_summary, gpu_by_pid = self._nvidia_cache
        gpus = _read_gpus(nvidia_summary)
        primary_gpu_pct = -1.0
        for g in gpus:
            if g["percent"] >= 0:
                primary_gpu_pct = max(primary_gpu_pct, g["percent"])

        # -- Update sparkline history -------------------------------------
        self._cpu_history.append(round(cpu_percent, 1))
        self._ram_history.append(round(mem["percent"], 1))
        self._disk_history.append(round((disk_read_bps + disk_write_bps) / (1024 * 1024), 2))
        self._net_rx_history.append(round(net_rx_bps / 1024.0, 1))
        self._net_tx_history.append(round(net_tx_bps / 1024.0, 1))
        self._gpu_history.append(round(primary_gpu_pct, 1) if primary_gpu_pct >= 0 else 0.0)

        # -- Processes -----------------------------------------------------
        new_proc_cpu: dict[int, int] = {}
        new_proc_io: dict[int, tuple[int, int]] = {}
        grouped: dict[str, dict] = {}
        total_procs = 0

        proc_root = Path("/proc")
        for entry in proc_root.iterdir():
            if not entry.name.isdigit():
                continue
            info = _read_proc_entry(entry)
            if info is None:
                continue
            total_procs += 1
            pid = info["pid"]
            ticks = info["cpu_ticks"]
            new_proc_cpu[pid] = ticks

            p_cpu = 0.0
            if pid in self._last_proc_cpu and dt > 0.05:
                d_ticks = max(0, ticks - self._last_proc_cpu[pid])
                # Normalized to total system CPU (0–100%) like Windows Task Manager.
                p_cpu = min(100.0, (d_ticks / _CLK_TCK) * 100.0 / (dt * _CPU_COUNT))

            io_r_bps = -1.0
            io_w_bps = -1.0
            if info["io_read"] >= 0 and info["io_write"] >= 0:
                new_proc_io[pid] = (info["io_read"], info["io_write"])
                if pid in self._last_proc_io and dt > 0.05:
                    prev_r, prev_w = self._last_proc_io[pid]
                    io_r_bps = max(0.0, (info["io_read"] - prev_r) / dt)
                    io_w_bps = max(0.0, (info["io_write"] - prev_w) / dt)
                else:
                    io_r_bps = 0.0
                    io_w_bps = 0.0

            if self._btime > 0:
                start_epoch = self._btime + (info["starttime"] / _CLK_TCK)
                uptime_s = max(0.0, now_epoch - start_epoch)
            else:
                uptime_s = 0.0

            name = info["name"]
            is_user = (info["uid"] == self._uid)
            grp = grouped.get(name)
            if grp is None:
                grp = {
                    "name": name,
                    "category": "app" if is_user else "system",
                    "status": "Open",
                    "cpu_percent": 0.0,
                    "ram_mb": 0.0,
                    "mem_percent": 0.0,
                    "disk_read_bps": -1.0,
                    "disk_write_bps": -1.0,
                    "gpu_percent": 0.0 if self._has_nvidia_smi else -1.0,
                    "net_bps": -1.0,
                    "uptime_seconds": uptime_s,
                    "pids": [],
                    "count": 0,
                    "io_readable": False,
                }
                grouped[name] = grp

            if is_user:
                grp["category"] = "app"
            grp["cpu_percent"] += p_cpu
            grp["ram_mb"] += info["rss_mb"]
            if io_r_bps >= 0:
                if not grp["io_readable"]:
                    grp["disk_read_bps"] = 0.0
                    grp["disk_write_bps"] = 0.0
                    grp["io_readable"] = True
                grp["disk_read_bps"] += io_r_bps
                grp["disk_write_bps"] += io_w_bps
            if self._has_nvidia_smi:
                grp["gpu_percent"] += gpu_by_pid.get(pid, 0.0)
            if uptime_s > grp["uptime_seconds"]:
                grp["uptime_seconds"] = uptime_s
            grp["pids"].append(pid)
            grp["count"] += 1

        self._last_proc_cpu = new_proc_cpu
        self._last_proc_io = new_proc_io

        apps: list[dict] = []
        for grp in grouped.values():
            ram_mb = grp["ram_mb"]
            cpu_p = min(100.0, grp["cpu_percent"])
            disk_r_b = grp["disk_read_bps"]
            disk_w_b = grp["disk_write_bps"]
            disk_total = (disk_r_b + disk_w_b) if grp["io_readable"] else -1.0
            up_s = grp["uptime_seconds"]
            started_dt = now_wall - timedelta(seconds=up_s)
            if started_dt.date() == now_wall.date():
                started_label = started_dt.strftime("%H:%M")
            else:
                started_label = started_dt.strftime("%b %d %H:%M")

            apps.append({
                "name": grp["name"],
                "category": grp["category"],
                "status": "Open",
                "cpu_percent": round(cpu_p, 1),
                "ram_mb": round(ram_mb, 1),
                "mem_percent": round(ram_mb * 100.0 / total_ram_mb, 1),
                "disk_read_bps": round(disk_r_b, 1) if disk_r_b >= 0 else -1.0,
                "disk_write_bps": round(disk_w_b, 1) if disk_w_b >= 0 else -1.0,
                "disk_bps": round(disk_total, 1) if disk_total >= 0 else -1.0,
                "disk_label": format_rate(disk_total),
                "gpu_percent": round(grp["gpu_percent"], 1) if grp["gpu_percent"] >= 0 else -1.0,
                "gpu_label": f"{grp['gpu_percent']:.1f}%" if grp["gpu_percent"] >= 0 else "N/A",
                "net_bps": -1.0,
                "net_label": "N/A",
                "uptime_seconds": int(up_s),
                "duration": format_duration(up_s),
                "started": started_label,
                "pids": grp["pids"],
                "count": grp["count"],
            })

        apps.sort(key=lambda e: (e["ram_mb"], e["cpu_percent"]), reverse=True)

        summary = {
            "cpu_percent": round(cpu_percent, 1),
            "cpu_cores": _CPU_COUNT,
            "cpu_model": self._cpu_model,
            "load_avg": f"{load1:.2f} / {load5:.2f} / {load15:.2f}",
            "ram_used_mb": mem["used_mb"],
            "ram_total_mb": mem["total_mb"],
            "ram_available_mb": mem["available_mb"],
            "ram_percent": mem["percent"],
            "swap_used_mb": mem["swap_used_mb"],
            "swap_total_mb": mem["swap_total_mb"],
            "disk_read_bps": round(disk_read_bps, 1),
            "disk_write_bps": round(disk_write_bps, 1),
            "disk_total_bps": round(disk_read_bps + disk_write_bps, 1),
            "disk_read_label": format_rate(disk_read_bps),
            "disk_write_label": format_rate(disk_write_bps),
            "net_rx_bps": round(net_rx_bps, 1),
            "net_tx_bps": round(net_tx_bps, 1),
            "net_rx_label": format_rate(net_rx_bps),
            "net_tx_label": format_rate(net_tx_bps),
            "net_ifaces": ifaces,
            "gpus": gpus,
            "gpu_percent": round(primary_gpu_pct, 1) if primary_gpu_pct >= 0 else -1.0,
            "gpu_label": (
                next((g["percent_label"] for g in gpus if g["percent"] >= 0), "")
                or (gpus[0]["percent_label"] if gpus else "N/A")
            ),
            "process_count": total_procs,
            "app_group_count": len(apps),
            "system_uptime_label": format_duration(max(0.0, now_epoch - self._btime)) if self._btime > 0 else "-",
            "cpu_history": list(self._cpu_history),
            "ram_history": list(self._ram_history),
            "disk_history": list(self._disk_history),
            "net_rx_history": list(self._net_rx_history),
            "net_tx_history": list(self._net_tx_history),
            "gpu_history": list(self._gpu_history),
        }

        self.last_summary = summary
        self.last_apps = apps
        return summary, apps


def sample_running_apps(limit: int = 12) -> list[dict]:
    """Stateless convenience wrapper returning top running apps."""
    mon = SystemMonitor(history_len=1)
    _summary, apps = mon.sample()
    return apps[:limit]


def end_processes(pids: list[int], force: bool = False) -> tuple[bool, str]:
    """Send SIGTERM (or SIGKILL) to *pids*, protecting PID 1 and EyeCareU itself."""
    my_pid = os.getpid()
    sig = signal.SIGKILL if force else signal.SIGTERM
    sent = 0
    errors: list[str] = []
    for pid in pids:
        if pid <= 1 or pid == my_pid:
            errors.append(f"refused to stop protected PID {pid}")
            continue
        try:
            os.kill(pid, sig)
            sent += 1
        except ProcessLookupError:
            continue
        except PermissionError:
            errors.append(f"permission denied for PID {pid}")
        except OSError as exc:
            errors.append(f"PID {pid}: {exc}")
    if sent > 0 and not errors:
        return True, f"Sent {'SIGKILL' if force else 'SIGTERM'} to {sent} process(es)"
    if sent > 0:
        return True, f"Stopped {sent} process(es); {'; '.join(errors)}"
    return False, "; ".join(errors) or "Process already closed"
