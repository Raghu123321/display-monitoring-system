import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../theme"
import "../components"

Flickable {
    id: page
    contentWidth: width
    contentHeight: column.implicitHeight + Theme.pad * 2
    clip: true

    ScrollBar.vertical: ScrollBar {}

    ColumnLayout {
        id: column
        x: Theme.pad
        y: Theme.pad
        width: page.width - Theme.pad * 2
        spacing: Theme.gap

        // -- live system summary strip -----------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            StatCard {
                label: "DDC/CI BACKEND"
                value: core.backendName.toUpperCase()
                caption: core.sessionType.toUpperCase() + " session"
                accent: Theme.accent
                Layout.fillWidth: true
            }
            StatCard {
                label: "COLOUR CONTROL"
                value: core.effectsMode === "hyprsunset"
                       ? "Hyprland"
                       : (core.effectsMode === "gamma" ? "X11 Ramp"
                          : (core.effectsMode === "overlay" ? "Overlay" : "Off"))
                caption: core.effectsMode === "gamma" ? "Direct CRTC gamma LUT"
                         : (core.effectsMode === "overlay" ? "Translucent fallback" : core.effectsMode)
                accent: core.effectsMode === "overlay" ? Theme.warn : Theme.accentBlue
                Layout.fillWidth: true
            }
            StatCard {
                label: "DISPLAYS"
                value: String(core.monitors.length)
                caption: core.selectedMonitorName || "No display selected"
                accent: Theme.accentViolet
                Layout.fillWidth: true
            }
        }

        // -- startup + appearance side-by-side ---------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            Card {
                title: "Startup & window"
                subtitle: "Desktop launch and system tray behaviour"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1

                ToggleRow {
                    label: "Start Eye-CareU at login"
                    description: "Adds a desktop autostart entry under ~/.config/autostart."
                    checked: core.autostartEnabled
                    onActivated: function(value) { core.autostartEnabled = value }
                }
                ToggleRow {
                    label: "Start minimised to the tray"
                    description: "Opens quietly in the notification area without stealing focus."
                    checked: core.startMinimised
                    onActivated: function(value) { core.startMinimised = value }
                }
                ToggleRow {
                    label: "Keep running in tray on close"
                    description: "Closing the window hides it so hotkeys & timers stay alive."
                    checked: core.closeToTray
                    onActivated: function(value) { core.closeToTray = value }
                }
            }

            Card {
                title: "Appearance & polling"
                subtitle: "Theme and hardware communication speed"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1

                ToggleRow {
                    label: "Dark theme"
                    description: "Obsidian-slate dark cockpit (recommended for night work)."
                    checked: core.darkTheme
                    activeColor: Theme.accentBlue
                    onActivated: function(value) { core.darkTheme = value }
                }
                ToggleRow {
                    label: "Auto light & warmth"
                    description: "Quick toggle for room-sensor brightness & colour temperature."
                    checked: core.autoLightEnabled
                    activeColor: Theme.accent
                    onActivated: function(value) { core.autoLightEnabled = value }
                }
                SliderRow {
                    label: "Monitor poll interval"
                    from: 2
                    to: 30
                    stepSize: 1
                    value: Math.round(core.pollIntervalMs / 1000)
                    suffix: " s"
                    accentColor: Theme.accentBlue
                    onMoved: function(value) { core.pollIntervalMs = Math.round(value) * 1000 }
                }
                Text {
                    text: "When Auto light is on, sensor checks cap at 2.5 s so room-light flips react fast."
                    color: Theme.textMuted
                    font.pixelSize: Theme.fontTiny
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }
        }

        // -- privacy & local files ---------------------------------------
        Card {
            title: "Privacy & local storage"
            subtitle: "Everything runs locally — no cloud account required"
            Layout.fillWidth: true

            ToggleRow {
                label: "Send anonymous usage statistics"
                description: "Defaults to off and stays disabled unless you explicitly enable it."
                checked: core.telemetry
                onActivated: function(value) { core.telemetry = value }
            }

            Rectangle {
                Layout.fillWidth: true
                radius: Theme.radiusSmall
                color: Theme.surfaceAlt
                border.width: 1
                border.color: Theme.borderSubtle
                implicitHeight: pathsGrid.implicitHeight + 18

                GridLayout {
                    id: pathsGrid
                    anchors.fill: parent
                    anchors.margins: 9
                    columns: 2
                    columnSpacing: Theme.gap * 2
                    rowSpacing: 6

                    Text { text: "Config file"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny; font.bold: true }
                    TextEdit {
                        text: core.configFilePath
                        readOnly: true
                        selectByMouse: true
                        color: Theme.text
                        font.pixelSize: Theme.fontTiny
                        font.family: "monospace"
                        Layout.fillWidth: true
                    }
                    Text { text: "Screen-time log"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny; font.bold: true }
                    TextEdit {
                        text: core.reportFilePath
                        readOnly: true
                        selectByMouse: true
                        color: Theme.text
                        font.pixelSize: Theme.fontTiny
                        font.family: "monospace"
                        Layout.fillWidth: true
                    }
                }
            }
        }

        // -- XFCE keyboard shortcuts / CLI cheatsheet --------------------
        Card {
            title: "Keyboard shortcuts (CLI / IPC)"
            subtitle: "Copy any command into XFCE Settings → Keyboard → Application Shortcuts"
            Layout.fillWidth: true

            Rectangle {
                Layout.fillWidth: true
                radius: Theme.radiusSmall
                color: Theme.dark ? "#0b0f14" : Theme.surfaceAlt
                border.width: 1
                border.color: Theme.border
                implicitHeight: cliBox.implicitHeight + 20

                TextEdit {
                    id: cliBox
                    anchors.fill: parent
                    anchors.margins: 10
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.NoWrap
                    color: Theme.dark ? "#c9d1d9" : Theme.text
                    font.pixelSize: Theme.fontSmall
                    font.family: "monospace"
                    text: ".venv/bin/python -m eyecareu --mode coding\n"
                          + ".venv/bin/python -m eyecareu --mode gaming\n"
                          + ".venv/bin/python -m eyecareu --mode night\n"
                          + ".venv/bin/python -m eyecareu --mode standard\n"
                          + ".venv/bin/python -m eyecareu --brightness +10\n"
                          + ".venv/bin/python -m eyecareu --brightness -10\n"
                          + ".venv/bin/python -m eyecareu --toggle-night\n"
                          + ".venv/bin/python -m eyecareu --status"
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                ActionButton {
                    text: "Refresh displays"
                    primary: true
                    onClicked: core.refreshMonitors()
                }
                Text {
                    text: "Tip: scroll the tray icon up/down to adjust brightness ±5%."
                    color: Theme.textDim
                    font.pixelSize: Theme.fontSmall
                }
                Item { Layout.fillWidth: true }
            }
        }

        // -- about -------------------------------------------------------
        Card {
            title: "About"
            Layout.fillWidth: true

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: appName
                    color: Theme.text
                    font.pixelSize: Theme.fontTitle
                    font.bold: true
                }
                Chip {
                    text: "v" + appVersion
                    tint: Theme.accentSoft
                    textColor: Theme.accent
                    borderColor: "transparent"
                }
                Chip {
                    text: "BenQ reference v" + sourceVersion
                    tint: Theme.surfaceAlt
                    textColor: Theme.textDim
                    borderColor: Theme.borderSubtle
                }
                Item { Layout.fillWidth: true }
            }

            Text {
                text: "Native Linux port of BenQ Eye-CareU with direct /dev/i2c DDC/CI control, "
                      + "calibrated colour ramps, direct ambient-light sensor adjustments, tray controls, "
                      + "Unix-socket hotkeys, 20-20-20 / Pomodoro timers, reminders, and local screen-time reports."
                color: Theme.textDim
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        Item { implicitHeight: 8 }
    }
}
