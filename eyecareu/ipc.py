"""Local Unix-socket IPC and fast CLI flags for Eye-CareU hotkeys.

Usage (binds straight to XFCE keyboard shortcuts, < 5 ms when running)::

    eyecareu --mode coding
    eyecareu --mode gaming
    eyecareu --mode night
    eyecareu --mode standard
    eyecareu --brightness 60
    eyecareu --brightness +10
    eyecareu --brightness -10
    eyecareu --toggle-night
    eyecareu --status
    eyecareu --show

The socket lives at ``$XDG_RUNTIME_DIR/eyecareu.sock`` with mode ``0600``.
"""

from __future__ import annotations

import json
import os
import socket
from pathlib import Path
from typing import Any

from . import mccs

QUICK_MODES = ("coding", "gaming", "night", "standard")


def socket_path() -> Path:
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if runtime:
        return Path(runtime) / "eyecareu.sock"
    return Path(f"/tmp/eyecareu-{os.getuid()}.sock")


def parse_cli_command(args: list[str]) -> dict[str, Any] | None:
    """Parse CLI hotkey flags into a command dict, or ``None`` for GUI launch."""
    command: dict[str, Any] = {}
    i = 0
    while i < len(args):
        arg = args[i]
        if arg == "--brightness" and i + 1 < len(args):
            raw = args[i + 1].strip()
            if raw.startswith(("+", "-")):
                command["brightness_delta"] = int(raw)
            else:
                command["brightness"] = max(0, min(100, int(raw)))
            i += 2
            continue
        if arg.startswith("--brightness="):
            raw = arg.split("=", 1)[1].strip()
            if raw.startswith(("+", "-")):
                command["brightness_delta"] = int(raw)
            else:
                command["brightness"] = max(0, min(100, int(raw)))
            i += 1
            continue
        if arg == "--mode" and i + 1 < len(args):
            command["mode"] = args[i + 1].strip()
            i += 2
            continue
        if arg.startswith("--mode="):
            command["mode"] = arg.split("=", 1)[1].strip()
            i += 1
            continue
        if arg == "--toggle-night":
            command["toggle_night"] = True
            i += 1
            continue
        if arg == "--show":
            command["show"] = True
            i += 1
            continue
        if arg == "--status":
            command["status"] = True
            i += 1
            continue
        i += 1
    return command or None


def resolve_mode_value(spec: str, available_modes: list[int]) -> int | None:
    """Resolve a raw monitor mode name or hex value (e.g. ``cinema``, ``0x0032``)."""
    text = (spec or "").strip()
    if not text:
        return None
    if text.lower().startswith("0x"):
        try:
            return int(text, 16) & 0xFFFF
        except ValueError:
            return None
    lower = text.lower().replace("-", " ").replace("_", " ")
    for code in available_modes:
        label = mccs.color_mode_name(code).lower().replace("-", " ").replace("_", " ")
        if label == lower:
            return int(code)
    for code, name in mccs.BENQ_COLOR_MODES.items():
        if name.lower().replace("-", " ").replace("_", " ") == lower:
            return int(code)
    return None


def send_command(command: dict[str, Any], path: Path | None = None,
                 timeout: float = 2.0) -> dict[str, Any] | None:
    """Send *command* to the running GUI; returns ``None`` if not running."""
    target = path or socket_path()
    if not target.exists():
        return None
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(timeout)
    try:
        sock.connect(str(target))
        sock.sendall((json.dumps(command) + "\n").encode("utf-8"))
        chunks: list[bytes] = []
        while True:
            data = sock.recv(4096)
            if not data:
                break
            chunks.append(data)
            if b"\n" in data:
                break
        if not chunks:
            return {"ok": True}
        return json.loads(b"".join(chunks).decode("utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    finally:
        sock.close()


def run_offline_command(command: dict[str, Any]) -> dict[str, Any]:
    """Run supported CLI commands directly when the GUI is closed."""
    from .config import Config
    from .ddc.manager import MonitorManager

    messages: list[str] = []
    if command.get("toggle_night"):
        cfg = Config.load()
        cfg.effects.night_light_enabled = not cfg.effects.night_light_enabled
        cfg.save()
        messages.append(
            f"night_light={'on' if cfg.effects.night_light_enabled else 'off'}")

    if any(k in command for k in ("brightness", "brightness_delta", "mode", "status")):
        manager = MonitorManager()
        try:
            states = manager.refresh()
            target = next((s for s in states if s.online or s.backlight), None)
            if target is None:
                return {"ok": False, "error": "no online monitor found"}
            did = target.identity.display_id
            if "brightness" in command:
                val = max(0, min(100, int(command["brightness"])))
                manager.set_brightness(did, val)
                messages.append(f"brightness={val}")
            elif "brightness_delta" in command:
                cur = target.brightness.percent if target.brightness.supported else 50
                val = max(0, min(100, cur + int(command["brightness_delta"])))
                manager.set_brightness(did, val)
                messages.append(f"brightness={val}")
            if "mode" in command:
                key = str(command["mode"]).strip().lower()
                if key == "coding":
                    manager.set_color_mode(did, int(mccs.ColorMode.CODING_SHC))
                    manager.set_contrast(did, 54)
                    manager.set_saturation(did, 52)
                    messages.append("mode=coding")
                elif key in ("gaming", "game"):
                    manager.set_color_mode(did, int(mccs.ColorMode.GAME))
                    manager.set_contrast(did, 54)
                    manager.set_saturation(did, 56)
                    messages.append("mode=gaming")
                elif key == "night":
                    manager.set_color_mode(did, int(mccs.ColorMode.STANDARD))
                    manager.set_contrast(did, 50)
                    manager.set_saturation(did, 50)
                    messages.append("mode=night")
                elif key == "standard":
                    manager.set_color_mode(did, int(mccs.ColorMode.STANDARD))
                    manager.set_contrast(did, 50)
                    manager.set_saturation(did, 50)
                    messages.append("mode=standard")
                else:
                    mode_val = resolve_mode_value(key, list(target.color_modes))
                    if mode_val is None:
                        return {"ok": False, "error": f"unknown mode: {command['mode']}"}
                    manager.set_color_mode(did, mode_val)
                    messages.append(f"mode={mccs.color_mode_name(mode_val)}")
            if command.get("status"):
                return {
                    "ok": True,
                    "running": False,
                    "monitor": target.identity.label,
                    "brightness": target.brightness.percent if target.brightness.supported else -1,
                    "mode": mccs.color_mode_name(target.color_mode.current)
                    if target.color_mode.supported else "unknown",
                }
        finally:
            manager.close()

    if command.get("show"):
        return {"ok": False, "error": "eyecareu is not running"}

    return {"ok": True, "message": ", ".join(messages) or "ok"}
