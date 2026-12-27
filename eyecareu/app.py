"""Application bootstrap: build the Qt app, the core and the QML engine."""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

from PySide6.QtCore import QUrl
from PySide6.QtNetwork import QLocalServer
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtQuickControls2 import QQuickStyle
from PySide6.QtWidgets import QApplication

from .config import Config
from .core import EyeCareCore
from .ipc import parse_cli_command, run_offline_command, send_command, socket_path
from .tray import EyeCareTray, make_icon
from .version import APP_ID, APP_NAME, ORG_NAME, WINDOWS_SOURCE_VERSION, __version__


def _start_ipc_server(core: EyeCareCore, app: QApplication) -> QLocalServer:
    """Listen on a user-only local socket so hotkeys execute in < 5 ms."""
    sock_file = socket_path()
    QLocalServer.removeServer(str(sock_file))
    server = QLocalServer(app)
    server.setSocketOptions(QLocalServer.SocketOption.UserAccessOption)

    def _on_connection() -> None:
        client = server.nextPendingConnection()
        if client is None:
            return
        client.setProperty("_buf", b"")

        def _on_ready_read() -> None:
            buf = bytes(client.property("_buf") or b"") + bytes(client.readAll())
            if b"\n" not in buf and len(buf) < 65536:
                client.setProperty("_buf", buf)
                return
            line = buf.split(b"\n", 1)[0]
            try:
                cmd = json.loads(line.decode("utf-8"))
                resp = core.handle_cli_command(cmd) if isinstance(cmd, dict) else {
                    "ok": False, "error": "invalid command"}
            except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                resp = {"ok": False, "error": str(exc)}
            client.write((json.dumps(resp) + "\n").encode("utf-8"))
            client.flush()
            client.disconnectFromServer()

        client.readyRead.connect(_on_ready_read)
        client.disconnected.connect(client.deleteLater)

    server.newConnection.connect(_on_connection)
    server.listen(str(sock_file))
    if sock_file.exists():
        try:
            os.chmod(sock_file, 0o600)
        except OSError:
            pass

    def _cleanup() -> None:
        server.close()
        QLocalServer.removeServer(str(sock_file))

    app.aboutToQuit.connect(_cleanup)
    return server


def qml_dir() -> Path:
    """Locate the bundled QML directory (package-local, dev fallback)."""
    packaged = Path(__file__).resolve().parent / "qml"
    if packaged.is_dir():
        return packaged
    return Path(__file__).resolve().parent.parent / "qml"


def build_application(argv: list[str] | None = None,
                      minimised: bool = False) -> tuple[QApplication, EyeCareCore,
                                                         QQmlApplicationEngine,
                                                         EyeCareTray]:
    """Create the application, core, QML engine and tray (not yet shown)."""
    QQuickStyle.setStyle("Basic")
    app = QApplication(argv if argv is not None else sys.argv)
    app.setApplicationName(APP_NAME)
    app.setApplicationDisplayName(APP_NAME)
    app.setOrganizationName(ORG_NAME)
    app.setApplicationVersion(__version__)
    app.setDesktopFileName(APP_ID)
    app.setWindowIcon(make_icon(128))
    app.setQuitOnLastWindowClosed(False)   # the tray keeps the app alive

    config = Config.load()
    core = EyeCareCore(config)
    tray = EyeCareTray(core, app)

    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("core", core)
    engine.rootContext().setContextProperty("appVersion", __version__)
    engine.rootContext().setContextProperty("appName", APP_NAME)
    engine.rootContext().setContextProperty("sourceVersion", WINDOWS_SOURCE_VERSION)
    engine.rootContext().setContextProperty("appLogoUrl", QUrl.fromLocalFile(
        str(Path(__file__).resolve().parent / "assets" / "syscare-logo.svg")).toString())

    engine.load(QUrl.fromLocalFile(str(qml_dir() / "main.qml")))

    if engine.rootObjects():
        window = engine.rootObjects()[0]
        tray.bind_window(window)
        if not minimised and not config.general.start_minimised:
            window.show()
        else:
            window.hide()
    else:
        print("warning: QML failed to load", file=sys.stderr)

    tray.show()
    _start_ipc_server(core, app)
    app.aboutToQuit.connect(core.shutdown)
    return app, core, engine, tray


def main(argv: list[str] | None = None) -> int:
    args = list(argv if argv is not None else sys.argv[1:])
    # If the user was just added to the i2c/video groups, activate them now so
    # hardware access works without requiring a logout.  Never returns if it
    # performs the switch.
    from .regroup import maybe_reexec
    maybe_reexec([sys.argv[0], *args])
    if "--doctor" in args:
        from .doctor import run as run_doctor
        return run_doctor()
    cli_command = parse_cli_command(args)
    if cli_command is not None:
        response = send_command(cli_command)
        if response is None:
            response = run_offline_command(cli_command)
        if cli_command.get("status") and response.get("ok"):
            print(json.dumps(response, indent=2))
            return 0
        if not response.get("ok"):
            print(f"error: {response.get('error', 'command failed')}", file=sys.stderr)
            return 1
        if response.get("message"):
            print(response["message"])
        return 0
    tray_only = "--tray" in args
    minimised = tray_only or "--minimised" in args
    # Qt consumes its own flags from sys.argv; hand it a cleaned list.
    app, _core, _engine, _tray = build_application([sys.argv[0]], minimised=minimised)
    exit_after = os.environ.get("EYECAREU_EXIT_AFTER_MS")
    if exit_after:
        from PySide6.QtCore import QTimer
        QTimer.singleShot(int(exit_after), app.quit)
    try:
        return app.exec()
    finally:
        # Destroy the QML engine before the Python-owned core so live bindings
        # never touch a dangling object during shutdown.
        del _engine
        del _tray
        del _core

