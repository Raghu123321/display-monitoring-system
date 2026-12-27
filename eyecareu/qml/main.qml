import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import "theme"
import "components"
import "pages"
import "popups"

ApplicationWindow {
    id: window

    width: 1080
    height: 740
    minimumWidth: 900
    minimumHeight: 580
    visible: true
    title: appName
    color: Theme.bg

    Binding {
        target: Theme
        property: "dark"
        value: core.darkTheme
    }

    property int currentPage: 0
    property var navModel: [
        { label: "Home",      icon: "\u2302", source: "pages/HomePage.qml" },
        { label: "Eye care",  icon: "\u25C9", source: "pages/EffectsPage.qml" },
        { label: "Display",   icon: "\u25A3", source: "pages/DisplayPage.qml" },
        { label: "Timers",    icon: "\u25F7", source: "pages/TimersPage.qml" },
        { label: "Reminders", icon: "\u25CE", source: "pages/RemindersPage.qml" },
        { label: "Report",    icon: "\u25A4", source: "pages/ReportPage.qml" },
        { label: "Task mgr",  icon: "\u25A6", source: "pages/TaskManagerPage.qml" },
        { label: "Settings",  icon: "\u2699", source: "pages/SettingsPage.qml" }
    ]

    header: ToolBar {
        implicitHeight: 54
        background: Rectangle {
            color: Theme.sidebar
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Theme.borderSubtle
            }
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.pad
            anchors.rightMargin: Theme.pad
            spacing: 10

            // Brand mark + emerald status dot.
            Rectangle {
                width: 10
                height: 10
                radius: 5
                color: core.selectedMonitor.online === true ? Theme.accent : Theme.warn
            }

            Text {
                text: appName
                color: Theme.text
                font.pixelSize: Theme.fontHeading
                font.bold: true
            }

            Chip {
                text: "v" + appVersion
                tint: Theme.surfaceAlt
                textColor: Theme.textDim
                borderColor: Theme.borderSubtle
            }

            Item { Layout.fillWidth: true }

            Chip {
                visible: core.activeQuickMode.length > 0
                text: core.activeQuickMode.toUpperCase()
                tint: core.activeQuickMode === "coding" ? Theme.accentBlueSoft
                      : (core.activeQuickMode === "gaming" ? Theme.accentCoralSoft
                         : (core.activeQuickMode === "night" ? Theme.accentVioletSoft
                            : Theme.accentSoft))
                textColor: core.activeQuickMode === "coding" ? Theme.accentBlue
                           : (core.activeQuickMode === "gaming" ? Theme.accentCoral
                              : (core.activeQuickMode === "night" ? Theme.accentViolet
                                 : Theme.accent))
                borderColor: "transparent"
            }

            Chip {
                visible: core.monitors.length > 0
                text: (core.selectedMonitorName || "no display")
                      + (core.selectedMonitor.brightnessSupported === true
                         ? ("  •  " + core.selectedMonitor.brightness + "%")
                         : "")
                tint: Theme.accentSoft
                textColor: Theme.accent
                borderColor: "transparent"
            }

            Chip {
                text: core.backendName + " • " + core.sessionType
                tint: Theme.surfaceAlt
                textColor: Theme.textDim
                borderColor: Theme.borderSubtle
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // -- navigation sidebar ------------------------------------------
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: 200
            color: Theme.sidebar

            Rectangle {
                anchors.right: parent.right
                width: 1
                height: parent.height
                color: Theme.borderSubtle
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 4

                Text {
                    text: "CONTROL"
                    color: Theme.textMuted
                    font.pixelSize: Theme.fontTiny - 1
                    font.bold: true
                    font.letterSpacing: 1.0
                    Layout.leftMargin: 12
                    Layout.topMargin: 6
                    Layout.bottomMargin: 4
                }

                Repeater {
                    model: window.navModel
                    delegate: Rectangle {
                        id: navItem
                        required property int index
                        required property var modelData
                        readonly property bool selected: window.currentPage === index

                        Layout.fillWidth: true
                        height: 40
                        radius: Theme.radiusSmall
                        color: selected
                               ? Theme.accentSoft
                               : (navMouse.containsMouse ? Theme.surfaceAlt : "transparent")

                        Behavior on color { ColorAnimation { duration: 110 } }

                        Rectangle {
                            visible: navItem.selected
                            width: 3
                            height: 20
                            radius: 2
                            color: Theme.accent
                            anchors.left: parent.left
                            anchors.leftMargin: 3
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 10
                            spacing: 10

                            Text {
                                text: navItem.modelData.icon
                                color: navItem.selected ? Theme.accent : Theme.textMuted
                                font.pixelSize: 15
                                Layout.preferredWidth: 18
                                horizontalAlignment: Text.AlignHCenter
                            }
                            Text {
                                text: navItem.modelData.label
                                color: navItem.selected ? Theme.accent : Theme.text
                                font.pixelSize: Theme.fontBase
                                font.bold: navItem.selected
                                Layout.fillWidth: true
                            }
                        }

                        MouseArea {
                            id: navMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                core.closeDayDetail()
                                window.currentPage = navItem.index
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                // Compact hotkey / tray tip card.
                Rectangle {
                    Layout.fillWidth: true
                    radius: Theme.radiusSmall
                    color: Theme.surface
                    border.width: 1
                    border.color: Theme.borderSubtle
                    implicitHeight: tipCol.implicitHeight + 16

                    ColumnLayout {
                        id: tipCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 3
                        Text {
                            text: "TRAY & HOTKEYS"
                            color: Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                            font.letterSpacing: 0.6
                        }
                        Text {
                            text: "Scroll tray icon: ±5% brightness"
                            color: Theme.textDim
                            font.pixelSize: Theme.fontTiny
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                        Text {
                            text: "CLI: --mode coding|gaming|night"
                            color: Theme.textDim
                            font.pixelSize: Theme.fontTiny
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    Layout.topMargin: 4
                    text: core.statusMessage
                    color: Theme.warn
                    font.pixelSize: Theme.fontTiny
                    wrapMode: Text.WordWrap
                    visible: core.statusMessage.length > 0
                }
            }
        }

        // -- page content ------------------------------------------------
        Loader {
            id: pageLoader
            Layout.fillWidth: true
            Layout.fillHeight: true
            source: core.selectedDay.length > 0
                    ? "pages/DayDetailPage.qml"
                    : window.navModel[window.currentPage].source
        }
    }

    // -- reminder toast ---------------------------------------------------
    ReminderToast {
        id: toast
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
    }

    Connections {
        target: core
        function onReminderTriggered(kind, title, message) {
            toast.show(kind, title, message)
        }
    }

    // -- break overlay ----------------------------------------------------
    BreakOverlay { }

    // -- shared app detail popup (Report & Task Manager) ------------------
    AppDetailPopup { }

    // -- software-effects overlay (Wayland / sessions without colour ramps)
    Window {
        id: screenOverlay
        visible: core.screenOverlayVisible
        flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput
               | Qt.WindowStaysOnTopHint | Qt.Tool | Qt.WindowDoesNotAcceptFocus
        color: "transparent"
        x: 0
        y: 0
        width: Screen.width
        height: Screen.height

        Rectangle {
            anchors.fill: parent
            color: core.screenOverlayColor
        }
    }

    onClosing: function (close) {
        if (core.closeToTray) {
            close.accepted = false
            window.hide()
        } else {
            core.shutdown()
        }
    }
}
