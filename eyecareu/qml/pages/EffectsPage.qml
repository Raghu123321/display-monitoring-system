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

    // Instant optimistic highlight so mode clicks feel immediate.
    property int pendingMode: -1
    readonly property int shownMode: pendingMode >= 0 ? pendingMode
                                                      : (core.selectedMonitor.colorMode !== undefined
                                                         ? core.selectedMonitor.colorMode : -1)

    Connections {
        target: core
        function onMonitorsChanged() {
            if (page.pendingMode >= 0
                    && core.selectedMonitor.colorMode === page.pendingMode)
                page.pendingMode = -1
        }
    }

    Timer {
        interval: 4000
        running: page.pendingMode >= 0
        onTriggered: page.pendingMode = -1
    }

    ScrollBar.vertical: ScrollBar {}

    ColumnLayout {
        id: column
        x: Theme.pad
        y: Theme.pad
        width: page.width - Theme.pad * 2
        spacing: Theme.gap

        Rectangle {
            visible: core.effectsMode === "overlay"
            Layout.fillWidth: true
            color: Theme.warnSoft
            radius: Theme.radiusSmall
            border.color: Theme.warn
            border.width: 1
            implicitHeight: notice.implicitHeight + 20
            Text {
                id: notice
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 12
                text: "This session has no colour-ramp API (Wayland), so effects are applied "
                      + "as a translucent full-screen overlay. On X11 the same settings drive the "
                      + "real hardware gamma ramp instead."
                color: Theme.text
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.WordWrap
            }
        }

        // -- 1-click preset strip ----------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ModeTile {
                compact: true
                title: "Coding"
                subtitle: "Crisp dark-bg"
                active: core.activeQuickMode === "coding"
                accentColor: Theme.accentBlue
                accentSoftColor: Theme.accentBlueSoft
                Layout.fillWidth: true
                onClicked: core.applyQuickMode("coding")
            }
            ModeTile {
                compact: true
                title: "Gaming"
                subtitle: "Vivid colours"
                active: core.activeQuickMode === "gaming"
                accentColor: Theme.accentCoral
                accentSoftColor: Theme.accentCoralSoft
                Layout.fillWidth: true
                onClicked: core.applyQuickMode("gaming")
            }
            ModeTile {
                compact: true
                title: "Night Work"
                subtitle: "3800 K reading"
                active: core.activeQuickMode === "night"
                accentColor: Theme.accentViolet
                accentSoftColor: Theme.accentVioletSoft
                Layout.fillWidth: true
                onClicked: core.applyQuickMode("night")
            }
            ModeTile {
                compact: true
                title: "Standard"
                subtitle: "Panel neutral"
                active: core.activeQuickMode === "standard"
                accentColor: Theme.accent
                accentSoftColor: Theme.accentSoft
                Layout.fillWidth: true
                onClicked: core.applyQuickMode("standard")
            }
        }

        // -- hardware monitor picture modes ------------------------------
        Card {
            title: "All monitor picture modes"
            subtitle: "Direct DDC/CI switch (VCP 0xDC)"
            Layout.fillWidth: true

            Text {
                visible: core.selectedMonitor.online !== true
                text: "Monitor DDC/CI is still connecting — software modes below work right away."
                color: Theme.warn
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: core.pictureModes
                    Rectangle {
                        id: modeBtn
                        required property var modelData
                        readonly property bool active: page.shownMode === modelData.value
                        width: modeLbl.implicitWidth + 28
                        height: 36
                        radius: Theme.radiusSmall
                        color: active
                               ? Theme.accent
                               : (btnHover.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt)
                        border.width: 1
                        border.color: active
                                      ? Theme.accent
                                      : (btnHover.containsMouse ? Theme.accent : Theme.border)

                        Behavior on color { ColorAnimation { duration: 110 } }

                        Text {
                            id: modeLbl
                            anchors.centerIn: parent
                            text: modelData.label
                            color: modeBtn.active ? "#0d1117" : Theme.text
                            font.pixelSize: Theme.fontBase
                            font.bold: modeBtn.active
                        }
                        MouseArea {
                            id: btnHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                page.pendingMode = modelData.value
                                core.setColorMode(core.selectedDisplayId, modelData.value)
                            }
                        }
                    }
                }
            }
        }

        // -- coding & game side-by-side ----------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            Card {
                title: "Coding mode"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                ToggleRow {
                    label: "Enable coding mode"
                    description: "Gentle S-curve for clear text and subtle hardware contrast & saturation without clipping."
                    checked: core.codingModeEnabled
                    activeColor: Theme.accentBlue
                    onActivated: function(value) { core.codingModeEnabled = value }
                }
                SliderRow {
                    label: "Strength"
                    from: 0
                    to: 100
                    value: core.codingModeStrength
                    suffix: " %"
                    accentColor: Theme.accentBlue
                    enabledControl: core.codingModeEnabled
                    onMoved: function(value) { core.codingModeStrength = value }
                }
            }

            Card {
                title: "Game mode"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                ToggleRow {
                    label: "Enable game mode"
                    description: "Subtle contrast and moderate hardware saturation lift alongside the panel's Game preset."
                    checked: core.gameModeEnabled
                    activeColor: Theme.accentCoral
                    onActivated: function(value) { core.gameModeEnabled = value }
                }
                SliderRow {
                    label: "Strength"
                    from: 0
                    to: 100
                    value: core.gameModeStrength
                    suffix: " %"
                    accentColor: Theme.accentCoral
                    enabledControl: core.gameModeEnabled
                    onMoved: function(value) { core.gameModeStrength = value }
                }
            }
        }

        // -- auto room light & warmth (never switches modes) ------------
        Card {
            title: "Auto light & warmth (room sensor)"
            subtitle: "Adjusts brightness and colour temperature smoothly from your monitor's light sensor — never changes picture modes."
            Layout.fillWidth: true

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ToggleRow {
                    label: "Enable room-light adjustment"
                    description: !core.autoLightEnabled
                                 ? "Off — brightness and warmth stay manual."
                                 : (core.autoLightPaused
                                    ? ("Paused after manual brightness change (" + core.autoLightPausedMinutes + "m left)")
                                    : (core.autoLightSensor >= 0
                                       ? ("Sensor reading: " + core.autoLightSensor
                                          + "  →  target " + core.autoLightTargetBrightness
                                          + "%  •  " + core.autoLightTargetTemperature + " K")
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
                    horizontalPadding: 12
                    verticalPadding: 5
                    onClicked: core.resumeAutoLight()
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: Theme.gap * 2
                rowSpacing: 8

                SliderRow {
                    label: "Dark-room brightness"
                    from: 5
                    to: 60
                    value: core.autoLightMinBrightness
                    suffix: " %"
                    accentColor: Theme.accent
                    enabledControl: core.autoLightEnabled
                    onMoved: function(value) { core.autoLightMinBrightness = value }
                }
                SliderRow {
                    label: "Bright-room brightness"
                    from: 20
                    to: 100
                    value: core.autoLightMaxBrightness
                    suffix: " %"
                    accentColor: Theme.accent
                    enabledControl: core.autoLightEnabled
                    onMoved: function(value) { core.autoLightMaxBrightness = value }
                }
                SliderRow {
                    label: "Dark-room warmth"
                    from: 2700
                    to: 5500
                    stepSize: 100
                    value: core.autoLightMinTemperature
                    suffix: " K"
                    accentColor: Theme.accentViolet
                    enabledControl: core.autoLightEnabled
                    onMoved: function(value) { core.autoLightMinTemperature = value }
                }
                SliderRow {
                    label: "Bright-room warmth"
                    from: 4500
                    to: 6500
                    stepSize: 100
                    value: core.autoLightMaxTemperature
                    suffix: " K"
                    accentColor: Theme.accentBlue
                    enabledControl: core.autoLightEnabled
                    onMoved: function(value) { core.autoLightMaxTemperature = value }
                }
            }

            SliderRow {
                label: "Room-light scale (raw sensor max)"
                from: 10
                to: 100
                stepSize: 5
                value: core.autoLightSensorMax
                accentColor: Theme.textDim
                enabledControl: core.autoLightEnabled
                onMoved: function(value) { core.autoLightSensorMax = value }
            }
        }

        // -- night light & low blue light side-by-side -------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            Card {
                title: "Night light"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                ToggleRow {
                    label: "Enable night light"
                    checked: core.nightLightEnabled
                    activeColor: Theme.accentViolet
                    onActivated: function(value) { core.nightLightEnabled = value }
                }
                SliderRow {
                    label: "Colour temperature"
                    from: 2000
                    to: 6500
                    stepSize: 100
                    value: core.nightLightTemperature
                    suffix: " K"
                    accentColor: Theme.accentViolet
                    enabledControl: core.nightLightEnabled
                    onMoved: function(value) { core.nightLightTemperature = value }
                }
                SliderRow {
                    label: "Strength"
                    from: 0
                    to: 100
                    value: core.nightLightStrength
                    suffix: " %"
                    accentColor: Theme.accentViolet
                    enabledControl: core.nightLightEnabled
                    onMoved: function(value) { core.nightLightStrength = value }
                }
            }

            Card {
                title: "Low blue light & dimming"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                ToggleRow {
                    label: "Low blue light"
                    checked: core.lowBlueLightEnabled
                    activeColor: Theme.warn
                    onActivated: function(value) { core.lowBlueLightEnabled = value }
                }
                SliderRow {
                    label: "Blue reduction"
                    from: 0
                    to: 100
                    value: core.lowBlueLightLevel
                    suffix: " %"
                    accentColor: Theme.warn
                    enabledControl: core.lowBlueLightEnabled
                    onMoved: function(value) { core.lowBlueLightLevel = value }
                }
                ToggleRow {
                    label: "Software dimming"
                    description: "Dim below the monitor minimum at night."
                    checked: core.softwareDimmingEnabled
                    activeColor: Theme.accent
                    onActivated: function(value) { core.softwareDimmingEnabled = value }
                }
                SliderRow {
                    label: "Brightness floor"
                    from: 5
                    to: 100
                    value: core.softwareDimmingLevel
                    suffix: " %"
                    accentColor: Theme.accent
                    enabledControl: core.softwareDimmingEnabled
                    onMoved: function(value) { core.softwareDimmingLevel = value }
                }
            }
        }

        // -- comfort -----------------------------------------------------
        Card {
            title: "Comfort & accessibility"
            Layout.fillWidth: true
            ToggleRow {
                label: "Warm tint"
                description: "A gentle warm shift for long reading sessions."
                checked: core.warmTintEnabled
                activeColor: Theme.warn
                onActivated: function(value) { core.warmTintEnabled = value }
            }
            SliderRow {
                label: "Warm tint strength"
                from: 0
                to: 100
                value: core.warmTintStrength
                suffix: " %"
                accentColor: Theme.warn
                enabledControl: core.warmTintEnabled
                onMoved: function(value) { core.warmTintStrength = value }
            }
            ToggleRow {
                label: "Text clarity boost"
                description: "A mild contrast/gamma adjustment for text legibility."
                checked: core.clearTypeEnabled
                activeColor: Theme.accentBlue
                onActivated: function(value) { core.clearTypeEnabled = value }
            }
            ToggleRow {
                label: "Color weakness mode"
                description: "Red/green separation filter for easier reading of charts and colour cues."
                checked: core.colorWeaknessEnabled
                activeColor: Theme.accentCoral
                onActivated: function(value) { core.colorWeaknessEnabled = value }
            }
            SliderRow {
                label: "Filter strength"
                from: 0
                to: 100
                value: core.colorWeaknessStrength
                suffix: " %"
                accentColor: Theme.accentCoral
                enabledControl: core.colorWeaknessEnabled
                onMoved: function(value) { core.colorWeaknessStrength = value }
            }
        }

        // -- circadian ---------------------------------------------------
        Card {
            title: "Circadian schedule"
            subtitle: "Optional clock-based warmth ramp from day to night"
            Layout.fillWidth: true
            ToggleRow {
                label: "Follow the time of day"
                description: "Shift from a neutral day temperature to a warm night temperature."
                checked: core.circadianEnabled
                activeColor: Theme.accentViolet
                onActivated: function(value) { core.circadianEnabled = value }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.gap
                SliderRow {
                    label: "Day temperature"
                    from: 4000
                    to: 10000
                    stepSize: 100
                    value: core.circadianDayTemperature
                    suffix: " K"
                    accentColor: Theme.accentBlue
                    enabledControl: core.circadianEnabled
                    onMoved: function(value) { core.circadianDayTemperature = value }
                }
                SliderRow {
                    label: "Night temperature"
                    from: 2000
                    to: 6000
                    stepSize: 100
                    value: core.circadianNightTemperature
                    suffix: " K"
                    accentColor: Theme.accentViolet
                    enabledControl: core.circadianEnabled
                    onMoved: function(value) { core.circadianNightTemperature = value }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.gap
                TextField {
                    text: core.circadianSunrise
                    enabled: core.circadianEnabled
                    placeholderText: "Sunrise HH:MM"
                    placeholderTextColor: Theme.textMuted
                    color: Theme.text
                    Layout.fillWidth: true
                    background: Rectangle {
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: parent.activeFocus ? Theme.accent : Theme.border
                        radius: Theme.radiusSmall
                    }
                    onEditingFinished: core.circadianSunrise = text
                }
                TextField {
                    text: core.circadianSunset
                    enabled: core.circadianEnabled
                    placeholderText: "Sunset HH:MM"
                    placeholderTextColor: Theme.textMuted
                    color: Theme.text
                    Layout.fillWidth: true
                    background: Rectangle {
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: parent.activeFocus ? Theme.accent : Theme.border
                        radius: Theme.radiusSmall
                    }
                    onEditingFinished: core.circadianSunset = text
                }
            }
            Text {
                text: core.circadianEnabled
                      ? ("Current phase: " + core.circadianPhase + "  •  "
                         + core.circadianCurrentTemperature + " K")
                      : "Disabled"
                color: Theme.textDim
                font.pixelSize: Theme.fontSmall
            }
        }

        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                text: "Reset all software effects"
                danger: true
                onClicked: core.resetEffects()
            }
            Item { Layout.fillWidth: true }
        }

        Item { implicitHeight: 8 }
    }
}
