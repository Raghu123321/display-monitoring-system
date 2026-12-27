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

        // -- hero 2x2 mode grid ------------------------------------------
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.gap
            rowSpacing: Theme.gap

            ModeTile {
                title: "Coding"
                subtitle: "Gentle contrast curve, 15% LBL & panel Coding preset (no clipping)"
                badge: "--mode coding"
                active: core.activeQuickMode === "coding"
                accentColor: Theme.accentBlue
                accentSoftColor: Theme.accentBlueSoft
                Layout.fillWidth: true
                onClicked: core.applyQuickMode("coding")
            }
            ModeTile {
                title: "Gaming"
                subtitle: "Panel Game preset with subtle contrast & saturation lift"
                badge: "--mode gaming"
                active: core.activeQuickMode === "gaming"
                accentColor: Theme.accentCoral
                accentSoftColor: Theme.accentCoralSoft
                Layout.fillWidth: true
                onClicked: core.applyQuickMode("gaming")
            }
            ModeTile {
                title: "Night Work"
                subtitle: "Mild 3800 K warmth, crisp text, 90% dim & Standard panel mode"
                badge: "--mode night"
                active: core.activeQuickMode === "night"
                accentColor: Theme.accentViolet
                accentSoftColor: Theme.accentVioletSoft
                Layout.fillWidth: true
                onClicked: core.applyQuickMode("night")
            }
            ModeTile {
                title: "Standard"
                subtitle: "Neutral panel defaults, contrast 50, saturation 50, effects off"
                badge: "--mode standard"
                active: core.activeQuickMode === "standard"
                accentColor: Theme.accent
                accentSoftColor: Theme.accentSoft
                Layout.fillWidth: true
                onClicked: core.applyQuickMode("standard")
            }
        }

        // -- instant brightness bar --------------------------------------
        Card {
            compact: true
            Layout.fillWidth: true

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.gap

                SliderRow {
                    label: "Monitor brightness"
                    from: 0
                    to: 100
                    stepSize: 1
                    suffix: " %"
                    value: core.selectedMonitor.brightness !== undefined
                           ? core.selectedMonitor.brightness : 0
                    enabledControl: core.selectedMonitor.brightnessSupported === true
                    accentColor: Theme.accent
                    Layout.fillWidth: true
                    onMoved: function(value) {
                        core.setBrightness(core.selectedDisplayId, value)
                    }
                }

                ActionButton {
                    text: "-10%"
                    horizontalPadding: 12
                    verticalPadding: 6
                    enabledControl: core.selectedMonitor.brightnessSupported === true
                    onClicked: core.adjustBrightness(-10)
                }
                ActionButton {
                    text: "+10%"
                    horizontalPadding: 12
                    verticalPadding: 6
                    enabledControl: core.selectedMonitor.brightnessSupported === true
                    onClicked: core.adjustBrightness(10)
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.borderSubtle
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ToggleRow {
                    compact: true
                    label: "Auto light & warmth (room sensor)"
                    description: !core.autoLightEnabled
                                 ? "Uses the monitor sensor for brightness & warmth only — picture modes stay manual."
                                 : (core.autoLightPaused
                                    ? ("Paused after manual change (" + core.autoLightPausedMinutes + "m left)")
                                    : (core.autoLightSensor >= 0
                                       ? ("Sensor " + core.autoLightSensor + "  →  "
                                          + core.autoLightTargetBrightness + "%  •  "
                                          + core.autoLightTargetTemperature + " K  (modes stay manual)")
                                       : "Reading monitor light sensor\u2026"))
                    checked: core.autoLightEnabled
                    activeColor: Theme.accent
                    Layout.fillWidth: true
                    onActivated: function(value) { core.autoLightEnabled = value }
                }

                ActionButton {
                    visible: core.autoLightEnabled && core.autoLightPaused
                    text: "Resume"
                    primary: true
                    horizontalPadding: 10
                    verticalPadding: 4
                    onClicked: core.resumeAutoLight()
                }
            }
        }

        // -- summary stats -----------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            StatCard {
                label: "TODAY"
                value: Theme.formatDuration(core.todayMinutes)
                caption: core.goalPercent + "% of daily goal"
                accent: Theme.accent
                Layout.fillWidth: true
            }
            StatCard {
                label: "LONGEST STRETCH"
                value: Theme.formatDuration(core.todayStretchMinutes)
                caption: core.todayBreaks + " breaks taken"
                accent: Theme.warn
                Layout.fillWidth: true
            }
            StatCard {
                label: "THIS WEEK"
                value: Theme.formatDuration(core.weekMinutes)
                caption: "avg " + Theme.formatDuration(core.weekAverageMinutes) + "/day"
                accent: Theme.accentBlue
                Layout.fillWidth: true
            }
        }

        // -- split row: 20-20-20 ring + quick toggles --------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            Card {
                title: "20-20-20 break timer"
                subtitle: "Every " + Theme.formatDuration(core.twentyWorkMinutes) + ", look 20 ft away for " + core.twentyBreakSeconds + " s"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.pad

                    TimerRing {
                        progress: core.twentyProgress
                        centerText: Theme.formatTimer(core.twentyRemaining)
                        caption: core.twentyPhase
                        ringColor: Theme.accent
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            text: core.twentyRunning
                                  ? (core.twentyPaused ? "Paused" : "Running")
                                  : "Stopped"
                            color: Theme.text
                            font.pixelSize: Theme.fontHeading
                            font.bold: true
                        }
                        Text {
                            text: "Cycles completed: " + core.twentyCycles
                            color: Theme.textDim
                            font.pixelSize: Theme.fontSmall
                        }
                        RowLayout {
                            spacing: 6
                            ActionButton {
                                text: core.twentyRunning ? (core.twentyPaused ? "Resume" : "Pause") : "Start"
                                primary: !core.twentyRunning
                                horizontalPadding: 12
                                verticalPadding: 6
                                onClicked: core.toggleTwenty()
                            }
                            ActionButton {
                                text: "Skip"
                                horizontalPadding: 10
                                verticalPadding: 6
                                enabledControl: core.twentyRunning
                                onClicked: core.skipTwenty()
                            }
                            ActionButton {
                                text: "Stop"
                                danger: true
                                horizontalPadding: 10
                                verticalPadding: 6
                                enabledControl: core.twentyRunning
                                onClicked: core.stopTwenty()
                            }
                        }
                    }
                }
            }

            Card {
                title: "Quick toggles"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1

                ToggleRow {
                    compact: true
                    label: "Coding mode"
                    description: "Gentle S-curve + light contrast & saturation"
                    checked: core.codingModeEnabled
                    activeColor: Theme.accentBlue
                    onActivated: function(value) { core.codingModeEnabled = value }
                }
                ToggleRow {
                    compact: true
                    label: "Game mode"
                    description: "Subtle contrast & saturation lift"
                    checked: core.gameModeEnabled
                    activeColor: Theme.accentCoral
                    onActivated: function(value) { core.gameModeEnabled = value }
                }
                ToggleRow {
                    compact: true
                    label: "Night light"
                    description: "Warm colour ramp (" + core.nightLightTemperature + " K)"
                    checked: core.nightLightEnabled
                    activeColor: Theme.accentViolet
                    onActivated: function(value) { core.nightLightEnabled = value }
                }
                ToggleRow {
                    compact: true
                    label: "Low blue light"
                    description: "Reduce blue channel by " + core.lowBlueLightLevel + "%"
                    checked: core.lowBlueLightEnabled
                    activeColor: Theme.warn
                    onActivated: function(value) { core.lowBlueLightEnabled = value }
                }
                ToggleRow {
                    compact: true
                    label: "Pomodoro timer"
                    description: Theme.formatDuration(core.pomodoroWorkMinutes) + " focus blocks with breaks"
                    checked: core.pomodoroRunning
                    activeColor: Theme.accent
                    onActivated: function(value) { core.setPomodoroEnabled(value) }
                }
            }
        }

        // -- displays ----------------------------------------------------
        Card {
            title: "Displays"
            compact: true
            Layout.fillWidth: true

            Repeater {
                model: core.monitors
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isSelected: core.selectedDisplayId === modelData.displayId

                    Layout.fillWidth: true
                    radius: Theme.radiusSmall
                    color: isSelected ? Theme.surfaceAlt : "transparent"
                    border.width: 1
                    border.color: isSelected ? Theme.border : Theme.borderSubtle
                    implicitHeight: dispRow.implicitHeight + 16

                    RowLayout {
                        id: dispRow
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: Theme.gap

                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: modelData.online ? Theme.accent : (modelData.backlight ? Theme.warn : Theme.danger)
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: modelData.name
                                color: Theme.text
                                font.pixelSize: Theme.fontBase
                                font.bold: true
                            }
                            Text {
                                text: modelData.connector + "  •  "
                                      + (modelData.online ? "DDC/CI online (" + modelData.backend + ")"
                                         : (modelData.backlight ? "backlight" : "DDC/CI offline"))
                                color: Theme.textDim
                                font.pixelSize: Theme.fontTiny
                            }
                        }

                        Chip {
                            text: modelData.isBenq ? "BenQ" : (modelData.manufacturer || "Display")
                            tint: Theme.accentSoft
                            textColor: Theme.accent
                            borderColor: "transparent"
                        }

                        ActionButton {
                            text: isSelected ? "Active" : "Select"
                            active: isSelected
                            horizontalPadding: 12
                            verticalPadding: 4
                            onClicked: core.selectedDisplayId = modelData.displayId
                        }
                    }
                }
            }

            Text {
                visible: core.monitors.length === 0
                text: "No displays detected."
                color: Theme.textDim
                font.pixelSize: Theme.fontBase
            }
        }

        Item { implicitHeight: 6 }
    }
}
