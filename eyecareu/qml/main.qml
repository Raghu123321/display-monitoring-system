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

    width: 1160
    height: 760
    minimumWidth: 900
    minimumHeight: 600
    visible: true
    title: appName
    color: Theme.bg

    Binding {
        target: Theme
        property: "dark"
        value: core.darkTheme
    }

    // -- ChatGPT-style collapsible + stretchable sidebar state -----------
    property bool sidebarOpen: true
    property int sidebarExpandedWidth: 224
    readonly property int sidebarCollapsedWidth: 62
    readonly property int sidebarMinWidth: 176
    readonly property int sidebarMaxWidth: 340
    property bool resizingSidebar: false

    function toggleSidebar() {
        window.sidebarOpen = !window.sidebarOpen
    }

    function navigateTo(index) {
        core.closeDayDetail()
        window.currentPage = index
    }

    Shortcut {
        sequence: "Ctrl+B"
        onActivated: window.toggleSidebar()
    }

    property int currentPage: 0
    property var navModel: [
        { label: "Dashboard", icon: "\u25EB", source: "pages/DashboardPage.qml" },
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
            anchors.leftMargin: 12
            anchors.rightMargin: Theme.pad
            spacing: 10

            // ChatGPT-style sidebar toggle button (◧).
            Rectangle {
                id: sidebarToggleBtn
                width: 34
                height: 34
                radius: Theme.radiusSmall
                color: toggleMouse.containsMouse ? Theme.surfaceAlt : "transparent"
                border.width: toggleMouse.containsMouse ? 1 : 0
                border.color: Theme.borderSubtle

                Behavior on color { ColorAnimation { duration: 110 } }

                Canvas {
                    id: toggleIcon
                    width: 18
                    height: 18
                    anchors.centerIn: parent
                    property color stroke: toggleMouse.containsMouse ? Theme.text : Theme.textDim
                    onStrokeChanged: requestPaint()
                    Component.onCompleted: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = stroke.toString()
                        ctx.lineWidth = 1.6
                        // Outer rounded panel frame
                        ctx.beginPath()
                        ctx.roundRect(1.5, 2.5, 15, 13, 2.8)
                        ctx.stroke()
                        // Vertical sidebar divider
                        ctx.beginPath()
                        ctx.moveTo(6.5, 2.5)
                        ctx.lineTo(6.5, 15.5)
                        ctx.stroke()
                        // Highlighted left rail when open
                        if (window.sidebarOpen) {
                            ctx.fillStyle = Theme.accent.toString()
                            ctx.fillRect(3.2, 4.4, 2.2, 9.2)
                        }
                    }
                    Connections {
                        target: window
                        function onSidebarOpenChanged() { toggleIcon.requestPaint() }
                    }
                    Connections {
                        target: Theme
                        function onDarkChanged() { toggleIcon.requestPaint() }
                    }
                }

                MouseArea {
                    id: toggleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: window.toggleSidebar()
                }

                ToolTip.visible: toggleMouse.containsMouse
                ToolTip.delay: 450
                ToolTip.text: (window.sidebarOpen ? "Collapse sidebar" : "Expand sidebar") + " (Ctrl+B)"
            }

            // SysCare geometric logo badge + wordmark.
            Image {
                source: "../assets/syscare-logo.svg"
                width: 28
                height: 28
                sourceSize: Qt.size(56, 56)
                smooth: true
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

        // -- Collapsible + Stretchable Sidebar (ChatGPT-style) -----------
        Rectangle {
            id: sidebar
            Layout.fillHeight: true
            Layout.preferredWidth: window.sidebarOpen
                                   ? window.sidebarExpandedWidth
                                   : window.sidebarCollapsedWidth
            color: Theme.sidebar
            clip: true

            Behavior on Layout.preferredWidth {
                enabled: !window.resizingSidebar
                NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
            }

            Rectangle {
                anchors.right: parent.right
                width: 1
                height: parent.height
                color: Theme.borderSubtle
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: window.sidebarOpen ? 10 : 8
                spacing: 4

                Text {
                    visible: window.sidebarOpen
                    text: "WORKSPACE"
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
                            anchors.leftMargin: window.sidebarOpen ? 14 : 0
                            anchors.rightMargin: window.sidebarOpen ? 10 : 0
                            spacing: window.sidebarOpen ? 10 : 0

                            Text {
                                text: navItem.modelData.icon
                                color: navItem.selected ? Theme.accent : Theme.textMuted
                                font.pixelSize: 16
                                Layout.preferredWidth: window.sidebarOpen ? 20 : parent.width
                                horizontalAlignment: Text.AlignHCenter
                            }
                            Text {
                                visible: window.sidebarOpen
                                text: navItem.modelData.label
                                color: navItem.selected ? Theme.accent : Theme.text
                                font.pixelSize: Theme.fontBase
                                font.bold: navItem.selected
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        MouseArea {
                            id: navMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: window.navigateTo(navItem.index)
                        }

                        ToolTip.visible: !window.sidebarOpen && navMouse.containsMouse
                        ToolTip.delay: 250
                        ToolTip.text: navItem.modelData.label
                    }
                }

                Item { Layout.fillHeight: true }

                // Expanded footer status card.
                Rectangle {
                    visible: window.sidebarOpen
                    Layout.fillWidth: true
                    radius: Theme.radiusSmall
                    color: Theme.surface
                    border.width: 1
                    border.color: Theme.borderSubtle
                    implicitHeight: tipCol.implicitHeight + 16
                    clip: true

                    ColumnLayout {
                        id: tipCol
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 3
                        RowLayout {
                            spacing: 6
                            Rectangle {
                                width: 7
                                height: 7
                                radius: 4
                                color: core.selectedMonitor.online === true ? Theme.accent : Theme.warn
                            }
                            Text {
                                text: core.selectedMonitor.online === true ? "Monitor connected" : "Standby"
                                color: Theme.text
                                font.pixelSize: Theme.fontTiny
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                        Text {
                            text: "Drag edge to resize  •  Ctrl+B toggle"
                            color: Theme.textDim
                            font.pixelSize: Theme.fontTiny - 1
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                    }
                }

                // Collapsed status dot.
                Rectangle {
                    visible: !window.sidebarOpen
                    Layout.alignment: Qt.AlignHCenter
                    Layout.bottomMargin: 6
                    width: 10
                    height: 10
                    radius: 5
                    color: core.selectedMonitor.online === true ? Theme.accent : Theme.warn
                }

                Text {
                    visible: window.sidebarOpen && core.statusMessage.length > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    Layout.topMargin: 4
                    text: core.statusMessage
                    color: Theme.warn
                    font.pixelSize: Theme.fontTiny
                    wrapMode: Text.WordWrap
                }
            }

            // Draggable right-edge resize/stretch handle.
            Rectangle {
                id: resizeHandle
                width: 7
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                color: "transparent"
                z: 10

                // Subtle highlight line when hovering or dragging.
                Rectangle {
                    width: 2
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    color: (handleMouse.containsMouse || window.resizingSidebar)
                           ? Theme.accent
                           : "transparent"
                    opacity: window.resizingSidebar ? 0.9 : 0.55
                    Behavior on color { ColorAnimation { duration: 120 } }
                }

                MouseArea {
                    id: handleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.SplitHCursor
                    property real startGlobalX: 0
                    property int startWidth: 0

                    onPressed: function(mouse) {
                        window.resizingSidebar = true
                        startGlobalX = mapToGlobal(mouse.x, mouse.y).x
                        startWidth = sidebar.width
                    }
                    onPositionChanged: function(mouse) {
                        if (!window.resizingSidebar) return
                        var curGlobalX = mapToGlobal(mouse.x, mouse.y).x
                        var nextW = Math.round(startWidth + (curGlobalX - startGlobalX))
                        if (nextW < 110) {
                            window.sidebarOpen = false
                        } else {
                            window.sidebarOpen = true
                            window.sidebarExpandedWidth = Math.max(
                                window.sidebarMinWidth,
                                Math.min(window.sidebarMaxWidth, nextW)
                            )
                        }
                    }
                    onReleased: window.resizingSidebar = false
                    onCanceled: window.resizingSidebar = false
                    onDoubleClicked: window.toggleSidebar()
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

    // -- shared app detail popup (Report, Day Detail & Task Manager) ------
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
