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
        function onStatusMessageChanged() {
            if (core.statusMessage !== "")
                page.pendingMode = -1
        }
    }

    Timer {
        interval: 6000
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

        Card {
            title: "Monitor"
            Layout.fillWidth: true

            ComboBox {
                id: monitorCombo
                Layout.fillWidth: true
                model: core.monitors
                textRole: "name"
                implicitHeight: 38
                currentIndex: {
                    var list = core.monitors
                    for (var i = 0; i < list.length; i++) {
                        if (list[i].displayId === core.selectedDisplayId) return i
                    }
                    return list.length > 0 ? 0 : -1
                }
                background: Rectangle {
                    color: Theme.surfaceAlt
                    border.width: 1
                    border.color: monitorCombo.pressed || monitorCombo.hovered ? Theme.accent : Theme.border
                    radius: Theme.radiusSmall
                }
                contentItem: Text {
                    leftPadding: 12
                    rightPadding: 28
                    text: monitorCombo.displayText
                    color: Theme.text
                    font.pixelSize: Theme.fontBase
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                indicator: Text {
                    x: monitorCombo.width - width - 12
                    y: (monitorCombo.height - height) / 2
                    text: "\u25BE"
                    color: Theme.textDim
                    font.pixelSize: 13
                }
                popup: Popup {
                    y: monitorCombo.height + 4
                    width: monitorCombo.width
                    padding: 4
                    background: Rectangle {
                        color: Theme.surface
                        border.color: Theme.border
                        border.width: 1
                        radius: Theme.radiusSmall
                    }
                    contentItem: ListView {
                        clip: true
                        implicitHeight: contentHeight
                        model: monitorCombo.popup.visible ? monitorCombo.delegateModel : null
                    }
                }
                delegate: ItemDelegate {
                    required property var modelData
                    required property int index
                    width: monitorCombo.width - 8
                    contentItem: Text {
                        text: modelData.name
                        color: highlighted ? Theme.accent : Theme.text
                        font.pixelSize: Theme.fontBase
                        elide: Text.ElideRight
                    }
                    highlighted: monitorCombo.highlightedIndex === index
                    background: Rectangle {
                        radius: 6
                        color: highlighted ? Theme.accentSoft : "transparent"
                    }
                }
                onActivated: function (index) {
                    if (index >= 0 && index < core.monitors.length)
                        core.selectedDisplayId = core.monitors[index].displayId
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Chip {
                    text: core.selectedMonitor.manufacturer || "Display"
                    tint: Theme.accentSoft
                    textColor: Theme.accent
                    borderColor: "transparent"
                }
                Chip {
                    text: core.selectedMonitor.online ? "DDC/CI online"
                          : (core.selectedMonitor.backlight ? "backlight" : "offline")
                    tint: core.selectedMonitor.online ? Theme.accentSoft : Theme.warnSoft
                    textColor: core.selectedMonitor.online ? Theme.accent : Theme.warn
                    borderColor: "transparent"
                }
                Chip {
                    visible: core.selectedMonitor.model && core.selectedMonitor.model.length > 0
                    text: core.selectedMonitor.model
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: "Firmware: " + (core.selectedMonitor.firmware || "-")
                    color: Theme.textDim
                    font.pixelSize: Theme.fontSmall
                }
            }
        }

        Card {
            title: "Hardware controls (DDC/CI)"
            Layout.fillWidth: true

            SliderRow {
                label: "Brightness"
                suffix: " %"
                value: core.selectedMonitor.brightness !== undefined ? core.selectedMonitor.brightness : 0
                enabledControl: core.selectedMonitor.brightnessSupported === true
                onMoved: function(value) { core.setBrightness(core.selectedDisplayId, value) }
            }

            SliderRow {
                label: "Volume"
                suffix: " %"
                value: core.selectedMonitor.volume !== undefined ? core.selectedMonitor.volume : 0
                enabledControl: core.selectedMonitor.volumeSupported === true
                onMoved: function(value) { core.setVolume(core.selectedDisplayId, value) }
            }

            ToggleRow {
                visible: core.selectedMonitor.volumeSupported === true
                label: "Mute"
                checked: core.selectedMonitor.muted === true
                onActivated: function(value) { core.setMuted(core.selectedDisplayId, value) }
            }

            Text {
                text: "Picture mode"
                color: Theme.text
                font.pixelSize: Theme.fontBase
                font.bold: true
                Layout.fillWidth: true
                Layout.topMargin: 4
            }

            Flow {
                Layout.fillWidth: true
                visible: core.selectedMonitor.colorModeSupported === true
                spacing: 8

                Repeater {
                    model: core.pictureModes

                    Rectangle {
                        id: modeButton
                        required property var modelData
                        readonly property bool active: page.shownMode === modelData.value
                        width: modeText.implicitWidth + 28
                        height: 36
                        radius: Theme.radiusSmall
                        color: active
                               ? Theme.accent
                               : (modeHover.containsMouse ? Theme.surfaceHover : Theme.surfaceAlt)
                        border.width: 1
                        border.color: active
                                      ? Theme.accent
                                      : (modeHover.containsMouse ? Theme.accent : Theme.border)

                        Behavior on color { ColorAnimation { duration: 110 } }

                        Text {
                            id: modeText
                            anchors.centerIn: parent
                            text: modelData.label
                            color: modeButton.active ? "#0d1117" : Theme.text
                            font.pixelSize: Theme.fontBase
                            font.bold: modeButton.active
                        }

                        MouseArea {
                            id: modeHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                page.pendingMode = modelData.value
                                core.setColorMode(core.selectedDisplayId,
                                                  modelData.value)
                            }
                        }
                    }
                }
            }

            Text {
                visible: core.selectedMonitor.colorModeSupported === true
                         && core.pictureModes.length === 0
                text: "Reading the picture-mode list from the display\u2026"
                color: Theme.textDim
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Text {
                visible: core.selectedMonitor.colorModeSupported !== true
                text: "This display does not report a picture-mode list (VCP 0xDC)."
                color: Theme.textDim
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            Text {
                visible: core.selectedMonitor.online !== true
                         && core.selectedMonitor.backlight !== true
                text: "This display is not answering DDC/CI, so brightness, volume and picture "
                      + "mode cannot be changed. Common causes:\n"
                      + "  • your user has no permission for /dev/i2c-*;\n"
                      + "  • DDC/CI is disabled in the monitor's OSD menu;\n"
                      + "  • the connector does not carry a DDC channel.\n"
                      + (core.selectedMonitor.error
                         ? "\nLast error: " + core.selectedMonitor.error
                         : "")
                color: Theme.warn
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        Card {
            title: "Panel information"
            Layout.fillWidth: true
            GridLayout {
                columns: 2
                columnSpacing: Theme.gap * 2
                rowSpacing: 8
                Layout.fillWidth: true
                Text { text: "Connector"; color: Theme.textDim; font.pixelSize: Theme.fontSmall }
                Text { text: core.selectedMonitor.connector || "-"; color: Theme.text; font.pixelSize: Theme.fontSmall }
                Text { text: "Serial"; color: Theme.textDim; font.pixelSize: Theme.fontSmall }
                Text { text: core.selectedMonitor.serial || "-"; color: Theme.text; font.pixelSize: Theme.fontSmall }
                Text { text: "Physical size"; color: Theme.textDim; font.pixelSize: Theme.fontSmall }
                Text {
                    text: core.selectedMonitor.widthMm
                          ? (core.selectedMonitor.widthMm + " x " + core.selectedMonitor.heightMm + " mm")
                          : "-"
                    color: Theme.text
                    font.pixelSize: Theme.fontSmall
                }
                Text { text: "Capabilities"; color: Theme.textDim; font.pixelSize: Theme.fontSmall }
                Text {
                    text: (core.selectedMonitor.capabilities || []).join(", ") || "-"
                    color: Theme.text
                    font.pixelSize: Theme.fontSmall
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }
        }

        Item { implicitHeight: 8 }
    }
}
