"""System tray integration.

The tray mirrors the Windows build's notification-area icon: it shows the
current monitor, toggles night light and the 20-20-20 timer, and offers
show/hide and quit.  The icon is painted at runtime so the package needs no
image assets.
"""

from __future__ import annotations

from PySide6.QtCore import QEvent, QObject, QSignalBlocker, Qt
from PySide6.QtGui import QAction, QActionGroup, QColor, QIcon, QPainter, QPixmap
from PySide6.QtWidgets import QMenu, QSystemTrayIcon


def make_icon(size: int = 64) -> QIcon:
    """Draw a simple eye-care icon (an eye over a warm gradient circle)."""
    pixmap = QPixmap(size, size)
    pixmap.fill(Qt.GlobalColor.transparent)
    painter = QPainter(pixmap)
    painter.setRenderHint(QPainter.RenderHint.Antialiasing)
    painter.setBrush(QColor("#2f6f4f"))
    painter.setPen(Qt.PenStyle.NoPen)
    painter.drawEllipse(2, 2, size - 4, size - 4)

    # Eye outline (white almond) and iris.
    painter.setBrush(QColor("#ffffff"))
    cx, cy = size / 2, size / 2
    painter.drawEllipse(cx - size * 0.30, cy - size * 0.16,
                        size * 0.60, size * 0.32)
    painter.setBrush(QColor("#1d1d1f"))
    painter.drawEllipse(cx - size * 0.11, cy - size * 0.11,
                        size * 0.22, size * 0.22)
    painter.end()
    return QIcon(pixmap)


class EyeCareTray(QObject):
    """Owns the QSystemTrayIcon and its menu."""

    def __init__(self, core, app, parent: QObject | None = None) -> None:
        super().__init__(parent)
        self._core = core
        self._app = app
        self._window = None

        self.icon = QSystemTrayIcon(make_icon(), self)
        self.icon.setToolTip("Eye-CareU")
        menu = QMenu()

        self.show_action = QAction("Show Eye-CareU", menu)
        self.show_action.triggered.connect(self.show_window)
        menu.addAction(self.show_action)

        menu.addSeparator()

        self.bright_up_action = QAction("Brightness +10%", menu)
        self.bright_up_action.triggered.connect(lambda: core.adjustBrightness(10))
        menu.addAction(self.bright_up_action)

        self.bright_down_action = QAction("Brightness -10%", menu)
        self.bright_down_action.triggered.connect(lambda: core.adjustBrightness(-10))
        menu.addAction(self.bright_down_action)

        menu.addSeparator()

        self._mode_group = QActionGroup(menu)
        self._mode_group.setExclusive(True)
        for label, key in (("Coding mode", "coding"), ("Gaming mode", "gaming"),
                           ("Night Work", "night"), ("Standard", "standard")):
            act = QAction(label, menu)
            act.setCheckable(True)
            act.setData(key)
            act.triggered.connect(lambda _c=False, k=key: core.applyQuickMode(k))
            self._mode_group.addAction(act)
            menu.addAction(act)

        menu.addSeparator()

        self.night_action = QAction("Night light", menu)
        self.night_action.setCheckable(True)
        self.night_action.setChecked(core.nightLightEnabled)
        self.night_action.toggled.connect(
            lambda v: core.setProperty("nightLightEnabled", v))
        menu.addAction(self.night_action)

        self.blue_action = QAction("Low blue light", menu)
        self.blue_action.setCheckable(True)
        self.blue_action.setChecked(core.lowBlueLightEnabled)
        self.blue_action.toggled.connect(
            lambda v: core.setProperty("lowBlueLightEnabled", v))
        menu.addAction(self.blue_action)

        self.twenty_action = QAction("20-20-20 timer", menu)
        self.twenty_action.setCheckable(True)
        self.twenty_action.setChecked(core.twentyRunning)
        self.twenty_action.toggled.connect(core.setTwentyEnabled)
        menu.addAction(self.twenty_action)

        self.pomodoro_action = QAction("Pomodoro timer", menu)
        self.pomodoro_action.setCheckable(True)
        self.pomodoro_action.setChecked(core.pomodoroRunning)
        self.pomodoro_action.toggled.connect(core.setPomodoroEnabled)
        menu.addAction(self.pomodoro_action)

        menu.addSeparator()

        self.quit_action = QAction("Quit", menu)
        self.quit_action.triggered.connect(self._quit)
        menu.addAction(self.quit_action)

        self.icon.setContextMenu(menu)
        self.icon.activated.connect(self._on_activated)
        self.icon.installEventFilter(self)

        core.effectsChanged.connect(self._sync_checks)
        core.monitorsChanged.connect(self._update_tooltip)
        core.timerChanged.connect(self._on_timer_changed)
        core.reminderTriggered.connect(self._on_reminder_triggered)
        core.showRequested.connect(self.show_window)
        self._sync_checks()
        self._update_tooltip()

    # -- window binding ----------------------------------------------------
    def bind_window(self, window) -> None:
        self._window = window

    def show(self) -> None:
        self.icon.show()

    def show_window(self) -> None:
        if self._window is None:
            return
        self._window.show()
        self._window.raise_()
        self._window.requestActivate()

    def eventFilter(self, obj, event) -> bool:
        if obj is self.icon and event.type() == QEvent.Type.Wheel:
            delta = event.angleDelta().y()
            if delta:
                self._core.adjustBrightness(5 if delta > 0 else -5)
            return True
        return super().eventFilter(obj, event)

    # -- slots -------------------------------------------------------------
    def _on_activated(self, reason) -> None:
        if reason in (QSystemTrayIcon.ActivationReason.Trigger,
                      QSystemTrayIcon.ActivationReason.DoubleClick):
            self.show_window()

    def _sync_checks(self) -> None:
        active_mode = self._core.activeQuickMode
        for action in self._mode_group.actions():
            with QSignalBlocker(action):
                action.setChecked(action.data() == active_mode)
        with QSignalBlocker(self.night_action):
            self.night_action.setChecked(self._core.nightLightEnabled)
        with QSignalBlocker(self.blue_action):
            self.blue_action.setChecked(self._core.lowBlueLightEnabled)
        self._update_tooltip()

    def _update_tooltip(self) -> None:
        parts = ["Eye-CareU"]
        mon = self._core.selectedMonitor
        if mon:
            if mon.get("name"):
                parts.append(str(mon["name"]))
            if mon.get("brightnessSupported"):
                parts.append(f"Brightness: {mon.get('brightness', 0)}%")
        if self._core.activeQuickMode:
            parts.append(f"Mode: {self._core.activeQuickMode.capitalize()}")
        self.icon.setToolTip(" • ".join(parts))

    def _on_timer_changed(self, kind: str) -> None:
        if kind in ("twenty", "tick"):
            with QSignalBlocker(self.twenty_action):
                self.twenty_action.setChecked(self._core.twentyRunning)
        if kind in ("pomodoro", "tick"):
            with QSignalBlocker(self.pomodoro_action):
                self.pomodoro_action.setChecked(self._core.pomodoroRunning)

    def _on_reminder_triggered(self, _kind: str, title: str, message: str) -> None:
        self.notify(title, message)

    def _quit(self) -> None:
        self._core.shutdown()
        self._app.quit()

    def notify(self, title: str, message: str) -> None:
        if QSystemTrayIcon.supportsMessages():
            self.icon.showMessage(title, message, make_icon(), 8000)
