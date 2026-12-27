"""Daily per-app usage and resource statistics tracker.

Persists today's observed Open / Closed status, open duration, sessions, and
Min / Avg / Max CPU, RAM, Disk R/W, and GPU stats to ``app_usage.json`` under
``state_dir()``.  Only tracks apps observed while EyeCareU is running.
"""

from __future__ import annotations

import json
import os
import tempfile
from collections import deque
from dataclasses import asdict, dataclass
from datetime import date, datetime, timedelta
from pathlib import Path

from ..config import state_dir
from .system_stats import format_duration, format_rate

_MAX_SANE_DELTA = 30.0
_DETAIL_HISTORY_LEN = 30


@dataclass
class AppDailyRecord:
    name: str
    category: str = "app"
    status: str = "Closed"
    first_seen: str = ""
    last_seen: str = ""
    open_seconds: float = 0.0
    sessions: int = 0
    samples: int = 0

    cpu_min: float = -1.0
    cpu_max: float = -1.0
    cpu_sum: float = 0.0

    ram_min: float = -1.0
    ram_max: float = -1.0
    ram_sum: float = 0.0

    disk_min: float = -1.0
    disk_max: float = -1.0
    disk_sum: float = 0.0
    disk_samples: int = 0

    gpu_min: float = -1.0
    gpu_max: float = -1.0
    gpu_sum: float = 0.0
    gpu_samples: int = 0

    net_min: float = -1.0
    net_max: float = -1.0
    net_sum: float = 0.0
    net_samples: int = 0

    last_cpu: float = 0.0
    last_ram_mb: float = 0.0
    last_mem_percent: float = 0.0
    last_disk_bps: float = -1.0
    last_disk_read_bps: float = -1.0
    last_disk_write_bps: float = -1.0
    last_gpu_percent: float = -1.0
    last_gpu_vram_mb: float = 0.0
    last_net_bps: float = -1.0
    last_net_rx_bps: float = -1.0
    last_net_tx_bps: float = -1.0
    last_started: str = ""
    last_uptime_seconds: int = 0
    last_count: int = 0


def _usage_path() -> Path:
    return state_dir() / "app_usage.json"


