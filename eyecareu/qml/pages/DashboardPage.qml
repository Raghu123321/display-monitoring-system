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

    readonly property var summary: core.systemSummary || ({})
    readonly property var weekList: core.weekData || []
    readonly property string todayIso: weekList.length > 0 ? (weekList[weekList.length - 1].day || "") : ""
    readonly property var topAppToday: (core.weekTopApps || ({}))[todayIso] || null
    readonly property var topLiveApps: (core.processList || []).slice(0, 5)
    readonly property color goalColor: core.goalPercent > 100
                                       ? Theme.danger
                                       : (core.goalPercent >= 80 ? Theme.warn : Theme.accent)

    function greetingText() {
        var h = new Date().getHours()
        if (h < 12) return "Good morning"
        if (h < 17) return "Good afternoon"
        return "Good evening"
    }

    function formatRamGb(mb) {
        var val = Number(mb) || 0
        if (val >= 1024) return (val / 1024).toFixed(1) + " GB"
        return Math.round(val) + " MB"
    }

    Component.onCompleted: core.taskManagerActive = true
    Component.onDestruction: core.taskManagerActive = false

    ScrollBar.vertical: ScrollBar {}

    ColumnLayout {
        id: column
        x: Theme.pad
        y: Theme.pad
        width: page.width - Theme.pad * 2
        spacing: Theme.gap

        // -- Hero welcome bar --------------------------------------------
        Rectangle {
            Layout.fillWidth: true
            radius: Theme.radius
            color: Theme.surface
            border.width: 1
            border.color: Theme.border
            implicitHeight: heroRow.implicitHeight + 24
            clip: true

            RowLayout {
                id: heroRow
                anchors.fill: parent
                anchors.margins: 12
                spacing: Theme.gap

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 0
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: page.greetingText() + "  •  PC Dashboard"
                        color: Theme.text
                        font.pixelSize: Theme.fontHeading
                        font.bold: true
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "Uptime " + (page.summary.system_uptime_label || "-")
                              + "  •  " + (page.summary.process_count || 0) + " processes"
                              + (page.summary.cpu_temp_c >= 0 ? ("  •  CPU " + Math.round(page.summary.cpu_temp_c) + "°C") : "")
                              + (page.summary.gpu_temp_c >= 0 ? ("  •  GPU " + Math.round(page.summary.gpu_temp_c) + "°C") : "")
                        color: Theme.textDim
                        font.pixelSize: Theme.fontSmall
                        elide: Text.ElideRight
                    }
                }

                ActionButton {
                    text: "Task Manager →"
                    primary: true
                    horizontalPadding: 12
                    verticalPadding: 6
                    onClicked: window.navigateTo(6)
                }
                ActionButton {
                    text: "Report →"
                    horizontalPadding: 12
                    verticalPadding: 6
                    onClicked: window.navigateTo(5)
                }
            }
        }

        // -- Live PC Telemetry KPI Strip ---------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            StatCard {
                label: "CPU"
                value: ((page.summary.cpu_percent || 0).toFixed(1)) + "%"
                valueFontSize: 20
                caption: (page.summary.cpu_temp_c >= 0 ? (Math.round(page.summary.cpu_temp_c) + "°C  •  ") : "")
                         + (page.summary.cpu_cores || 1) + " cores"
                accent: (page.summary.cpu_percent || 0) >= 80 ? Theme.danger : Theme.accentBlue
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
            StatCard {
                label: "MEMORY"
                value: ((page.summary.ram_percent || 0).toFixed(0)) + "%"
                valueFontSize: 20
                caption: page.formatRamGb(page.summary.ram_used_mb) + " / " + page.formatRamGb(page.summary.ram_total_mb)
                accent: (page.summary.ram_percent || 0) >= 85 ? Theme.danger : Theme.accentViolet
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
            StatCard {
                label: "DISK"
                value: page.summary.disk_read_label || "0 B/s"
                valueFontSize: 20
                caption: "R: " + (page.summary.disk_read_label || "0 B/s") + "  W: " + (page.summary.disk_write_label || "0 B/s")
                accent: Theme.accent
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
            StatCard {
                label: "INTERNET"
                value: "↓ " + (page.summary.net_rx_label || "0 B/s")
                valueFontSize: 20
                caption: "↑ " + (page.summary.net_tx_label || "0 B/s")
                accent: Theme.warn
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
            StatCard {
                label: "GPU"
                value: page.summary.gpu_value || "N/A"
                valueFontSize: 20
                caption: page.summary.gpu_short_caption || "No sensor"
                accent: Theme.accentCoral
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
        }

        // -- Main 2-column row: PC Uptime + Display & Quick Modes --------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            // Left: Today's PC Uptime & Top App
            Card {
                title: "Today's PC uptime"
                subtitle: "Real system boot time  •  goal " + Theme.formatDuration(core.dailyGoalMinutes)
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 0
                Layout.minimumWidth: 0

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.gap

                    TimerRing {
                        progress: Math.min(1, core.goalPercent / 100)
                        centerText: core.goalPercent + "%"
                        caption: Theme.formatDuration(core.todayMinutes)
                        ringColor: page.goalColor
                        Layout.preferredWidth: 124
                        Layout.preferredHeight: 124
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        Layout.minimumWidth: 0
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: Theme.formatDuration(core.todayMinutes) + " on today"
                            color: Theme.text
                            font.pixelSize: Theme.fontTitle
                            font.bold: true
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            height: 6
                            radius: 3
                            clip: true
                            color: Theme.surfaceAlt
                            Rectangle {
                                height: parent.height
                                radius: 3
                                color: page.goalColor
                                width: parent.width * Math.min(1, core.goalPercent / 100)
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            radius: Theme.radiusSmall
                            color: topAppHover.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt
                            border.width: 1
                            border.color: Theme.borderSubtle
                            implicitHeight: topAppCol.implicitHeight + 12

                            ColumnLayout {
                                id: topAppCol
                                anchors.fill: parent
                                anchors.margins: 6
                                spacing: 1
                                Text {
                                    text: "MOST USED APP TODAY"
                                    color: Theme.textMuted
                                    font.pixelSize: Theme.fontTiny - 1
                                    font.bold: true
                                }
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: page.topAppToday && page.topAppToday.name
                                          ? (page.topAppToday.name + "  •  " + page.topAppToday.open_today_label)
                                          : "Collecting app usage..."
                                    color: Theme.accentBlue
                                    font.pixelSize: Theme.fontSmall
                                    font.bold: true
                                }
                            }

                            MouseArea {
                                id: topAppHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (page.topAppToday && page.topAppToday.name)
                                        core.openAppDetail(page.topAppToday.name)
                                }
                            }
                        }

                        ActionButton {
                            text: "View today's full app breakdown →"
                            horizontalPadding: 10
                            verticalPadding: 5
                            onClicked: if (page.todayIso) core.openDayDetail(page.todayIso)
                        }
                    }
                }
            }

            // Right: Display brightness + quick mode presets
            Card {
                title: "Display & quick modes"
                subtitle: core.selectedMonitorName || "No external monitor detected"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 0
                Layout.minimumWidth: 0

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    SliderRow {
                        label: "Brightness"
                        from: 0
                        to: 100
                        stepSize: 1
                        suffix: "%"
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
                        text: "-10"
                        horizontalPadding: 10
                        verticalPadding: 5
                        enabledControl: core.selectedMonitor.brightnessSupported === true
                        onClicked: core.adjustBrightness(-10)
                    }
                    ActionButton {
                        text: "+10"
                        horizontalPadding: 10
                        verticalPadding: 5
                        enabledControl: core.selectedMonitor.brightnessSupported === true
                        onClicked: core.adjustBrightness(10)
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 8
                    rowSpacing: 8

                    ActionButton {
                        text: "Coding"
                        active: core.activeQuickMode === "coding"
                        Layout.fillWidth: true
                        onClicked: core.applyQuickMode("coding")
                    }
                    ActionButton {
                        text: "Gaming"
                        active: core.activeQuickMode === "gaming"
                        Layout.fillWidth: true
                        onClicked: core.applyQuickMode("gaming")
                    }
                    ActionButton {
                        text: "Night Work"
                        active: core.activeQuickMode === "night"
                        Layout.fillWidth: true
                        onClicked: core.applyQuickMode("night")
                    }
                    ActionButton {
                        text: "Standard"
                        active: core.activeQuickMode === "standard"
                        Layout.fillWidth: true
                        onClicked: core.applyQuickMode("standard")
                    }
                }
            }
        }

        // -- Bottom 2-column row: Live Graphs + Top Apps & Timers --------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            // Left: Live resource sparklines
            Card {
                title: "Live system pulse"
                subtitle: "Real-time CPU, RAM & Internet sparklines"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 0
                Layout.minimumWidth: 0

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "CPU"; color: Theme.textDim; font.pixelSize: Theme.fontTiny; font.bold: true; Layout.preferredWidth: 52 }
                        Sparkline { Layout.fillWidth: true; implicitHeight: 46; values: page.summary.cpu_history || []; maxValue: 100; strokeColor: Theme.accentBlue }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "RAM"; color: Theme.textDim; font.pixelSize: Theme.fontTiny; font.bold: true; Layout.preferredWidth: 52 }
                        Sparkline { Layout.fillWidth: true; implicitHeight: 46; values: page.summary.ram_history || []; maxValue: 100; strokeColor: Theme.accentViolet }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "NET"; color: Theme.textDim; font.pixelSize: Theme.fontTiny; font.bold: true; Layout.preferredWidth: 52 }
                        Sparkline {
                            Layout.fillWidth: true
                            implicitHeight: 46
                            values: page.summary.net_rx_history || []
                            secondaryValues: page.summary.net_tx_history || []
                            autoScale: true
                            strokeColor: Theme.warn
                            secondaryColor: Theme.accentBlue
                        }
                    }
                }
            }

            // Right: Top 5 Live Apps + Quick Timers
            Card {
                title: "Top running apps"
                subtitle: "Click any app for Open/Closed status & daily min/avg/max"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 0
                Layout.minimumWidth: 0

                Repeater {
                    model: page.topLiveApps
                    delegate: Rectangle {
                        id: liveRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: 6
                        color: liveHover.containsMouse ? Theme.surfaceAlt : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 8

                            Text {
                                text: liveRow.modelData.name
                                color: Theme.text
                                font.pixelSize: Theme.fontSmall
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: (liveRow.modelData.cpu_percent || 0).toFixed(1) + "%"
                                color: Theme.accentBlue
                                font.pixelSize: Theme.fontTiny
                                Layout.preferredWidth: 46
                                horizontalAlignment: Text.AlignRight
                            }
                            Text {
                                text: Math.round(liveRow.modelData.ram_mb || 0) + " MB"
                                color: Theme.textDim
                                font.pixelSize: Theme.fontTiny
                                Layout.preferredWidth: 58
                                horizontalAlignment: Text.AlignRight
                            }
                            Text {
                                text: liveRow.modelData.net_label || "N/A"
                                color: (liveRow.modelData.net_bps || 0) > 0 ? Theme.warn : Theme.textMuted
                                font.pixelSize: Theme.fontTiny
                                Layout.preferredWidth: 66
                                horizontalAlignment: Text.AlignRight
                            }
                        }

                        MouseArea {
                            id: liveHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: core.openAppDetail(liveRow.modelData.name)
                        }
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

                    ActionButton {
                        text: "20-20-20  •  " + Theme.formatTimer(core.twentyRemaining)
                        active: core.twentyRunning
                        horizontalPadding: 10
                        verticalPadding: 5
                        Layout.fillWidth: true
                        onClicked: core.toggleTwenty()
                    }
                    ActionButton {
                        text: "Pomodoro  •  " + Theme.formatTimer(core.pomodoroRemaining)
                        active: core.pomodoroRunning
                        horizontalPadding: 10
                        verticalPadding: 5
                        Layout.fillWidth: true
                        onClicked: core.togglePomodoro()
                    }
                }
            }
        }

        Item { implicitHeight: 8 }
    }
}
