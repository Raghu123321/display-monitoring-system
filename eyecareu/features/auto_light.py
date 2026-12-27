"""Direct, phone-style ambient-light controller (brightness + warmth only).

Reads raw monitor sensor values (e.g. BenQ GW2490C VCP ``0xE1``: ``0`` dark,
``~25`` indoor room light) and jumps **directly** to the matching hardware
brightness and blackbody colour temperature — no slow stair-stepping.  It
**never** switches picture modes, contrast, or saturation.

Small noise rejection:
* deadbands ignore tiny jitter (< 2% brightness, < 100 K warmth);
* a short cooldown (1.5 s) prevents rapid back-and-forth flicker;
* adjusting brightness manually pauses auto-light for 10 minutes.
"""

from __future__ import annotations

from dataclasses import dataclass

from ..config import AutoLightSettings

#: Minimum time between updates to avoid flicker from transient shadows.
_MIN_UPDATE_INTERVAL_S = 1.5
#: Deadbands to ignore tiny 1-count sensor noise (~1.8% / ~90 K).
_BRIGHTNESS_DEADBAND = 3
_TEMP_DEADBAND = 150


@dataclass(slots=True)
class AutoLightUpdate:
    """Result returned on each sensor sample."""

    smoothed_sensor: float
    target_brightness: int
    target_temperature: int
    apply_brightness: int | None = None
    apply_temperature: int | None = None


class AutoLightController:
    """Pure, clock-injected ambient-light mapping controller."""

    def __init__(self, settings: AutoLightSettings | None = None) -> None:
        self._settings = settings or AutoLightSettings()
        self._last_brightness: int | None = None
        self._last_temp: int | None = None
        self._last_step_at: float = -1e9
        self._paused_until: float = 0.0

    def update_settings(self, settings: AutoLightSettings) -> None:
        self._settings = settings

    def reset(self) -> None:
        """Clear last applied values and manual-override pause."""
        self._last_brightness = None
        self._last_temp = None
        self._last_step_at = -1e9
        self._paused_until = 0.0

    def pause(self, now: float, seconds: float = 600.0) -> None:
        """Pause automatic changes after a manual brightness adjustment."""
        self._paused_until = max(self._paused_until, now + max(0.0, seconds))

    def resume(self) -> None:
        """Clear manual-override pause and re-apply on the next reading."""
        self._paused_until = 0.0
        self._last_brightness = None
        self._last_temp = None
        self._last_step_at = -1e9

    def is_paused(self, now: float) -> bool:
        return now < self._paused_until

    def paused_remaining(self, now: float) -> int:
        return max(0, int(round(self._paused_until - now)))

    def targets_for(self, sensor_value: float) -> tuple[int, int]:
        """Map a sensor reading to ``(brightness_pct, temp_kelvin)``."""
        s = self._settings
        span = max(1.0, float(s.sensor_max))
        ratio = max(0.0, min(1.0, sensor_value / span))

        min_b = max(0, min(100, int(s.min_brightness)))
        max_b = max(min_b, min(100, int(s.max_brightness)))
        min_t = max(1900, min(6500, int(s.min_temperature)))
        max_t = max(min_t, min(6500, int(s.max_temperature)))

        brightness = round(min_b + (max_b - min_b) * ratio)
        # Round Kelvin to 50 K steps for clean, steady LUT updates.
        temperature = round((min_t + (max_t - min_t) * ratio) / 50.0) * 50
        return int(brightness), int(max(min_t, min(max_t, temperature)))

    def feed(self, raw_sensor: int, now: float) -> AutoLightUpdate | None:
        """Feed one raw sensor sample and jump directly to the target values."""
        if not self._settings.enabled:
            return None
        sample = max(0.0, float(raw_sensor))
        target_b, target_t = self.targets_for(sample)
        update = AutoLightUpdate(
            smoothed_sensor=sample,
            target_brightness=target_b,
            target_temperature=target_t,
        )

        if self.is_paused(now):
            return update

        # First reading (or after resume): apply straight away.
        if self._last_brightness is None or self._last_temp is None:
            self._last_brightness = target_b
            self._last_temp = target_t
            self._last_step_at = now
            update.apply_brightness = target_b
            update.apply_temperature = target_t
            return update

        if now - self._last_step_at < _MIN_UPDATE_INTERVAL_S:
            return update

        changed = False
        if abs(target_b - self._last_brightness) >= _BRIGHTNESS_DEADBAND:
            self._last_brightness = target_b
            update.apply_brightness = target_b
            changed = True

        if abs(target_t - self._last_temp) >= _TEMP_DEADBAND:
            self._last_temp = target_t
            update.apply_temperature = target_t
            changed = True

        if changed:
            self._last_step_at = now
        return update