class AppUsageTracker:
    """Tracks per-app daily open/close status and min/avg/max resource usage."""

    def __init__(self, path: Path | None = None, retention_days: int = 30) -> None:
        self._path = path or _usage_path()
        self.retention_days = retention_days
        self._days: dict[str, dict[str, AppDailyRecord]] = {}
        self._last_mono: float | None = None
        self._dirty = False
        self._live_pids: dict[str, list[int]] = {}
        self._history_cpu: dict[str, deque[float]] = {}
        self._history_ram: dict[str, deque[float]] = {}
        self._history_disk: dict[str, deque[float]] = {}
        self.load()

    def _today_key(self) -> str:
        return date.today().isoformat()

    def _day_map(self, day: str) -> dict[str, AppDailyRecord]:
        m = self._days.get(day)
        if m is None:
            m = {}
            self._days[day] = m
        return m

    def load(self) -> None:
        try:
            raw = json.loads(self._path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return
        days_raw = raw.get("days", {}) if isinstance(raw, dict) else {}
        for day, apps in days_raw.items():
            if not isinstance(apps, dict):
                continue
            dmap: dict[str, AppDailyRecord] = {}
            for name, vals in apps.items():
                if not isinstance(vals, dict):
                    continue
                dmap[name] = AppDailyRecord(
                    name=name,
                    category=str(vals.get("category", "app")),
                    status="Closed",  # Re-confirmed on the first live sample.
                    first_seen=str(vals.get("first_seen", "")),
                    last_seen=str(vals.get("last_seen", "")),
                    open_seconds=float(vals.get("open_seconds", 0.0)),
                    sessions=int(vals.get("sessions", 0)),
                    samples=int(vals.get("samples", 0)),
                    cpu_min=float(vals.get("cpu_min", -1.0)),
                    cpu_max=float(vals.get("cpu_max", -1.0)),
                    cpu_sum=float(vals.get("cpu_sum", 0.0)),
                    ram_min=float(vals.get("ram_min", -1.0)),
                    ram_max=float(vals.get("ram_max", -1.0)),
                    ram_sum=float(vals.get("ram_sum", 0.0)),
                    disk_min=float(vals.get("disk_min", -1.0)),
                    disk_max=float(vals.get("disk_max", -1.0)),
                    disk_sum=float(vals.get("disk_sum", 0.0)),
                    disk_samples=int(vals.get("disk_samples", 0)),
                    gpu_min=float(vals.get("gpu_min", -1.0)),
                    gpu_max=float(vals.get("gpu_max", -1.0)),
                    gpu_sum=float(vals.get("gpu_sum", 0.0)),
                    gpu_samples=int(vals.get("gpu_samples", 0)),
                    net_min=float(vals.get("net_min", -1.0)),
                    net_max=float(vals.get("net_max", -1.0)),
                    net_sum=float(vals.get("net_sum", 0.0)),
                    net_samples=int(vals.get("net_samples", 0)),
                    last_cpu=float(vals.get("last_cpu", 0.0)),
                    last_ram_mb=float(vals.get("last_ram_mb", 0.0)),
                    last_mem_percent=float(vals.get("last_mem_percent", 0.0)),
                    last_disk_bps=float(vals.get("last_disk_bps", -1.0)),
                    last_disk_read_bps=float(vals.get("last_disk_read_bps", -1.0)),
                    last_disk_write_bps=float(vals.get("last_disk_write_bps", -1.0)),
                    last_gpu_percent=float(vals.get("last_gpu_percent", -1.0)),
                    last_gpu_vram_mb=float(vals.get("last_gpu_vram_mb", 0.0)),
                    last_net_bps=float(vals.get("last_net_bps", -1.0)),
                    last_net_rx_bps=float(vals.get("last_net_rx_bps", -1.0)),
                    last_net_tx_bps=float(vals.get("last_net_tx_bps", -1.0)),
                    last_started=str(vals.get("last_started", "")),
                    last_uptime_seconds=int(vals.get("last_uptime_seconds", 0)),
                    last_count=int(vals.get("last_count", 0)),
                )
            self._days[day] = dmap

    def save(self, force: bool = False) -> None:
        if not self._dirty and not force:
            return
        self._path.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "days": {
                day: {name: asdict(rec) for name, rec in apps.items()}
                for day, apps in self._days.items()
            }
        }
        fd, tmp = tempfile.mkstemp(
            dir=str(self._path.parent), prefix=".app_usage-", suffix=".tmp"
        )
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as handle:
                json.dump(payload, handle, indent=2, sort_keys=True)
                handle.write("\n")
                handle.flush()
                os.fsync(handle.fileno())
            os.replace(tmp, self._path)
            self._dirty = False
        finally:
            if os.path.exists(tmp):
                os.unlink(tmp)

    def prune(self) -> None:
        cutoff = date.today() - timedelta(days=self.retention_days)
        for key in list(self._days):
            try:
                if date.fromisoformat(key) < cutoff:
                    del self._days[key]
                    self._dirty = True
            except ValueError:
                del self._days[key]
                self._dirty = True

    def record_snapshot(
        self,
        apps: list[dict],
        now_mono: float,
        now_wall: datetime | None = None,
        record_stats: bool = True,
    ) -> None:
        """Merge a live ``SystemMonitor`` snapshot into today's app history."""
        wall = now_wall or datetime.now()
        day = wall.date().isoformat()
        clock_str = wall.strftime("%H:%M:%S")
        dmap = self._day_map(day)

        dt = 0.0
        if self._last_mono is not None:
            raw_dt = now_mono - self._last_mono
            if 0 < raw_dt <= _MAX_SANE_DELTA:
                dt = raw_dt
        self._last_mono = now_mono

        seen: set[str] = set()
        new_live_pids: dict[str, list[int]] = {}

        for app in apps:
            name = app["name"]
            seen.add(name)
            new_live_pids[name] = list(app.get("pids", []))
            rec = dmap.get(name)
            if rec is None:
                rec = AppDailyRecord(
                    name=name,
                    category=app.get("category", "app"),
                    status="Open",
                    first_seen=clock_str,
                    last_seen=clock_str,
                    sessions=1,
                )
                dmap[name] = rec
            else:
                if rec.status != "Open":
                    rec.sessions += 1
                rec.status = "Open"
                rec.category = app.get("category", rec.category)
                if not rec.first_seen:
                    rec.first_seen = clock_str
                rec.last_seen = clock_str

            rec.open_seconds += dt
            cpu = float(app.get("cpu_percent", 0.0))
            ram = float(app.get("ram_mb", 0.0))
            mem_pct = float(app.get("mem_percent", 0.0))
            disk = float(app.get("disk_bps", -1.0))
            disk_r = float(app.get("disk_read_bps", -1.0))
            disk_w = float(app.get("disk_write_bps", -1.0))
            gpu = float(app.get("gpu_percent", -1.0))
            gpu_vram = float(app.get("gpu_vram_mb", 0.0))
            net_bps = float(app.get("net_bps", -1.0))
            net_rx = float(app.get("net_rx_bps", -1.0))
            net_tx = float(app.get("net_tx_bps", -1.0))

            rec.last_cpu = cpu
            rec.last_ram_mb = ram
            rec.last_mem_percent = mem_pct
            rec.last_disk_bps = disk
            rec.last_disk_read_bps = disk_r
            rec.last_disk_write_bps = disk_w
            rec.last_gpu_percent = gpu
            rec.last_gpu_vram_mb = gpu_vram
            rec.last_net_bps = net_bps
            rec.last_net_rx_bps = net_rx
            rec.last_net_tx_bps = net_tx
            rec.last_started = str(app.get("started", ""))
            rec.last_uptime_seconds = int(app.get("uptime_seconds", 0))
            rec.last_count = int(app.get("count", 1))

            if record_stats:
                rec.samples += 1
                rec.cpu_sum += cpu
                rec.cpu_min = cpu if rec.cpu_min < 0 else min(rec.cpu_min, cpu)
                rec.cpu_max = cpu if rec.cpu_max < 0 else max(rec.cpu_max, cpu)

                rec.ram_sum += ram
                rec.ram_min = ram if rec.ram_min < 0 else min(rec.ram_min, ram)
                rec.ram_max = ram if rec.ram_max < 0 else max(rec.ram_max, ram)

                if disk >= 0:
                    rec.disk_samples += 1
                    rec.disk_sum += disk
                    rec.disk_min = disk if rec.disk_min < 0 else min(rec.disk_min, disk)
                    rec.disk_max = disk if rec.disk_max < 0 else max(rec.disk_max, disk)

                if gpu >= 0:
                    rec.gpu_samples += 1
                    rec.gpu_sum += gpu
                    rec.gpu_min = gpu if rec.gpu_min < 0 else min(rec.gpu_min, gpu)
                    rec.gpu_max = gpu if rec.gpu_max < 0 else max(rec.gpu_max, gpu)

                if net_bps >= 0:
                    rec.net_samples += 1
                    rec.net_sum += net_bps
                    rec.net_min = net_bps if rec.net_min < 0 else min(rec.net_min, net_bps)
                    rec.net_max = net_bps if rec.net_max < 0 else max(rec.net_max, net_bps)

                self._history_cpu.setdefault(name, deque(maxlen=_DETAIL_HISTORY_LEN)).append(round(cpu, 1))
                self._history_ram.setdefault(name, deque(maxlen=_DETAIL_HISTORY_LEN)).append(round(ram, 1))
                self._history_disk.setdefault(name, deque(maxlen=_DETAIL_HISTORY_LEN)).append(
                    round(disk / 1024.0, 1) if disk >= 0 else 0.0
                )

            self._dirty = True

        # Mark apps no longer present as Closed.
        for name, rec in dmap.items():
            if name not in seen and rec.status == "Open":
                rec.status = "Closed"
                rec.last_cpu = 0.0
                rec.last_ram_mb = 0.0
                rec.last_mem_percent = 0.0
                rec.last_disk_bps = -1.0
                rec.last_disk_read_bps = -1.0
                rec.last_disk_write_bps = -1.0
                rec.last_gpu_percent = -1.0
                rec.last_gpu_vram_mb = 0.0
                rec.last_net_bps = -1.0
                rec.last_net_rx_bps = -1.0
                rec.last_net_tx_bps = -1.0
                rec.last_count = 0
                self._dirty = True

        self._live_pids = new_live_pids

    def pids_for(self, name: str) -> list[int]:
        return list(self._live_pids.get(name, []))

    def _to_row(self, rec: AppDailyRecord, day: str = "") -> dict:
        cpu_avg = (rec.cpu_sum / rec.samples) if rec.samples > 0 else 0.0
        ram_avg = (rec.ram_sum / rec.samples) if rec.samples > 0 else 0.0
        disk_avg = (rec.disk_sum / rec.disk_samples) if rec.disk_samples > 0 else -1.0
        gpu_avg = (rec.gpu_sum / rec.gpu_samples) if rec.gpu_samples > 0 else -1.0
        net_avg = (rec.net_sum / rec.net_samples) if rec.net_samples > 0 else -1.0
        is_today = (not day) or (day == self._today_key())
        is_open = is_today and (rec.status == "Open")
        return {
            "name": rec.name,
            "day": day or self._today_key(),
            "category": rec.category,
            "status": "Open" if is_open else "Closed",
            "is_open": is_open,
            "first_seen": rec.first_seen or "-",
            "last_seen": rec.last_seen or "-",
            "started": rec.last_started or rec.first_seen or "-",
            "duration": format_duration(rec.last_uptime_seconds if is_open else rec.open_seconds),
            "open_today_seconds": int(rec.open_seconds),
            "open_today_label": format_duration(rec.open_seconds),
            "uptime_seconds": rec.last_uptime_seconds if is_open else 0,
            "uptime_label": format_duration(rec.last_uptime_seconds) if is_open else "-",
            "sessions": rec.sessions,
            "samples": rec.samples,
            "count": rec.last_count if is_open else 0,
            "pids": self._live_pids.get(rec.name, []) if is_open else [],
            # Current snapshot values.
            "cpu_percent": round(rec.last_cpu, 1) if is_open else 0.0,
            "ram_mb": round(rec.last_ram_mb, 1) if is_open else 0.0,
            "mem_percent": round(rec.last_mem_percent, 1) if is_open else 0.0,
            "disk_bps": round(rec.last_disk_bps, 1) if (is_open and rec.last_disk_bps >= 0) else -1.0,
            "disk_label": format_rate(rec.last_disk_bps) if (is_open and rec.last_disk_bps >= 0) else "N/A",
            "disk_read_label": format_rate(rec.last_disk_read_bps) if (is_open and rec.last_disk_read_bps >= 0) else "N/A",
            "disk_write_label": format_rate(rec.last_disk_write_bps) if (is_open and rec.last_disk_write_bps >= 0) else "N/A",
            "gpu_percent": round(rec.last_gpu_percent, 1) if (is_open and rec.last_gpu_percent >= 0) else -1.0,
            "gpu_vram_mb": round(rec.last_gpu_vram_mb, 1) if is_open else 0.0,
            "gpu_label": f"{rec.last_gpu_percent:.1f}%" if (is_open and rec.last_gpu_percent >= 0) else "N/A",
            "net_bps": round(rec.last_net_bps, 1) if (is_open and rec.last_net_bps >= 0) else -1.0,
            "net_label": format_rate(rec.last_net_bps) if (is_open and rec.last_net_bps >= 0) else "N/A",
            "net_rx_label": format_rate(rec.last_net_rx_bps) if (is_open and rec.last_net_rx_bps >= 0) else "N/A",
            "net_tx_label": format_rate(rec.last_net_tx_bps) if (is_open and rec.last_net_tx_bps >= 0) else "N/A",
            # Daily min / avg / max.
            "cpu_min": round(rec.cpu_min, 1) if rec.cpu_min >= 0 else 0.0,
            "cpu_avg": round(cpu_avg, 1),
            "cpu_max": round(rec.cpu_max, 1) if rec.cpu_max >= 0 else 0.0,
            "ram_min_mb": round(rec.ram_min, 1) if rec.ram_min >= 0 else 0.0,
            "ram_avg_mb": round(ram_avg, 1),
            "ram_max_mb": round(rec.ram_max, 1) if rec.ram_max >= 0 else 0.0,
            "disk_min_label": format_rate(rec.disk_min) if rec.disk_samples > 0 else "N/A",
            "disk_avg_label": format_rate(disk_avg) if rec.disk_samples > 0 else "N/A",
            "disk_max_label": format_rate(rec.disk_max) if rec.disk_samples > 0 else "N/A",
            "gpu_min_label": f"{rec.gpu_min:.1f}%" if rec.gpu_samples > 0 else "N/A",
            "gpu_avg_label": f"{gpu_avg:.1f}%" if rec.gpu_samples > 0 else "N/A",
            "gpu_max_label": f"{rec.gpu_max:.1f}%" if rec.gpu_samples > 0 else "N/A",
            "net_min_label": format_rate(rec.net_min) if rec.net_samples > 0 else "N/A",
            "net_avg_label": format_rate(net_avg) if rec.net_samples > 0 else "N/A",
            "net_max_label": format_rate(rec.net_max) if rec.net_samples > 0 else "N/A",
            "has_disk_stats": rec.disk_samples > 0,
            "has_gpu_stats": rec.gpu_samples > 0,
            "has_net_stats": rec.net_samples > 0,
            # Recent sparkline history (in-memory, today only).
            "cpu_history": list(self._history_cpu.get(rec.name, ())) if is_today else [],
            "ram_history": list(self._history_ram.get(rec.name, ())) if is_today else [],
            "disk_history": list(self._history_disk.get(rec.name, ())) if is_today else [],
        }

    def today_apps(self) -> list[dict]:
        today = self._today_key()
        dmap = self._days.get(today, {})
        rows = [self._to_row(rec, today) for rec in dmap.values()]
        rows.sort(
            key=lambda r: (
                1 if r["is_open"] else 0,
                1 if r["category"] == "app" else 0,
                r["ram_mb"] if r["is_open"] else r["open_today_seconds"],
                r["cpu_percent"],
            ),
            reverse=True,
        )
        return rows

    def apps_for_day(self, day: str, uptime_seconds: float = 0.0) -> list[dict]:
        """Return all apps recorded on *day*, sorted by open time descending."""
        target = day or self._today_key()
        dmap = self._days.get(target, {})
        rows = [self._to_row(rec, target) for rec in dmap.values()]
        max_open = max((r["open_today_seconds"] for r in rows), default=0)
        denom = max(1.0, float(uptime_seconds) if uptime_seconds > 0 else float(max_open))
        for r in rows:
            r["share_percent"] = round(min(100.0, r["open_today_seconds"] * 100.0 / denom), 1)
            r["bar_ratio"] = round(min(1.0, r["open_today_seconds"] / max(1.0, float(max_open))), 3)
        rows.sort(
            key=lambda r: (
                r["open_today_seconds"],
                1 if r["category"] == "app" else 0,
                r["ram_max_mb"],
            ),
            reverse=True,
        )
        return rows

    def most_used_app_for_day(self, day: str) -> dict:
        """Return the top user app (or overall app) by open time for *day*."""
        rows = self.apps_for_day(day)
        if not rows:
            return {}
        user_rows = [r for r in rows if r["category"] == "app"]
        top = user_rows[0] if user_rows else rows[0]
        return {
            "name": top["name"],
            "open_today_seconds": top["open_today_seconds"],
            "open_today_label": top["open_today_label"],
            "sessions": top["sessions"],
            "category": top["category"],
            "is_open": top["is_open"],
        }

    def app_days_breakdown(self, name: str, limit: int = 7) -> list[dict]:
        """Return daily open-time history for *name* across recorded days."""
        if not name:
            return []
        entries: list[dict] = []
        for day in sorted(self._days.keys(), reverse=True)[:limit]:
            rec = self._days[day].get(name)
            if rec is None:
                continue
            cpu_avg = (rec.cpu_sum / rec.samples) if rec.samples > 0 else 0.0
            ram_avg = (rec.ram_sum / rec.samples) if rec.samples > 0 else 0.0
            entries.append({
                "day": day,
                "open_today_seconds": int(rec.open_seconds),
                "open_today_label": format_duration(rec.open_seconds),
                "sessions": rec.sessions,
                "cpu_avg": round(cpu_avg, 1),
                "cpu_max": round(rec.cpu_max, 1) if rec.cpu_max >= 0 else 0.0,
                "ram_avg_mb": round(ram_avg, 1),
                "ram_max_mb": round(rec.ram_max, 1) if rec.ram_max >= 0 else 0.0,
            })
        entries.reverse()
        peak = max((e["open_today_seconds"] for e in entries), default=1)
        for e in entries:
            e["bar_ratio"] = round(min(1.0, e["open_today_seconds"] / max(1.0, float(peak))), 3)
        return entries

    def app_detail(self, name: str, day: str = "") -> dict:
        if not name:
            return {}
        target = day or self._today_key()
        rec = self._days.get(target, {}).get(name)
        if rec is None:
            return {}
        detail = self._to_row(rec, target)
        detail["day_history"] = self.app_days_breakdown(name, limit=7)
        return detail

    def clear_all(self) -> None:
        self._days.clear()
        self._live_pids.clear()
        self._history_cpu.clear()
        self._history_ram.clear()
        self._history_disk.clear()
        self._last_mono = None
        self._dirty = True
        self.save(force=True)
