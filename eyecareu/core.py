"""``EyeCareCore`` - the QObject the QML user interface talks to.

It wires together every subsystem built in the other modules:

* :class:`~eyecareu.ddc.manager.MonitorManager`  hardware DDC/CI control
* :class:`~eyecareu.display.effects.DisplayEffects`  software colour effects
* :class:`~eyecareu.features.timers.PhaseTimer`  the 20-20-20 and Pomodoro timers
* :class:`~eyecareu.features.reminders.ReminderEngine`  break / low-light reminders
* :class:`~eyecareu.features.circadian.CircadianController`  scheduled warmth
* :class:`~eyecareu.features.report.ScreenTimeTracker`  the screen-time report

QML sees one flat object: configuration values as read/write properties,
live state as read-only properties and notification signals for anything that
changes on a timer.  All persistence is debounced so dragging a slider does not
write to disk on every pixel.
"""

from __future__ import annotations

import shutil
import subprocess
import time
from datetime import datetime

from PySide6.QtCore import (
    QMetaObject,
    QObject,
    Property,
    QThread,
    QTimer,
    Qt,
    Signal,
    Slot,
)

from . import autostart as autostart_mod
from . import mccs
from .config import Config, config_path, state_dir
from .ddc import MonitorManager
from .ddc.worker import DdcWorker
from .display import (
    DisplayEffects,
    SessionType,
    detect_session,
    overlay_rgba_string,
)
from .features.auto_light import AutoLightController
from .features.circadian import CircadianController
from .features.reminders import ReminderContext, ReminderEngine
from .features.app_usage import AppUsageTracker
from .features.report import ScreenTimeTracker
from .features.system_stats import SystemMonitor, end_processes
from .features.timers import PhaseTimer, make_pomodoro, make_twenty
from .ipc import resolve_mode_value


