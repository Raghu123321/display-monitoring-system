<div align="center">

# Eye-CareU for Linux

**Fast DDC/CI monitor control, eye-care colour ramps, instant room-light adaptation, and hotkey automation — redesigned for Linux.**

![License: MIT](https://img.shields.io/badge/license-MIT-3fb950.svg)
![Python 3.10+](https://img.shields.io/badge/python-3.10%2B-58a6ff.svg)
![PySide6 / Qt 6](https://img.shields.io/badge/UI-PySide6%20%2F%20Qt%206-41cd52.svg)
![X11 & Wayland](https://img.shields.io/badge/session-X11%20%7C%20Wayland-a371f7.svg)

Maintained fork by **Ritik** · Based on the MIT-licensed [eyecareu-linux](https://github.com/enn-dee/eyecareu-linux) port of BenQ Eye-CareU (`v1.5.5.0`)

</div>

---

## Highlights

- **Dark-first cockpit UI** — obsidian-slate theme (`#0d1117` / `#161b22`), crisp custom switches, sliders, mode tiles, live brightness pill, active status indicators, and matching light theme.
- **Fast direct `/dev/i2c-*` DDC/CI backend** — persistent bus handle, EDID bus matching (works on `nouveau` and other drivers without sysfs `ddc` symlinks), coalesced writes, and burst 6-axis saturation updates.
- **Calibrated quick modes (zero highlight clipping):**
  - **Coding** — BenQ `Coding` (`0x0227`), contrast `54`, saturation `52`, gentle symmetric S-curve (`contrast=0.16` at default strength `65`), `15%` low blue light, `brightness=1.00`.
  - **Gaming** — BenQ `Game` (`0x0028`), contrast `54`, saturation `56`, subtle contrast lift (`0.12` at default strength `60`), `brightness=1.00`.
  - **Night Work** — `Standard` (`0x0000`, avoids BenQ Care Mode haze), mild `3800 K` blackbody warmth, `90%` soft dimming, and gentle crisp-text curve (`gamma=0.96, contrast=0.06`).
  - **Standard** — panel neutral (`0x0000`, contrast `50`, saturation `50`), identity colour ramp.
- **Room-light sensor auto brightness & warmth (optional)** — reads BenQ `VCP 0xE1` directly (`0` dark → `~25` room light on GW2490C), jumps straight to target brightness and warmth with `3%` / `150 K` noise deadbands and `2.5 s` polling, pauses for 10 min on manual override, and **never flips picture modes**.
- **System tray controls** — scroll wheel adjusts brightness `±5%`, menu includes `+10% / -10%` brightness nudges, exclusive mode toggles, live tooltip, and desktop reminder notifications.
- **Instant CLI / hotkey IPC** — Unix domain socket (`$XDG_RUNTIME_DIR/eyecareu.sock`, mode `0600`) with offline DDC/CI fallback when the GUI is closed.
- **Human-readable time & redesigned Report** — hours/minutes formatting (`2h 5m`, `1:25:00`), KPI cards, daily goal ring, interactive 7-day bar chart with dashed goal line, daily breakdown table, retention slider, and 2-click clear confirmation.
- **Timers & reminders** — 20-20-20 and Pomodoro timers, break/distance/posture reminders, circadian warmth schedule, and colour-weakness filter. *(Distance and posture reminders are interval timers while active — no webcam or sensor tracking.)*

---

## Screenshots

> **Note:** Existing screenshots in [`docs/screenshots/`](docs/screenshots/) are from the upstream base build; replace them after capturing the redesigned dark UI.

| Home | Display (DDC/CI) | Eye care | Report |
| --- | --- | --- | --- |
| ![Home](docs/screenshots/home.png) | ![Display](docs/screenshots/display.png) | ![Eye care](docs/screenshots/effects.png) | ![Report](docs/screenshots/report.png) |

---

## Quick Start

### 1. System packages & permissions

Install Qt/X11/DDC helpers for your distro and grant `/dev/i2c-*` access:

```bash
# Ubuntu / Linux Mint / Debian
sudo apt install python3-venv ddcutil i2c-tools x11-xserver-utils xprintidle

# Allow non-root DDC/CI access
sudo install -m 0644 packaging/99-eyecareu-i2c.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules && sudo udevadm trigger
sudo usermod -aG i2c,video "$USER"
```

Log out and back in so your new `i2c` / `video` group membership applies.

### 2. Install & run from source

```bash
git clone https://github.com/Raghu123321/display-monitoring-system.git
cd display-monitoring-system

python3 -m venv .venv
.venv/bin/pip install --upgrade pip
.venv/bin/pip install -e .

.venv/bin/python -m eyecareu
```

Check hardware detection and backends at any time:

```bash
.venv/bin/python -m eyecareu --doctor
```

For Fedora / Arch packaging scripts, see [`install-fedora.sh`](install-fedora.sh) and [`packaging/aur/`](packaging/aur/).

---

## Keyboard Shortcuts & CLI

Bind any command below in **XFCE Settings → Keyboard → Application Shortcuts** (or any DE/WM):

```bash
<repo>/.venv/bin/python -m eyecareu --mode coding
<repo>/.venv/bin/python -m eyecareu --mode gaming
<repo>/.venv/bin/python -m eyecareu --mode night
<repo>/.venv/bin/python -m eyecareu --mode standard
<repo>/.venv/bin/python -m eyecareu --brightness +10
<repo>/.venv/bin/python -m eyecareu --brightness -10
<repo>/.venv/bin/python -m eyecareu --brightness 25
<repo>/.venv/bin/python -m eyecareu --toggle-night
<repo>/.venv/bin/python -m eyecareu --status
<repo>/.venv/bin/python -m eyecareu --show
```

When Eye-CareU is running, commands go straight over `$XDG_RUNTIME_DIR/eyecareu.sock` in milliseconds. When closed, brightness/mode/status commands fall back directly to DDC/CI.

---

## Session Support

| Session | Colour effects backend | Hardware DDC/CI |
| --- | --- | --- |
| **X11** (XFCE, Cinnamon, MATE, etc.) | Direct XRandR CRTC gamma ramps | `/dev/i2c-*` (or `ddcutil` fallback) |
| **Hyprland** (Wayland) | `hyprsunset` CTM control | `/dev/i2c-*` (or `ddcutil` fallback) |
| **Other Wayland** | Translucent overlay fallback | `/dev/i2c-*` (or `ddcutil` fallback) |

---

## Project Layout

```text
eyecareu/
├── app.py                 # Qt bootstrap, tray setup, local IPC server, CLI dispatch
├── core.py                # EyeCareCore QObject wiring UI, DDC worker, effects & timers
├── config.py              # Atomic JSON config (~/.config/eyecareu/config.json)
├── ipc.py                 # Unix-socket IPC client/parser + offline DDC/CI fallback
├── mccs.py                # MCCS & BenQ VCP codes (incl. GW2490C SHCode modes & 0xE1 ALS)
├── tray.py                # System tray menu, wheel brightness, tooltip & notifications
├── ddc/                   # Direct i2c-dev backend, EDID bus discovery, worker thread
├── display/               # X11 gamma ramp / Hyprsunset / overlay & colour transforms
├── features/              # Auto light, circadian, timers, reminders & screen-time report
└── qml/                   # Dark-first QML shell, reusable components & 7 app pages
tests/
└── test_core_logic.py     # Unit tests (config, DDC, curves, IPC, auto-light, report)
```

---

## Configuration & Privacy

- Config: `~/.config/eyecareu/config.json` (saved atomically).
- Screen-time history: `~/.local/state/eyecareu/screentime.json` (active time tracked while running in the window or tray).
- **No cloud account, no network calls, and telemetry defaults to off.**

---

## Running Tests

```bash
.venv/bin/python -m unittest discover -s tests -v
```

---

## Credits & License

- **Fork maintainer & customizations:** **Ritik**
- **Upstream Linux port:** [`enn-dee/eyecareu-linux`](https://github.com/enn-dee/eyecareu-linux) (MIT License, Copyright © 2026 Eye-CareU Linux port contributors)
- **Original Windows reference:** BenQ Eye-CareU `v1.5.5.0`

Licensed under the [MIT License](LICENSE).
