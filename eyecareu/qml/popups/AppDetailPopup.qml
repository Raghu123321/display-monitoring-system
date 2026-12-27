import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../theme"
import "../components"

Item {
    id: popup

    readonly property var detail: core.selectedAppDetail || ({})
    readonly property bool isShowing: core.selectedAppName.length > 0 && detail.name !== undefined
    property bool confirmEnd: false
    property string actionFeedback: ""

    visible: isShowing
    anchors.fill: parent
    z: 90

    onIsShowingChanged: {
        confirmEnd = false
        actionFeedback = ""
    }

    Timer {
        id: confirmResetTimer
        interval: 4000
        onTriggered: popup.confirmEnd = false
    }

    // Dim backdrop.
    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: 0.58
        MouseArea {
            anchors.fill: parent
            onClicked: core.closeAppDetail()
        }
    }

    // Centered dialog card.
    Rectangle {
        id: dialog
        width: Math.min(parent.width - 48, 660)
        height: Math.min(parent.height - 48, contentCol.implicitHeight + 32)
        anchors.centerIn: parent
        radius: Theme.radius
        color: Theme.surface
        border.width: 1
        border.color: Theme.border
        clip: true

        // Prevent clicks inside dialog from closing backdrop.
        MouseArea { anchors.fill: parent }

        Flickable {
            anchors.fill: parent
            anchors.margins: 16
            contentWidth: width
            contentHeight: contentCol.implicitHeight
            clip: true
            ScrollBar.vertical: ScrollBar {}

            ColumnLayout {
                id: contentCol
                width: parent.width
                spacing: Theme.gap

                // -- Header ------------------------------------------------
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        RowLayout {
                            spacing: 8
                            Text {
                                text: popup.detail.name || "-"
                                color: Theme.text
                                font.pixelSize: Theme.fontHeading
                                font.bold: true
                            }
                            Chip {
                                text: popup.detail.is_open ? "OPEN" : "CLOSED"
                                tint: popup.detail.is_open ? Theme.accentSoft : Theme.surfaceAlt
                                textColor: popup.detail.is_open ? Theme.accent : Theme.textDim
                                borderColor: popup.detail.is_open ? Theme.accent : Theme.borderSubtle
                            }
                            Chip {
                                text: (popup.detail.category || "app").toUpperCase()
                                tint: popup.detail.category === "system" ? Theme.accentVioletSoft : Theme.accentBlueSoft
                                textColor: popup.detail.category === "system" ? Theme.accentViolet : Theme.accentBlue
                                borderColor: "transparent"
                            }
                        }

                        Text {
                            text: (popup.detail.day ? (popup.detail.day + "  •  ") : "")
                                  + (popup.detail.is_open
                                     ? ("Running " + (popup.detail.count || 1) + " process(es)  •  Started " + (popup.detail.started || "-"))
                                     : ("Closed  •  Last seen " + (popup.detail.last_seen || "-")))
                                  + "  •  First seen " + (popup.detail.first_seen || "-")
                            color: Theme.textDim
                            font.pixelSize: Theme.fontSmall
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }

                    ActionButton {
                        text: "✕"
                        horizontalPadding: 10
                        verticalPadding: 6
                        onClicked: core.closeAppDetail()
                    }
                }

                // -- Summary KPI pills -------------------------------------
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        radius: Theme.radiusSmall
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: Theme.borderSubtle
                        implicitHeight: 54
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 1
                            Text { text: "OPEN TODAY"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true }
                            Text { text: popup.detail.open_today_label || "0m"; color: Theme.accent; font.pixelSize: Theme.fontTitle; font.bold: true }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: Theme.radiusSmall
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: Theme.borderSubtle
                        implicitHeight: 54
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 1
                            Text { text: "CURRENT RUN"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true }
                            Text { text: popup.detail.uptime_label || "-"; color: Theme.accentBlue; font.pixelSize: Theme.fontTitle; font.bold: true }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: Theme.radiusSmall
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: Theme.borderSubtle
                        implicitHeight: 54
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 1
                            Text { text: "SESSIONS"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true }
                            Text { text: String(popup.detail.sessions || 0); color: Theme.warn; font.pixelSize: Theme.fontTitle; font.bold: true }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: Theme.radiusSmall
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: Theme.borderSubtle
                        implicitHeight: 54
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 1
                            Text { text: "SAMPLES"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true }
                            Text { text: String(popup.detail.samples || 0); color: Theme.text; font.pixelSize: Theme.fontTitle; font.bold: true }
                        }
                    }
                }

                // -- Today's Min / Avg / Max table -------------------------
                Rectangle {
                    Layout.fillWidth: true
                    radius: Theme.radiusSmall
                    color: Theme.dark ? "#0f141b" : Theme.surfaceAlt
                    border.width: 1
                    border.color: Theme.borderSubtle
                    implicitHeight: statsCol.implicitHeight + 16

                    ColumnLayout {
                        id: statsCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "RESOURCE"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.fillWidth: true }
                            Text { text: "CURRENT"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 96; horizontalAlignment: Text.AlignRight }
                            Text { text: "MIN"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: "AVG"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: "MAX"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                        // CPU row
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "CPU"; color: Theme.text; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.fillWidth: true }
                            Text { text: popup.detail.is_open ? ((popup.detail.cpu_percent || 0).toFixed(1) + "%") : "-"; color: Theme.accentBlue; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.preferredWidth: 96; horizontalAlignment: Text.AlignRight }
                            Text { text: (popup.detail.cpu_min || 0).toFixed(1) + "%"; color: Theme.textDim; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: (popup.detail.cpu_avg || 0).toFixed(1) + "%"; color: Theme.text; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: (popup.detail.cpu_max || 0).toFixed(1) + "%"; color: Theme.warn; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                        }

                        // RAM row
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "RAM"; color: Theme.text; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.fillWidth: true }
                            Text { text: popup.detail.is_open ? (Math.round(popup.detail.ram_mb || 0) + " MB") : "-"; color: Theme.accentViolet; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.preferredWidth: 96; horizontalAlignment: Text.AlignRight }
                            Text { text: Math.round(popup.detail.ram_min_mb || 0) + " MB"; color: Theme.textDim; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: Math.round(popup.detail.ram_avg_mb || 0) + " MB"; color: Theme.text; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: Math.round(popup.detail.ram_max_mb || 0) + " MB"; color: Theme.warn; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                        }

                        // Disk row
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Disk R/W"; color: Theme.text; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.fillWidth: true }
                            Text { text: popup.detail.is_open ? (popup.detail.disk_label || "N/A") : "-"; color: Theme.accent; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.preferredWidth: 96; horizontalAlignment: Text.AlignRight }
                            Text { text: popup.detail.disk_min_label || "N/A"; color: Theme.textDim; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: popup.detail.disk_avg_label || "N/A"; color: Theme.text; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: popup.detail.disk_max_label || "N/A"; color: Theme.warn; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                        }

                        // GPU row
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "GPU"; color: Theme.text; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.fillWidth: true }
                            Text { text: popup.detail.is_open ? (popup.detail.gpu_label || "N/A") : "-"; color: Theme.accentCoral; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 96; horizontalAlignment: Text.AlignRight }
                            Text { text: popup.detail.gpu_min_label || "N/A"; color: Theme.textDim; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: popup.detail.gpu_avg_label || "N/A"; color: Theme.text; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: popup.detail.gpu_max_label || "N/A"; color: Theme.textDim; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                        }

                        // Net row
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Internet"; color: Theme.text; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.fillWidth: true }
                            Text { text: popup.detail.is_open ? (popup.detail.net_label || "N/A") : "-"; color: Theme.warn; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.preferredWidth: 96; horizontalAlignment: Text.AlignRight }
                            Text { text: popup.detail.net_min_label || "N/A"; color: Theme.textDim; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: popup.detail.net_avg_label || "N/A"; color: Theme.text; font.pixelSize: Theme.fontSmall; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                            Text { text: popup.detail.net_max_label || "N/A"; color: Theme.warn; font.pixelSize: Theme.fontSmall; font.bold: true; Layout.preferredWidth: 88; horizontalAlignment: Text.AlignRight }
                        }
                    }
                }

                // -- Mini sparklines ---------------------------------------
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.gap

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Text {
                            text: "Recent CPU (%)"
                            color: Theme.textDim
                            font.pixelSize: Theme.fontTiny
                            font.bold: true
                        }
                        Sparkline {
                            Layout.fillWidth: true
                            implicitHeight: 68
                            values: popup.detail.cpu_history || []
                            maxValue: 100
                            autoScale: true
                            maxPoints: 30
                            strokeColor: Theme.accentBlue
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Text {
                            text: "Recent RAM (MB)"
                            color: Theme.textDim
                            font.pixelSize: Theme.fontTiny
                            font.bold: true
                        }
                        Sparkline {
                            Layout.fillWidth: true
                            implicitHeight: 68
                            values: popup.detail.ram_history || []
                            autoScale: true
                            maxPoints: 30
                            strokeColor: Theme.accentViolet
                        }
                    }
                }

                // -- Time across days --------------------------------------
                Rectangle {
                    visible: (popup.detail.day_history || []).length > 0
                    Layout.fillWidth: true
                    radius: Theme.radiusSmall
                    color: Theme.dark ? "#0f141b" : Theme.surfaceAlt
                    border.width: 1
                    border.color: Theme.borderSubtle
                    implicitHeight: daysCol.implicitHeight + 16

                    ColumnLayout {
                        id: daysCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 5

                        Text {
                            text: "TIME ACROSS DAYS"
                            color: Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                        }

                        Repeater {
                            model: popup.detail.day_history || []
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 8

                                Text {
                                    text: modelData.day
                                    color: modelData.day === popup.detail.day ? Theme.accent : Theme.textDim
                                    font.pixelSize: Theme.fontTiny
                                    font.bold: modelData.day === popup.detail.day
                                    Layout.preferredWidth: 82
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 7
                                    radius: 3
                                    clip: true
                                    color: Theme.surfaceAlt
                                    Rectangle {
                                        height: parent.height
                                        radius: 3
                                        color: modelData.day === popup.detail.day ? Theme.accent : Theme.accentBlue
                                        width: parent.width * Math.max(0.03, Number(modelData.bar_ratio || 0))
                                    }
                                }
                                Text {
                                    text: modelData.open_today_label || "0s"
                                    color: Theme.text
                                    font.pixelSize: Theme.fontTiny
                                    font.bold: true
                                    Layout.preferredWidth: 64
                                    horizontalAlignment: Text.AlignRight
                                }
                                Text {
                                    text: (modelData.sessions || 0) + " sess"
                                    color: Theme.textMuted
                                    font.pixelSize: Theme.fontTiny - 1
                                    Layout.preferredWidth: 48
                                    horizontalAlignment: Text.AlignRight
                                }
                            }
                        }
                    }
                }

                // -- Footer note + actions ---------------------------------
                Text {
                    text: popup.detail.is_open && (popup.detail.pids || []).length > 0
                          ? ("PIDs: " + popup.detail.pids.slice(0, 12).join(", ")
                             + (popup.detail.pids.length > 12 ? " …" : "")
                             + (popup.detail.disk_label !== "N/A"
                                ? ("  •  Disk R: " + popup.detail.disk_read_label + " W: " + popup.detail.disk_write_label)
                                : "  •  Start eyecareu-metrics.service for system-process Disk/Net")
                             + (popup.detail.net_label !== "N/A"
                                ? ("  •  Net ↓: " + popup.detail.net_rx_label + " ↑: " + popup.detail.net_tx_label)
                                : "")
                             + ((popup.detail.gpu_vram_mb || 0) > 0
                                ? ("  •  VRAM: " + Math.round(popup.detail.gpu_vram_mb) + " MB")
                                : ""))
                          : "Per-app Network uses ss/eBPF; GPU uses DRM fdinfo (AMD/newer Intel) or nvidia-smi."
                    color: Theme.textMuted
                    font.pixelSize: Theme.fontTiny
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                Text {
                    visible: popup.actionFeedback.length > 0
                    text: popup.actionFeedback
                    color: Theme.warn
                    font.pixelSize: Theme.fontSmall
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ActionButton {
                        visible: popup.detail.is_open === true
                        danger: true
                        text: popup.confirmEnd ? "Confirm End Task" : "End task"
                        onClicked: {
                            if (popup.confirmEnd) {
                                popup.confirmEnd = false
                                confirmResetTimer.stop()
                                popup.actionFeedback = core.endAppTask(popup.detail.name, false)
                            } else {
                                popup.confirmEnd = true
                                confirmResetTimer.restart()
                            }
                        }
                    }

                    ActionButton {
                        visible: popup.detail.is_open === true && popup.confirmEnd
                        danger: true
                        text: "Force kill"
                        onClicked: {
                            popup.confirmEnd = false
                            confirmResetTimer.stop()
                            popup.actionFeedback = core.endAppTask(popup.detail.name, true)
                        }
                    }

                    Item { Layout.fillWidth: true }

                    ActionButton {
                        text: "Close"
                        onClicked: core.closeAppDetail()
                    }
                }
            }
        }
    }
}