class EyeCareCore(QObject):
    """Application core exposed to QML."""

    # -- signals -----------------------------------------------------------
    monitorsChanged = Signal()
    selectedMonitorChanged = Signal()
    effectsChanged = Signal()
    effectsAvailabilityChanged = Signal()
    timerChanged = Signal(str)
    breakStarted = Signal(str)
    breakEnded = Signal(str)
    reminderTriggered = Signal(str, str, str)
    reportChanged = Signal()
    taskManagerChanged = Signal()
    selectedAppChanged = Signal()
    selectedDayChanged = Signal()
    statusMessageChanged = Signal()
    configChanged = Signal()
    circadianChanged = Signal()
    autoLightChanged = Signal()
    showRequested = Signal()

    # Internal request signals.  The DDC worker lives on its own QThread, so
    # these connections are queued automatically: emitting them from the GUI
    # thread hands the work to the worker without blocking the interface.
    _startDdc = Signal()
    _refreshDdc = Signal(bool)
    _setDdcInterval = Signal(int)
    _setAmbientPolling = Signal(bool)
    _requestBrightness = Signal(str, int)
    _requestContrast = Signal(str, int)
    _requestSaturation = Signal(str, int)
    _requestVolume = Signal(str, int)
    _requestMute = Signal(str, bool)
    _requestColorMode = Signal(str, int)

    def __init__(self, config: Config | None = None, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._cfg = config or Config.load()
        self._start = time.monotonic()

        self._manager = MonitorManager(
            vcp_overrides=self._cfg.ddc.vcp_overrides,
            prefer_benq=self._cfg.ddc.prefer_benq,
        )
        self._effects = DisplayEffects(self._cfg.effects)
        self._report = ScreenTimeTracker(
            retention_days=self._cfg.report.retention_days,
            daily_goal_minutes=self._cfg.report.daily_goal_minutes,
        )
        self._circadian = CircadianController(self._cfg.circadian)
        self._auto_light = AutoLightController(self._cfg.auto_light)
        self._auto_light_temp: int | None = None
        self._auto_light_sensor = -1
        self._auto_light_target_brightness = -1
        self._auto_light_target_temp = int(self._cfg.auto_light.max_temperature)
        self._auto_light_was_paused = False
        self._reminders = ReminderEngine()
        self._reminders.configure(self._cfg.reminders, self._now())

        self._twenty: PhaseTimer | None = None
        self._pomodoro: PhaseTimer | None = None
        self._twenty_state = None
        self._pomodoro_state = None

        self._selected = ""
        self._monitors_cache: list[dict] = []
        self._active_quick_mode = ""
        self._status = ""
        self._last_reminder: dict = {}
        self._overlay_visible = False
        self._overlay_kind = ""
        self._overlay_title = ""
        self._screen_overlay_visible = False
        self._screen_overlay_color = "#00000000"
        self._effects_mode = "gamma" if self._effects.available else "overlay"
        self._circadian_temp = int(self._cfg.circadian.day_temperature)
        self._circadian_phase = "day"
        self._idle_tool = shutil.which("xprintidle")
        self._sysmon = SystemMonitor()
        self._app_usage = AppUsageTracker()
        self._app_usage.prune()
        self._tm_active = False
        self._selected_app_name = ""
        self._selected_app_day = ""
        self._selected_day = ""
        self._system_summary: dict = {}
        self._process_list: list[dict] = []
        self._daily_app_usage: list[dict] = []
        self._running_apps: list[dict] = []
        self._last_sample_at = 0.0
        self._last_stats_record_at = 0.0
        self._last_save_at = self._now()
        self._last_boot_sync_at = self._now()
        self._sample_system(record_stats=False)

        # Fast millisecond Task Manager timer (only active while Task Manager page is open).
        self._tm_interval_ms = 500
        self._tm_timer = QTimer(self)
        self._tm_timer.setInterval(self._tm_interval_ms)
        self._tm_timer.timeout.connect(self._on_tm_tick)

        # Debounced config persistence.
        self._save_timer = QTimer(self)
        self._save_timer.setSingleShot(True)
        self._save_timer.setInterval(800)
        self._save_timer.timeout.connect(self._flush_config)

        # 1 Hz housekeeping loop.
        self._ui_timer = QTimer(self)
        self._ui_timer.setInterval(1000)
        self._ui_timer.timeout.connect(self._tick)
        self._ui_timer.start()

        # DDC/CI runs on a dedicated worker thread so the GUI never blocks on
        # i2c traffic (the same split the Windows build uses; see
        # eyecareu/ddc/worker.py).  The GUI thread only reads cached state.
        self._ddc_thread = QThread(self)
        self._ddc_thread.setObjectName("eyecareu-ddc")
        self._worker = DdcWorker(self._manager)
        self._worker.moveToThread(self._ddc_thread)
        self._startDdc.connect(self._worker.start)
        self._refreshDdc.connect(self._worker.refresh)
        self._setDdcInterval.connect(self._worker.set_interval)
        self._setAmbientPolling.connect(self._worker.set_ambient_polling)
        self._requestBrightness.connect(self._worker.set_brightness)
        self._requestContrast.connect(self._worker.set_contrast)
        self._requestSaturation.connect(self._worker.set_saturation)
        self._requestVolume.connect(self._worker.set_volume)
        self._requestMute.connect(self._worker.set_mute)
        self._requestColorMode.connect(self._worker.set_color_mode)
        self._worker.changed.connect(self._on_ddc_changed)
        self._worker.failed.connect(self._set_status)
        self._ddc_thread.start()
        self._apply_poll_interval()
        self._startDdc.emit()
        self._setAmbientPolling.emit(bool(self._cfg.auto_light.enabled))

        self._apply_effects()

    # ------------------------------------------------------------------
    # helpers
    # ------------------------------------------------------------------
    def _now(self) -> float:
        return time.monotonic()

    def _set_status(self, message: str) -> None:
        self._status = message
        self.statusMessageChanged.emit()

    def _queue_save(self) -> None:
        self._save_timer.start()

    def _flush_config(self) -> None:
        try:
            self._cfg.save()
        except OSError as exc:
            self._set_status(f"could not save settings: {exc}")

    def _apply_poll_interval(self) -> None:
        self._setDdcInterval.emit(max(500, int(self._cfg.ddc.poll_interval_ms)))

    # ------------------------------------------------------------------
    # session / backend (read-only)
    # ------------------------------------------------------------------
    @Property(str, constant=True)
    def sessionType(self) -> str:
        return detect_session().value

    @Property(str, notify=monitorsChanged)
    def backendName(self) -> str:
        return self._manager.backend_name

    @Property(bool, notify=effectsAvailabilityChanged)
    def effectsAvailable(self) -> bool:
        return self._effects.available

    @Property(str, notify=effectsAvailabilityChanged)
    def effectsError(self) -> str:
        return self._effects.error

    @Property(str, notify=statusMessageChanged)
    def statusMessage(self) -> str:
        return self._status

    # ------------------------------------------------------------------
    # monitors
    # ------------------------------------------------------------------
    def _rebuild_monitors_cache(self) -> list[dict]:
        out: list[dict] = []
        for state in self._manager.monitors():
            identity = state.identity
            out.append({
                "displayId": identity.display_id,
                "name": identity.label,
                "model": identity.model,
                "manufacturer": identity.manufacturer_name or identity.manufacturer,
                "connector": identity.connector,
                "isBenq": identity.is_benq,
                "online": state.online,
                "backend": state.backend,
                "brightness": state.brightness.percent if state.brightness.supported else 0,
                "brightnessSupported": "brightness" in state.capabilities.capabilities,
                "volume": state.volume.percent if state.volume.supported else 0,
                "volumeSupported": "volume" in state.capabilities.capabilities,
                "muted": state.mute.supported and state.mute.current == 1,
                "colorMode": (state.color_mode.current & 0xFFFF) if state.color_mode.supported else -1,
                "colorModeSupported": "color_mode" in state.capabilities.capabilities,
                "widthMm": identity.width_mm,
                "heightMm": identity.height_mm,
                "serial": identity.serial,
                "firmware": state.firmware.current if state.firmware.supported else 0,
                "capabilities": sorted(state.capabilities.capabilities),
                "probed": state.probed,
                "error": state.error,
                "backlight": state.backlight,
                "ambientSupported": state.ambient_light.supported,
                "ambientRaw": state.ambient_light.current if state.ambient_light.supported else -1,
            })
        self._monitors_cache = out
        return out

    @Property("QVariantList", notify=monitorsChanged)
    def monitors(self) -> list:
        return self._monitors_cache

    @Property(str, notify=selectedMonitorChanged)
    def selectedDisplayId(self) -> str:
        return self._selected

    @selectedDisplayId.setter
    def selectedDisplayId(self, value: str) -> None:
        if value != self._selected:
            self._selected = value
            self.selectedMonitorChanged.emit()
            self.monitorsChanged.emit()

    @Property(str, notify=selectedMonitorChanged)
    def selectedMonitorName(self) -> str:
        for entry in self.monitors:
            if entry["displayId"] == self._selected:
                return entry["name"]
        return ""

    @Property("QVariantMap", notify=monitorsChanged)
    def selectedMonitor(self) -> dict:
        for entry in self.monitors:
            if entry["displayId"] == self._selected:
                return entry
        entries = self.monitors
        return entries[0] if entries else {}

    @Property("QVariantList", notify=monitorsChanged)
    def pictureModes(self) -> list:
        """Picture modes the *selected* monitor supports over VCP 0xDC.

        The list comes from a verified per-model entry where one exists,
        otherwise from the panel's own capability string, so it shows the modes
        that model actually accepts rather than a generic guess.  Each entry is
        ``{"value": <full 16-bit int>, "label": <str>}``.
        """
        state = self._manager.monitor(self._selected)
        if state is None:
            return []
        codes = list(state.color_modes)
        if not codes:
            if not state.probed:
                # Still scanning, and there is nothing verified to show yet:
                # offering a guess here would just flicker.
                return []
            codes = list(mccs.DEFAULT_COLOR_MODES)
        return [{"value": int(code), "label": mccs.color_mode_name(code)}
                for code in codes]

    @Slot()
    def _on_ddc_changed(self) -> None:
        """Worker callback: cached state changed, refresh the UI bindings."""
        states = self._manager.monitors()
        if not states:
            if self._selected:
                self._selected = ""
                self.selectedMonitorChanged.emit()
        elif not self._selected or self._manager.monitor(self._selected) is None:
            self._selected = states[0].identity.display_id
            self.selectedMonitorChanged.emit()
        self._rebuild_monitors_cache()
        self.monitorsChanged.emit()
        self._process_auto_light()

    @Slot()
    def refreshMonitors(self) -> None:
        """Request a fresh scan; capability strings are re-read as well."""
        self._refreshDdc.emit(True)

    @Slot(str, int)
    def setBrightness(self, display_id: str, percent: int) -> None:
        if self._cfg.auto_light.enabled:
            self._auto_light.pause(self._now(), 600.0)
            self._auto_light_was_paused = True
            self.autoLightChanged.emit()
        self._requestBrightness.emit(display_id, int(percent))

    @Slot(str, int)
    def setVolume(self, display_id: str, percent: int) -> None:
        self._requestVolume.emit(display_id, int(percent))

    @Slot(str, bool)
    def setMuted(self, display_id: str, muted: bool) -> None:
        self._requestMute.emit(display_id, bool(muted))

    @Slot(str, int)
    def setColorMode(self, display_id: str, mode: int) -> None:
        self._requestColorMode.emit(display_id, int(mode))

    # ------------------------------------------------------------------
    # software effects
    # ------------------------------------------------------------------
    def _set_effect(self, field: str, value) -> None:
        setattr(self._cfg.effects, field, value)
        if field == "night_light_enabled" and not value and self._active_quick_mode == "night":
            self._active_quick_mode = ""
        self._apply_effects()
        self._queue_save()
        self.effectsChanged.emit()

    def _effective_warmth_temperature(self) -> float | None:
        temps: list[float] = []
        if self._cfg.circadian.enabled:
            temps.append(float(self._circadian.state_at(datetime.now()).temperature))
        if (self._cfg.auto_light.enabled and self._auto_light_temp is not None
                and self._auto_light_temp < 6450):
            temps.append(float(self._auto_light_temp))
        if not temps:
            return None
        return min(temps)

    def _apply_effects(self) -> None:
        extra_temp = self._effective_warmth_temperature()
        if extra_temp is not None and self._cfg.effects.night_light_enabled:
            # Avoid double-stacking two Kelvin blackbody curves (squaring G & B).
            extra_temp = None
        self._effects.update_settings(self._cfg.effects, extra_temp)
        if self._effects.available:
            # Real colour control: Hyprland CTM or X11 gamma ramps.
            self._effects_mode = self._effects.controller_name
            self._screen_overlay_visible = False
            self._screen_overlay_color = "#00000000"
            self._effects.apply()
        else:
            # Last resort: a translucent full-screen wash (unreliable on
            # compositors without layer-shell; real backends are preferred).
            self._effects_mode = "overlay"
            rgba = overlay_rgba_string(self._cfg.effects, extra_temp)
            self._screen_overlay_color = rgba
            self._screen_overlay_visible = rgba != "#00000000"
        self.effectsAvailabilityChanged.emit()
        self.effectsChanged.emit()

    @Property(bool, notify=effectsChanged)
    def screenOverlayVisible(self) -> bool:
        return self._screen_overlay_visible

    @Property(str, notify=effectsChanged)
    def screenOverlayColor(self) -> str:
        return self._screen_overlay_color

    @Property(str, notify=effectsChanged)
    def effectsMode(self) -> str:
        return self._effects_mode

    nightLightEnabled = Property(bool,
        lambda self: self._cfg.effects.night_light_enabled,
        lambda self, v: self._set_effect("night_light_enabled", bool(v)),
        notify=effectsChanged)
    nightLightTemperature = Property(int,
        lambda self: self._cfg.effects.night_light_temperature,
        lambda self, v: self._set_effect("night_light_temperature", max(1000, min(10000, int(v)))),
        notify=effectsChanged)
    nightLightStrength = Property(int,
        lambda self: self._cfg.effects.night_light_strength,
        lambda self, v: self._set_effect("night_light_strength", max(0, min(100, int(v)))),
        notify=effectsChanged)
    lowBlueLightEnabled = Property(bool,
        lambda self: self._cfg.effects.low_blue_light_enabled,
        lambda self, v: self._set_effect("low_blue_light_enabled", bool(v)),
        notify=effectsChanged)
    lowBlueLightLevel = Property(int,
        lambda self: self._cfg.effects.low_blue_light_level,
        lambda self, v: self._set_effect("low_blue_light_level", max(0, min(100, int(v)))),
        notify=effectsChanged)
    softwareDimmingEnabled = Property(bool,
        lambda self: self._cfg.effects.software_dimming_enabled,
        lambda self, v: self._set_effect("software_dimming_enabled", bool(v)),
        notify=effectsChanged)
    softwareDimmingLevel = Property(int,
        lambda self: self._cfg.effects.software_dimming_level,
        lambda self, v: self._set_effect("software_dimming_level", max(5, min(100, int(v)))),
        notify=effectsChanged)
    warmTintEnabled = Property(bool,
        lambda self: self._cfg.effects.warm_tint_enabled,
        lambda self, v: self._set_effect("warm_tint_enabled", bool(v)),
        notify=effectsChanged)
    warmTintStrength = Property(int,
        lambda self: self._cfg.effects.warm_tint_strength,
        lambda self, v: self._set_effect("warm_tint_strength", max(0, min(100, int(v)))),
        notify=effectsChanged)
    def _apply_mode_hardware(self, kind: str, enabled: bool, strength: int) -> None:
        state = self._manager.monitor(self._selected)
        if state is None:
            states = self._manager.monitors()
            state = states[0] if states else None
        if state is None or not state.online:
            return
        did = state.identity.display_id
        factor = max(0, min(100, int(strength))) / 100.0
        if not enabled:
            self._requestContrast.emit(did, 50)
            self._requestSaturation.emit(did, 50)
            return
        if kind == "coding":
            # BenQ's Coding preset already adjusts the panel curve, so keep
            # DDC/CI nudges conservative to avoid glare or black crush.
            self._requestContrast.emit(did, round(50 + 6 * factor))
            self._requestSaturation.emit(did, round(50 + 3 * factor))
        elif kind == "game":
            self._requestContrast.emit(did, round(50 + 6 * factor))
            self._requestSaturation.emit(did, round(50 + 10 * factor))

    def _set_coding_mode(self, enabled: bool) -> None:
        self._cfg.effects.coding_mode_enabled = enabled
        if enabled:
            self._cfg.effects.game_mode_enabled = False
        self._apply_mode_hardware("coding", enabled, self._cfg.effects.coding_mode_strength)
        self._apply_effects()
        self._queue_save()
        self.effectsChanged.emit()

    def _set_coding_strength(self, strength: int) -> None:
        val = max(0, min(100, int(strength)))
        self._cfg.effects.coding_mode_strength = val
        if self._cfg.effects.coding_mode_enabled:
            self._apply_mode_hardware("coding", True, val)
        self._apply_effects()
        self._queue_save()
        self.effectsChanged.emit()

    def _set_game_mode(self, enabled: bool) -> None:
        self._cfg.effects.game_mode_enabled = enabled
        if enabled:
            self._cfg.effects.coding_mode_enabled = False
        self._apply_mode_hardware("game", enabled, self._cfg.effects.game_mode_strength)
        self._apply_effects()
        self._queue_save()
        self.effectsChanged.emit()

    def _set_game_strength(self, strength: int) -> None:
        val = max(0, min(100, int(strength)))
        self._cfg.effects.game_mode_strength = val
        if self._cfg.effects.game_mode_enabled:
            self._apply_mode_hardware("game", True, val)
        self._apply_effects()
        self._queue_save()
        self.effectsChanged.emit()

    clearTypeEnabled = Property(bool,
        lambda self: self._cfg.effects.cleartype_enabled,
        lambda self, v: self._set_effect("cleartype_enabled", bool(v)),
        notify=effectsChanged)
    codingModeEnabled = Property(bool,
        lambda self: self._cfg.effects.coding_mode_enabled,
        lambda self, v: self._set_coding_mode(bool(v)),
        notify=effectsChanged)
    codingModeStrength = Property(int,
        lambda self: self._cfg.effects.coding_mode_strength,
        lambda self, v: self._set_coding_strength(int(v)),
        notify=effectsChanged)
    gameModeEnabled = Property(bool,
        lambda self: self._cfg.effects.game_mode_enabled,
        lambda self, v: self._set_game_mode(bool(v)),
        notify=effectsChanged)
    gameModeStrength = Property(int,
        lambda self: self._cfg.effects.game_mode_strength,
        lambda self, v: self._set_game_strength(int(v)),
        notify=effectsChanged)
    colorWeaknessEnabled = Property(bool,
        lambda self: self._cfg.effects.color_weakness_enabled,
        lambda self, v: self._set_effect("color_weakness_enabled", bool(v)),
        notify=effectsChanged)
    colorWeaknessStrength = Property(int,
        lambda self: self._cfg.effects.color_weakness_strength,
        lambda self, v: self._set_effect("color_weakness_strength", max(0, min(100, int(v)))),
        notify=effectsChanged)

    @Slot()
    def resetEffects(self) -> None:
        was_hw = (self._cfg.effects.coding_mode_enabled
                  or self._cfg.effects.game_mode_enabled)
        self._cfg.effects.night_light_enabled = False
        self._cfg.effects.low_blue_light_enabled = False
        self._cfg.effects.software_dimming_enabled = False
        self._cfg.effects.warm_tint_enabled = False
        self._cfg.effects.cleartype_enabled = False
        self._cfg.effects.coding_mode_enabled = False
        self._cfg.effects.game_mode_enabled = False
        self._cfg.effects.color_weakness_enabled = False
        if was_hw:
            self._apply_mode_hardware("coding", False, 0)
        self._set_effect("night_light_enabled", False)
        self._queue_save()
        self.effectsChanged.emit()

    # ------------------------------------------------------------------
    # circadian
    # ------------------------------------------------------------------
    def _set_circadian(self, field: str, value) -> None:
        setattr(self._cfg.circadian, field, value)
        self._circadian.update_settings(self._cfg.circadian)
        self._queue_save()
        self._update_circadian()
        self.circadianChanged.emit()

    circadianEnabled = Property(bool,
        lambda self: self._cfg.circadian.enabled,
        lambda self, v: self._set_circadian("enabled", bool(v)),
        notify=circadianChanged)
    circadianDayTemperature = Property(int,
        lambda self: self._cfg.circadian.day_temperature,
        lambda self, v: self._set_circadian("day_temperature", max(3000, min(10000, int(v)))),
        notify=circadianChanged)
    circadianNightTemperature = Property(int,
        lambda self: self._cfg.circadian.night_temperature,
        lambda self, v: self._set_circadian("night_temperature", max(2000, min(7000, int(v)))),
        notify=circadianChanged)
    circadianSunrise = Property(str,
        lambda self: self._cfg.circadian.sunrise,
        lambda self, v: self._set_circadian("sunrise", str(v)),
        notify=circadianChanged)
    circadianSunset = Property(str,
        lambda self: self._cfg.circadian.sunset,
        lambda self, v: self._set_circadian("sunset", str(v)),
        notify=circadianChanged)
    circadianTransitionMinutes = Property(int,
        lambda self: self._cfg.circadian.transition_minutes,
        lambda self, v: self._set_circadian("transition_minutes", max(1, min(240, int(v)))),
        notify=circadianChanged)
    circadianUseLocation = Property(bool,
        lambda self: self._cfg.circadian.use_location,
        lambda self, v: self._set_circadian("use_location", bool(v)),
        notify=circadianChanged)

    @Property(int, notify=circadianChanged)
    def circadianCurrentTemperature(self) -> int:
        return self._circadian_temp

    @Property(str, notify=circadianChanged)
    def circadianPhase(self) -> str:
        return self._circadian_phase

    def _update_circadian(self) -> None:
        if not self._cfg.circadian.enabled:
            return
        state = self._circadian.state_at(datetime.now())
        self._circadian_temp = int(state.temperature)
        self._circadian_phase = state.phase
        self._apply_effects()
        self.circadianChanged.emit()

    # ------------------------------------------------------------------
    # ambient light (brightness + colour temperature only, never modes)
    # ------------------------------------------------------------------
    def _set_auto_light(self, field: str, value) -> None:
        setattr(self._cfg.auto_light, field, value)
        # Keep min <= max consistent.
        al = self._cfg.auto_light
        if field == "min_brightness" and al.min_brightness > al.max_brightness:
            al.max_brightness = al.min_brightness
        elif field == "max_brightness" and al.max_brightness < al.min_brightness:
            al.min_brightness = al.max_brightness
        elif field == "min_temperature" and al.min_temperature > al.max_temperature:
            al.max_temperature = al.min_temperature
        elif field == "max_temperature" and al.max_temperature < al.min_temperature:
            al.min_temperature = al.max_temperature

        self._auto_light.update_settings(al)
        if field == "enabled":
            self._auto_light.reset()
            self._auto_light_temp = None
            self._auto_light_was_paused = False
            self._setAmbientPolling.emit(bool(value))
            if value:
                self._process_auto_light()
            else:
                self._apply_effects()
        elif al.enabled:
            self._auto_light.resume()
            self._auto_light_was_paused = False
            self._process_auto_light()
        self._queue_save()
        self.autoLightChanged.emit()

    def _process_auto_light(self) -> None:
        if not self._cfg.auto_light.enabled:
            return
        state = self._manager.monitor(self._selected) or next(
            (s for s in self._manager.monitors() if s.online), None)
        if state is None or not state.online or not state.ambient_light.supported:
            return
        raw = int(state.ambient_light.current)
        update = self._auto_light.feed(raw, self._now())
        if update is None:
            return
        changed = (raw != self._auto_light_sensor
                   or update.target_brightness != self._auto_light_target_brightness
                   or update.target_temperature != self._auto_light_target_temp)
        self._auto_light_sensor = raw
        self._auto_light_target_brightness = update.target_brightness
        self._auto_light_target_temp = update.target_temperature
        if update.apply_brightness is not None:
            self._requestBrightness.emit(state.identity.display_id,
                                         update.apply_brightness)
        if update.apply_temperature is not None:
            self._auto_light_temp = update.apply_temperature
            self._apply_effects()
        if changed or update.apply_brightness is not None or update.apply_temperature is not None:
            self.autoLightChanged.emit()

    @Slot()
    def resumeAutoLight(self) -> None:
        self._auto_light.resume()
        self._auto_light_was_paused = False
        self._process_auto_light()
        self.autoLightChanged.emit()

    autoLightEnabled = Property(bool,
        lambda self: self._cfg.auto_light.enabled,
        lambda self, v: self._set_auto_light("enabled", bool(v)),
        notify=autoLightChanged)
    autoLightMinBrightness = Property(int,
        lambda self: self._cfg.auto_light.min_brightness,
        lambda self, v: self._set_auto_light("min_brightness", max(0, min(100, int(v)))),
        notify=autoLightChanged)
    autoLightMaxBrightness = Property(int,
        lambda self: self._cfg.auto_light.max_brightness,
        lambda self, v: self._set_auto_light("max_brightness", max(0, min(100, int(v)))),
        notify=autoLightChanged)
    autoLightMinTemperature = Property(int,
        lambda self: self._cfg.auto_light.min_temperature,
        lambda self, v: self._set_auto_light("min_temperature", max(2000, min(6500, int(v)))),
        notify=autoLightChanged)
    autoLightMaxTemperature = Property(int,
        lambda self: self._cfg.auto_light.max_temperature,
        lambda self, v: self._set_auto_light("max_temperature", max(2000, min(6500, int(v)))),
        notify=autoLightChanged)
    autoLightSensorMax = Property(int,
        lambda self: self._cfg.auto_light.sensor_max,
        lambda self, v: self._set_auto_light("sensor_max", max(5, min(200, int(v)))),
        notify=autoLightChanged)

    @Property(int, notify=autoLightChanged)
    def autoLightSensor(self) -> int:
        return self._auto_light_sensor

    @Property(int, notify=autoLightChanged)
    def autoLightTargetBrightness(self) -> int:
        return self._auto_light_target_brightness

    @Property(int, notify=autoLightChanged)
    def autoLightTargetTemperature(self) -> int:
        return self._auto_light_target_temp

    @Property(bool, notify=autoLightChanged)
    def autoLightPaused(self) -> bool:
        return self._cfg.auto_light.enabled and self._auto_light.is_paused(self._now())

    @Property(int, notify=autoLightChanged)
    def autoLightPausedMinutes(self) -> int:
        if not self._cfg.auto_light.enabled:
            return 0
        rem = self._auto_light.paused_remaining(self._now())
        return (rem + 59) // 60 if rem > 0 else 0

    # ------------------------------------------------------------------
    # timers
    # ------------------------------------------------------------------
    def _on_timer_event(self, kind: str, name: str, state) -> None:
        if kind == "twenty":
            self._twenty_state = state
        else:
            self._pomodoro_state = state
        if name in ("break_start", "long_break_start"):
            self._overlay_visible = self._cfg.timers.show_break_overlay
            self._overlay_kind = kind
            self._overlay_title = ("Look 20 feet away" if kind == "twenty"
                                   else "Take a break")
            self.breakStarted.emit(kind)
        elif name == "break_end":
            if self._overlay_kind == kind:
                self._overlay_visible = False
            self.breakEnded.emit(kind)
        self.timerChanged.emit(kind)

    def _ensure_timers(self) -> None:
        if self._twenty is None:
            self._twenty = make_twenty(
                self._cfg.timers,
                on_event=lambda name, state: self._on_timer_event("twenty", name, state))
        if self._pomodoro is None:
            self._pomodoro = make_pomodoro(
                self._cfg.timers,
                on_event=lambda name, state: self._on_timer_event("pomodoro", name, state))

    def _rebuild_timers(self) -> None:
        was_twenty = self._twenty is not None and self._twenty.state(self._now()).running
        was_pomodoro = self._pomodoro is not None and self._pomodoro.state(self._now()).running
        self._ensure_timers()
        self._twenty = make_twenty(
            self._cfg.timers,
            on_event=lambda name, state: self._on_timer_event("twenty", name, state))
        self._pomodoro = make_pomodoro(
            self._cfg.timers,
            on_event=lambda name, state: self._on_timer_event("pomodoro", name, state))
        if was_twenty:
            self._twenty.start(self._now())
        if was_pomodoro:
            self._pomodoro.start(self._now())

    @Slot(bool)
    def setTwentyEnabled(self, enabled: bool) -> None:
        self._ensure_timers()
        if enabled:
            self._twenty.start(self._now())
        else:
            self._twenty.stop(self._now())
            self._overlay_visible = False
        self._cfg.timers.twenty_enabled = enabled
        self._queue_save()
        self.timerChanged.emit("twenty")

    @Slot(int)
    def setTwentyWorkMinutes(self, minutes: int) -> None:
        self._cfg.timers.twenty_work_minutes = max(1, min(120, int(minutes)))
        self._rebuild_timers()
        self._queue_save()
        self.timerChanged.emit("twenty")

    @Slot(int)
    def setTwentyBreakSeconds(self, seconds: int) -> None:
        self._cfg.timers.twenty_break_seconds = max(5, min(300, int(seconds)))
        self._rebuild_timers()
        self._queue_save()
        self.timerChanged.emit("twenty")

    @Slot()
    def toggleTwenty(self) -> None:
        self._ensure_timers()
        self._twenty.toggle(self._now())
        self.timerChanged.emit("twenty")

    @Slot()
    def stopTwenty(self) -> None:
        self._ensure_timers()
        self._twenty.stop(self._now())
        self._overlay_visible = False
        self.timerChanged.emit("twenty")

    @Slot()
    def skipTwenty(self) -> None:
        self._ensure_timers()
        self._twenty.skip(self._now())
        self.timerChanged.emit("twenty")

    @Slot(bool)
    def setPomodoroEnabled(self, enabled: bool) -> None:
        self._ensure_timers()
        if enabled:
            self._pomodoro.start(self._now())
        else:
            self._pomodoro.stop(self._now())
            self._overlay_visible = False
        self._cfg.timers.pomodoro_enabled = enabled
        self._queue_save()
        self.timerChanged.emit("pomodoro")

    @Slot(int)
    def setPomodoroWorkMinutes(self, minutes: int) -> None:
        self._cfg.timers.pomodoro_work_minutes = max(1, min(180, int(minutes)))
        self._rebuild_timers()
        self._queue_save()
        self.timerChanged.emit("pomodoro")

    @Slot(int)
    def setPomodoroShortBreakMinutes(self, minutes: int) -> None:
        self._cfg.timers.pomodoro_short_break_minutes = max(1, min(60, int(minutes)))
        self._rebuild_timers()
        self._queue_save()
        self.timerChanged.emit("pomodoro")

    @Slot(int)
    def setPomodoroLongBreakMinutes(self, minutes: int) -> None:
        self._cfg.timers.pomodoro_long_break_minutes = max(1, min(120, int(minutes)))
        self._rebuild_timers()
        self._queue_save()
        self.timerChanged.emit("pomodoro")

    @Slot(int)
    def setPomodoroCycles(self, cycles: int) -> None:
        self._cfg.timers.pomodoro_cycles_before_long = max(1, min(12, int(cycles)))
        self._rebuild_timers()
        self._queue_save()
        self.timerChanged.emit("pomodoro")

    @Slot(bool)
    def setPomodoroAutoStart(self, enabled: bool) -> None:
        self._cfg.timers.auto_start_next = bool(enabled)
        self._queue_save()
        self.timerChanged.emit("pomodoro")
        self.configChanged.emit()

    # Read/write views of the timer configuration (used by the QML sliders).
    twentyWorkMinutes = Property(int,
        lambda self: self._cfg.timers.twenty_work_minutes,
        lambda self, v: self.setTwentyWorkMinutes(int(v)),
        notify=timerChanged)
    twentyBreakSeconds = Property(int,
        lambda self: self._cfg.timers.twenty_break_seconds,
        lambda self, v: self.setTwentyBreakSeconds(int(v)),
        notify=timerChanged)
    pomodoroWorkMinutes = Property(int,
        lambda self: self._cfg.timers.pomodoro_work_minutes,
        lambda self, v: self.setPomodoroWorkMinutes(int(v)),
        notify=timerChanged)
    pomodoroShortBreakMinutes = Property(int,
        lambda self: self._cfg.timers.pomodoro_short_break_minutes,
        lambda self, v: self.setPomodoroShortBreakMinutes(int(v)),
        notify=timerChanged)
    pomodoroLongBreakMinutes = Property(int,
        lambda self: self._cfg.timers.pomodoro_long_break_minutes,
        lambda self, v: self.setPomodoroLongBreakMinutes(int(v)),
        notify=timerChanged)
    pomodoroCyclesBeforeLong = Property(int,
        lambda self: self._cfg.timers.pomodoro_cycles_before_long,
        lambda self, v: self.setPomodoroCycles(int(v)),
        notify=timerChanged)
    pomodoroAutoStart = Property(bool,
        lambda self: self._cfg.timers.auto_start_next,
        lambda self, v: self.setPomodoroAutoStart(bool(v)),
        notify=timerChanged)

    @Slot()
    def togglePomodoro(self) -> None:
        self._ensure_timers()
        self._pomodoro.toggle(self._now())
        self.timerChanged.emit("pomodoro")

    @Slot()
    def stopPomodoro(self) -> None:
        self._ensure_timers()
        self._pomodoro.stop(self._now())
        self._overlay_visible = False
        self.timerChanged.emit("pomodoro")

    @Slot()
    def skipPomodoro(self) -> None:
        self._ensure_timers()
        self._pomodoro.skip(self._now())
        self.timerChanged.emit("pomodoro")

    @Property(bool, notify=timerChanged)
    def twentyRunning(self) -> bool:
        self._ensure_timers()
        return self._twenty.state(self._now()).running

    @Property(bool, notify=timerChanged)
    def twentyPaused(self) -> bool:
        self._ensure_timers()
        return self._twenty.state(self._now()).paused

    @Property(str, notify=timerChanged)
    def twentyPhase(self) -> str:
        self._ensure_timers()
        return self._twenty.state(self._now()).phase

    @Property(int, notify=timerChanged)
    def twentyRemaining(self) -> int:
        self._ensure_timers()
        return int(self._twenty.remaining(self._now()))

    @Property(float, notify=timerChanged)
    def twentyProgress(self) -> float:
        self._ensure_timers()
        return self._twenty.state(self._now()).progress

    @Property(int, notify=timerChanged)
    def twentyCycles(self) -> int:
        self._ensure_timers()
        return self._twenty.state(self._now()).cycles

    @Property(bool, notify=timerChanged)
    def pomodoroRunning(self) -> bool:
        self._ensure_timers()
        return self._pomodoro.state(self._now()).running

    @Property(bool, notify=timerChanged)
    def pomodoroPaused(self) -> bool:
        self._ensure_timers()
        return self._pomodoro.state(self._now()).paused

    @Property(str, notify=timerChanged)
    def pomodoroPhase(self) -> str:
        self._ensure_timers()
        return self._pomodoro.state(self._now()).phase

    @Property(int, notify=timerChanged)
    def pomodoroRemaining(self) -> int:
        self._ensure_timers()
        return int(self._pomodoro.remaining(self._now()))

    @Property(float, notify=timerChanged)
    def pomodoroProgress(self) -> float:
        self._ensure_timers()
        return self._pomodoro.state(self._now()).progress

    @Property(int, notify=timerChanged)
    def pomodoroCycles(self) -> int:
        self._ensure_timers()
        return self._pomodoro.state(self._now()).cycles

    # ------------------------------------------------------------------
    # reminders
    # ------------------------------------------------------------------
    def _set_reminder(self, field: str, value, notify_extra=None) -> None:
        setattr(self._cfg.reminders, field, value)
        self._reminders.configure(self._cfg.reminders, self._now())
        self._queue_save()
        self.configChanged.emit()
        if notify_extra:
            notify_extra.emit()

    breakReminderEnabled = Property(bool,
        lambda self: self._cfg.reminders.break_reminder_enabled,
        lambda self, v: self._set_reminder("break_reminder_enabled", bool(v)),
        notify=configChanged)
    breakIntervalMinutes = Property(int,
        lambda self: self._cfg.reminders.break_interval_minutes,
        lambda self, v: self._set_reminder("break_interval_minutes", max(5, min(240, int(v)))),
        notify=configChanged)
    lowLightReminderEnabled = Property(bool,
        lambda self: self._cfg.reminders.low_light_reminder_enabled,
        lambda self, v: self._set_reminder("low_light_reminder_enabled", bool(v)),
        notify=configChanged)
    lowLightThreshold = Property(int,
        lambda self: self._cfg.reminders.low_light_threshold_lux,
        lambda self, v: self._set_reminder("low_light_threshold_lux", max(0, min(2000, int(v)))),
        notify=configChanged)
    distanceReminderEnabled = Property(bool,
        lambda self: self._cfg.reminders.distance_reminder_enabled,
        lambda self, v: self._set_reminder("distance_reminder_enabled", bool(v)),
        notify=configChanged)
    distanceCm = Property(int,
        lambda self: self._cfg.reminders.distance_cm,
        lambda self, v: self._set_reminder("distance_cm", max(30, min(120, int(v)))),
        notify=configChanged)
    postureReminderEnabled = Property(bool,
        lambda self: self._cfg.reminders.posture_reminder_enabled,
        lambda self, v: self._set_reminder("posture_reminder_enabled", bool(v)),
        notify=configChanged)

    @Slot(str)
    def snoozeReminder(self, kind: str) -> None:
        self._reminders.snooze(kind, self._now(), 10)
        self._overlay_visible = False
        self.reportChanged.emit()

    @Slot(str, str, str)
    def _emit_reminder(self, kind: str, title: str, message: str) -> None:
        self.reminderTriggered.emit(kind, title, message)

    # ------------------------------------------------------------------
    # report
    # ------------------------------------------------------------------
    @Property(bool,
        lambda self: self._cfg.report.enabled,
        lambda self, v: self._set_report("enabled", bool(v)),
        notify=configChanged)
    def reportEnabled(self) -> bool:
        return self._cfg.report.enabled

    dailyGoalMinutes = Property(int,
        lambda self: self._cfg.report.daily_goal_minutes,
        lambda self, v: self._set_report("daily_goal_minutes", max(30, min(1440, int(v)))),
        notify=configChanged)

    reportRetentionDays = Property(int,
        lambda self: self._cfg.report.retention_days,
        lambda self, v: self._set_report("retention_days", max(7, min(365, int(v)))),
        notify=configChanged)

    def _set_report(self, field: str, value) -> None:
        setattr(self._cfg.report, field, value)
        if field == "daily_goal_minutes":
            self._report.daily_goal_minutes = value
        elif field == "retention_days":
            self._report.retention_days = value
        self._queue_save()
        self.configChanged.emit()
        self.reportChanged.emit()

    @Property(int, notify=reportChanged)
    def todayMinutes(self) -> int:
        return self._report.today().total_minutes

    @Property(int, notify=reportChanged)
    def todayBreaks(self) -> int:
        return self._report.today().breaks

    @Property(int, notify=reportChanged)
    def todaySessions(self) -> int:
        return self._report.today().sessions

    @Property(int, notify=reportChanged)
    def todayStretchMinutes(self) -> int:
        return self._report.today().longest_stretch_minutes

    @Property(int, notify=reportChanged)
    def goalPercent(self) -> int:
        return self._report.stats()["goal_percent"]

    @Property(int, notify=reportChanged)
    def weekMinutes(self) -> int:
        return self._report.stats()["week_minutes"]

    @Property(int, notify=reportChanged)
    def weekAverageMinutes(self) -> int:
        return self._report.stats()["week_average_minutes"]

    @Property("QVariantList", notify=reportChanged)
    def weekData(self) -> list:
        return self._report.stats()["week"]

    @Property("QVariantList", notify=reportChanged)
    def runningApps(self) -> list:
        return self._running_apps

    @Property("QVariantList", notify=reportChanged)
    def dailyAppUsage(self) -> list:
        return self._daily_app_usage

    @Property(str, constant=True)
    def appUsageFilePath(self) -> str:
        return str(state_dir() / "app_usage.json")

    def _get_tm_active(self) -> bool:
        return self._tm_active

    def _set_tm_active(self, active: bool) -> None:
        val = bool(active)
        if val == self._tm_active:
            return
        self._tm_active = val
        if val:
            self._sample_system(record_stats=True)
            self._tm_timer.start()
        else:
            self._tm_timer.stop()
        self.taskManagerChanged.emit()

    taskManagerActive = Property(bool, _get_tm_active, _set_tm_active,
                                 notify=taskManagerChanged)

    def _get_tm_interval_ms(self) -> int:
        return self._tm_interval_ms

    def _set_tm_interval_ms(self, ms: int) -> None:
        clamped = max(250, min(5000, int(ms)))
        if clamped == self._tm_interval_ms:
            return
        self._tm_interval_ms = clamped
        self._tm_timer.setInterval(clamped)
        self.taskManagerChanged.emit()

    taskManagerIntervalMs = Property(int, _get_tm_interval_ms, _set_tm_interval_ms,
                                     notify=taskManagerChanged)

    @Property("QVariantMap", notify=taskManagerChanged)
    def systemSummary(self) -> dict:
        return self._system_summary

    @Property("QVariantList", notify=taskManagerChanged)
    def processList(self) -> list:
        return self._process_list

    def _get_selected_app_name(self) -> str:
        return self._selected_app_name

    def _set_selected_app_name(self, name: str) -> None:
        clean = (name or "").strip()
        if clean != self._selected_app_name:
            self._selected_app_name = clean
            self.selectedAppChanged.emit()

    selectedAppName = Property(str, _get_selected_app_name, _set_selected_app_name,
                               notify=selectedAppChanged)

    @Property("QVariantMap", notify=selectedAppChanged)
    def selectedAppDetail(self) -> dict:
        if not self._selected_app_name:
            return {}
        return self._app_usage.app_detail(self._selected_app_name, self._selected_app_day)

    @Property(str, notify=selectedDayChanged)
    def selectedDay(self) -> str:
        return self._selected_day

    @Property("QVariantMap", notify=reportChanged)
    def weekTopApps(self) -> dict:
        out: dict[str, dict] = {}
        for entry in self._report.stats()["week"]:
            day = entry["day"]
            top = self._app_usage.most_used_app_for_day(day)
            if top:
                out[day] = top
        return out

    @Property("QVariantMap", notify=selectedDayChanged)
    def dayDetailData(self) -> dict:
        day = self._selected_day
        if not day:
            return {}
        week_entries = self._report.stats()["week"]
        day_keys = [r["day"] for r in week_entries]
        if day not in day_keys:
            day_keys.append(day)
            day_keys.sort()
        idx = day_keys.index(day)
        prev_day = day_keys[idx - 1] if idx > 0 else ""
        next_day = day_keys[idx + 1] if idx + 1 < len(day_keys) else ""

        rec = self._report.day(day)
        apps = self._app_usage.apps_for_day(day, uptime_seconds=rec.active_seconds)
        user_apps = [a for a in apps if a.get("category") == "app"]
        most_used = user_apps[0] if user_apps else (apps[0] if apps else {})
        today_iso = datetime.now().date().isoformat()
        return {
            "day": day,
            "is_today": day == today_iso,
            "uptime_minutes": rec.total_minutes,
            "breaks": rec.breaks,
            "sessions": rec.sessions,
            "stretch_minutes": rec.longest_stretch_minutes,
            "app_count": len(apps),
            "user_app_count": len(user_apps),
            "most_used_app": most_used,
            "apps": apps,
            "days": day_keys,
            "has_prev": bool(prev_day),
            "prev_day": prev_day,
            "has_next": bool(next_day),
            "next_day": next_day,
        }

    @Slot(str)
    def openDayDetail(self, day: str) -> None:
        clean = (day or "").strip()
        if not clean:
            return
        self._selected_day = clean
        self.selectedDayChanged.emit()

    @Slot()
    def closeDayDetail(self) -> None:
        if self._selected_day:
            self._selected_day = ""
            self.selectedDayChanged.emit()

    def _sample_system(self, record_stats: bool = True) -> None:
        now = self._now()
        self._last_sample_at = now
        summary, apps = self._sysmon.sample()
        self._app_usage.record_snapshot(apps, now, record_stats=record_stats)
        self._system_summary = summary
        self._process_list = apps
        self._daily_app_usage = self._app_usage.today_apps()
        self._running_apps = apps[:15]
        self.taskManagerChanged.emit()
        if self._selected_app_name:
            self.selectedAppChanged.emit()
        if self._selected_day:
            self.selectedDayChanged.emit()

    def _on_tm_tick(self) -> None:
        now = self._now()
        record = (now - self._last_stats_record_at) >= 1.0
        if record:
            self._last_stats_record_at = now
        self._sample_system(record_stats=record)
        if record:
            self.reportChanged.emit()

    @Slot()
    def refreshTaskManager(self) -> None:
        self._sample_system(record_stats=True)
        self.reportChanged.emit()

    @Slot(str)
    def openAppDetail(self, name: str) -> None:
        self._selected_app_name = (name or "").strip()
        self._selected_app_day = ""
        self.selectedAppChanged.emit()

    @Slot(str, str)
    def openAppDetailForDay(self, name: str, day: str) -> None:
        self._selected_app_name = (name or "").strip()
        self._selected_app_day = (day or "").strip()
        self.selectedAppChanged.emit()

    @Slot()
    def closeAppDetail(self) -> None:
        if self._selected_app_name:
            self._selected_app_name = ""
            self._selected_app_day = ""
            self.selectedAppChanged.emit()

    @Slot(str, bool, result=str)
    def endAppTask(self, name: str, force: bool = False) -> str:
        pids = self._app_usage.pids_for(name)
        if not pids:
            for entry in self._process_list:
                if entry.get("name") == name:
                    pids = list(entry.get("pids", []))
                    break
        if not pids:
            msg = f"{name} is already closed"
            self._set_status(msg)
            return msg
        ok, msg = end_processes(pids, force=bool(force))
        self._set_status(msg)
        # Re-sample shortly after signaling so UI reflects Closed/remaining state.
        QTimer.singleShot(500, self.refreshTaskManager)
        return msg if ok else f"Failed: {msg}"

    @Slot()
    def clearAppUsage(self) -> None:
        self._app_usage.clear_all()
        self._daily_app_usage = []
        self._selected_app_day = ""
        self.reportChanged.emit()
        self.selectedAppChanged.emit()
        self.selectedDayChanged.emit()

    @Slot()
    def clearReport(self) -> None:
        self._report.clear()
        self.reportChanged.emit()

    # ------------------------------------------------------------------
    # general
    # ------------------------------------------------------------------
    @Property(bool,
        lambda self: autostart_mod.is_enabled(),
        lambda self, v: self._set_autostart(bool(v)),
        notify=configChanged)
    def autostartEnabled(self) -> bool:
        return autostart_mod.is_enabled()

    def _set_autostart(self, enabled: bool) -> None:
        try:
            autostart_mod.set_enabled(enabled)
        except OSError as exc:
            self._set_status(f"could not change autostart: {exc}")
        self._cfg.general.autostart = enabled
        self._queue_save()
        self.configChanged.emit()

    @Property(str, notify=effectsChanged)
    def activeQuickMode(self) -> str:
        return self._active_quick_mode

    @Slot(str)
    def applyQuickMode(self, name: str) -> None:
        """Instant 1-click preset tailored for coding, gaming, night, or standard."""
        key = (name or "").strip().lower()
        eff = self._cfg.effects
        state = self._manager.monitor(self._selected)
        if state is None:
            states = self._manager.monitors()
            state = states[0] if states else None
        did = state.identity.display_id if (state is not None and state.online) else ""

        if key == "coding":
            eff.coding_mode_enabled = True
            eff.game_mode_enabled = False
            eff.night_light_enabled = False
            eff.low_blue_light_enabled = True
            eff.low_blue_light_level = 15
            eff.warm_tint_enabled = False
            eff.software_dimming_enabled = False
            # Do not stack cleartype gamma/contrast on top of coding_mode.
            eff.cleartype_enabled = False
            if did:
                self._requestColorMode.emit(did, int(mccs.ColorMode.CODING_SHC))
                self._apply_mode_hardware("coding", True, eff.coding_mode_strength)
        elif key == "gaming":
            eff.game_mode_enabled = True
            eff.coding_mode_enabled = False
            eff.night_light_enabled = False
            eff.low_blue_light_enabled = False
            eff.warm_tint_enabled = False
            eff.software_dimming_enabled = False
            eff.cleartype_enabled = False
            if did:
                self._requestColorMode.emit(did, int(mccs.ColorMode.GAME))
                self._apply_mode_hardware("game", True, eff.game_mode_strength)
        elif key == "night":
            eff.coding_mode_enabled = False
            eff.game_mode_enabled = False
            # Clean soft reading profile: Standard hardware mode (avoids BenQ
            # Care Mode's washed-out contrast), mild 3800 K warmth, crisp text
            # curve, and gentle 90% software dim.
            eff.night_light_enabled = True
            eff.night_light_temperature = 3800
            eff.night_light_strength = 100
            eff.low_blue_light_enabled = False
            eff.warm_tint_enabled = False
            eff.software_dimming_enabled = True
            eff.software_dimming_level = 90
            eff.cleartype_enabled = True
            if did:
                self._requestColorMode.emit(did, int(mccs.ColorMode.STANDARD))
                self._requestContrast.emit(did, 50)
                self._requestSaturation.emit(did, 50)
        elif key == "standard":
            eff.coding_mode_enabled = False
            eff.game_mode_enabled = False
            eff.night_light_enabled = False
            eff.low_blue_light_enabled = False
            eff.warm_tint_enabled = False
            eff.software_dimming_enabled = False
            eff.cleartype_enabled = False
            eff.color_weakness_enabled = False
            if did:
                self._requestColorMode.emit(did, int(mccs.ColorMode.STANDARD))
                self._apply_mode_hardware("coding", False, 0)
        else:
            return

        self._active_quick_mode = key
        self._apply_effects()
        self._queue_save()
        self.effectsChanged.emit()

    @Slot(int)
    def adjustBrightness(self, delta: int) -> None:
        """Adjust selected (or first online) monitor brightness by *delta*."""
        state = self._manager.monitor(self._selected)
        if state is None or not (state.online or state.backlight):
            state = next((s for s in self._manager.monitors()
                          if s.online or s.backlight), None)
        if state is None:
            return
        cur = state.brightness.percent if state.brightness.supported else 50
        self.setBrightness(state.identity.display_id, max(0, min(100, cur + int(delta))))

    def handle_cli_command(self, command: dict) -> dict:
        """Handle a fast JSON IPC hotkey command."""
        messages: list[str] = []
        if "brightness" in command:
            state = self._manager.monitor(self._selected) or next(
                (s for s in self._manager.monitors() if s.online or s.backlight), None)
            if state is None:
                return {"ok": False, "error": "no online monitor"}
            val = max(0, min(100, int(command["brightness"])))
            self.setBrightness(state.identity.display_id, val)
            messages.append(f"brightness={val}")
        elif "brightness_delta" in command:
            self.adjustBrightness(int(command["brightness_delta"]))
            messages.append(f"brightness_delta={command['brightness_delta']}")

        if "mode" in command:
            raw = str(command["mode"]).strip().lower()
            if raw in ("coding", "gaming", "night", "standard"):
                self.applyQuickMode(raw)
                messages.append(f"mode={raw}")
            elif raw == "game":
                self.applyQuickMode("gaming")
                messages.append("mode=gaming")
            else:
                state = self._manager.monitor(self._selected) or next(
                    (s for s in self._manager.monitors() if s.online), None)
                if state is None:
                    return {"ok": False, "error": "no online monitor"}
                mode_val = resolve_mode_value(raw, list(state.color_modes))
                if mode_val is None:
                    return {"ok": False, "error": f"unknown mode: {command['mode']}"}
                self.setColorMode(state.identity.display_id, mode_val)
                messages.append(f"mode={mccs.color_mode_name(mode_val)}")

        if command.get("toggle_night"):
            self._set_effect("night_light_enabled", not self._cfg.effects.night_light_enabled)
            messages.append(
                f"night_light={'on' if self._cfg.effects.night_light_enabled else 'off'}")

        if command.get("show"):
            self.showRequested.emit()
            messages.append("show")

        if command.get("status"):
            state = self._manager.monitor(self._selected) or next(
                (s for s in self._manager.monitors() if s.online or s.backlight), None)
            return {
                "ok": True,
                "running": True,
                "monitor": state.identity.label if state else "none",
                "brightness": state.brightness.percent
                if (state and state.brightness.supported) else -1,
                "quick_mode": self._active_quick_mode or "none",
                "color_mode": mccs.color_mode_name(state.color_mode.current)
                if (state and state.color_mode.supported) else "unknown",
                "night_light": bool(self._cfg.effects.night_light_enabled),
                "auto_light": bool(self._cfg.auto_light.enabled),
                "auto_light_sensor": self._auto_light_sensor,
                "auto_light_paused": self._auto_light.is_paused(self._now())
                if self._cfg.auto_light.enabled else False,
            }
        return {"ok": True, "message": ", ".join(messages) or "ok"}

    @Property(bool,
        lambda self: self._cfg.general.theme != "light",
        lambda self, v: self._set_general("theme", "dark" if v else "light"),
        notify=configChanged)
    def darkTheme(self) -> bool:
        return self._cfg.general.theme != "light"

    @Property(bool,
        lambda self: self._cfg.general.close_to_tray,
        lambda self, v: self._set_general("close_to_tray", bool(v)),
        notify=configChanged)
    def closeToTray(self) -> bool:
        return self._cfg.general.close_to_tray

    @Property(bool,
        lambda self: self._cfg.general.start_minimised,
        lambda self, v: self._set_general("start_minimised", bool(v)),
        notify=configChanged)
    def startMinimised(self) -> bool:
        return self._cfg.general.start_minimised

    @Property(bool,
        lambda self: self._cfg.general.telemetry,
        lambda self, v: self._set_general("telemetry", bool(v)),
        notify=configChanged)
    def telemetry(self) -> bool:
        return self._cfg.general.telemetry

    def _set_poll_interval_ms(self, value: int) -> None:
        self._cfg.ddc.poll_interval_ms = max(1000, min(30000, int(value)))
        self._apply_poll_interval()
        self._queue_save()
        self.configChanged.emit()

    pollIntervalMs = Property(int,
        lambda self: self._cfg.ddc.poll_interval_ms,
        _set_poll_interval_ms,
        notify=configChanged)

    @Property(str, constant=True)
    def configFilePath(self) -> str:
        return str(config_path())

    @Property(str, constant=True)
    def reportFilePath(self) -> str:
        return str(state_dir() / "screentime.json")

    def _set_general(self, field: str, value) -> None:
        setattr(self._cfg.general, field, value)
        self._queue_save()
        self.configChanged.emit()

    # ------------------------------------------------------------------
    # break overlay
    # ------------------------------------------------------------------
    @Property(bool, notify=timerChanged)
    def breakOverlayVisible(self) -> bool:
        return self._overlay_visible

    @Property(str, notify=timerChanged)
    def breakOverlayKind(self) -> str:
        return self._overlay_kind

    @Property(str, notify=timerChanged)
    def breakOverlayTitle(self) -> str:
        return self._overlay_title

    @Property(int, notify=timerChanged)
    def breakOverlayRemaining(self) -> int:
        self._ensure_timers()
        if self._overlay_kind == "twenty":
            return int(self._twenty.remaining(self._now()))
        if self._overlay_kind == "pomodoro":
            return int(self._pomodoro.remaining(self._now()))
        return 0

    @Slot()
    def dismissOverlay(self) -> None:
        self._overlay_visible = False
        self.timerChanged.emit("overlay")

    # ------------------------------------------------------------------
    # periodic tick
    # ------------------------------------------------------------------
    def _is_screen_active(self) -> bool:
        if not self._idle_tool:
            return True
        try:
            out = subprocess.run([self._idle_tool], capture_output=True, text=True,
                                 timeout=2, check=False).stdout.strip()
            return int(out) < 300_000  # idle < 5 min
        except (OSError, ValueError, subprocess.TimeoutExpired):
            return True

    def _tick(self) -> None:
        now = self._now()
        any_running = False
        for timer in (self._twenty, self._pomodoro):
            if timer is None:
                continue
            timer.tick(now)
            if timer.state(now).running:
                any_running = True
        # Emit every second while a timer runs so the UI countdown updates.
        if any_running:
            self.timerChanged.emit("tick")

        active = self._is_screen_active()
        events = self._reminders.tick(ReminderContext(
            now=now, screen_active=active, ambient_lux=None))
        for event in events:
            self._last_reminder = {"kind": event.kind, "title": event.title,
                                   "message": event.message}
            self.reminderTriggered.emit(event.kind, event.title, event.message)

        if self._cfg.report.enabled:
            self._report.tick(now, True)
            if (now - self._last_sample_at) >= 10.0:
                self._sample_system(record_stats=True)
                self.reportChanged.emit()
            if (now - self._last_save_at) >= 10.0:
                self._last_save_at = now
                self._report.save()
                self._app_usage.save()
                self.reportChanged.emit()
            if (now - self._last_boot_sync_at) >= 60.0:
                self._last_boot_sync_at = now
                self._report.sync_boot_uptime()
                self._report.save()
                self.reportChanged.emit()

        if self._cfg.circadian.enabled and int(now) % 30 == 0:
            self._update_circadian()

        if self._cfg.auto_light.enabled:
            paused = self._auto_light.is_paused(now)
            if self._auto_light_was_paused and not paused:
                self._auto_light_was_paused = False
                self._auto_light.resume()
                self._process_auto_light()
                self.autoLightChanged.emit()
            elif paused and int(now) % 15 == 0:
                self.autoLightChanged.emit()

    # ------------------------------------------------------------------
    # shutdown
    # ------------------------------------------------------------------
    def shutdown(self) -> None:
        self._ui_timer.stop()
        self._tm_timer.stop()
        # Stop the DDC worker thread and let it close the backend on its own
        # thread (BlockingQueuedConnection guarantees the slot has run).
        if self._ddc_thread.isRunning():
            QMetaObject.invokeMethod(self._worker, "shutdown",
                                     Qt.BlockingQueuedConnection)
            self._ddc_thread.quit()
            self._ddc_thread.wait(3000)
        try:
            self._report.save(force=True)
        except OSError:
            pass
        try:
            self._app_usage.save(force=True)
        except OSError:
            pass
        self._flush_config()
        self._effects.close()
