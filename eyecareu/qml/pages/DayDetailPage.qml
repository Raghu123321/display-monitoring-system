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

    property string appFilter: "apps"   // "apps" | "all" | "open" | "closed"
    property string sortKey: "time"     // "time" | "cpu_max" | "ram_max_mb" | "name"
    property string searchQuery: ""

    readonly property var dayData: core.dayDetailData || ({})
    readonly property var topApp: dayData.most_used_app || ({})
    readonly property var allDays: dayData.days || []

    function friendlyDate(isoDay, isToday) {
        if (!isoDay || isoDay.length < 10) return isoDay || "-"
        var parts = isoDay.split("-")
        var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
        var days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                      "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        var label = days[d.getDay()] + ", " + months[d.getMonth()] + " " + d.getDate()
        return isToday ? ("Today  •  " + label) : label
    }

    function shortDayLabel(isoDay) {
        if (!isoDay || isoDay.length < 10) return isoDay || "-"
        var parts = isoDay.split("-")
        var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
        var days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return days[d.getDay()] + " " + d.getDate()
    }

    readonly property var filteredApps: {
        var list = page.dayData.apps || []
        var f = page.appFilter
        var q = (page.searchQuery || "").trim().toLowerCase()
        var out = []
        for (var i = 0; i < list.length; i++) {
            var item = list[i]
            if (f === "apps" && item.category !== "app") continue
            if (f === "open" && !item.is_open) continue
            if (f === "closed" && item.is_open) continue
            if (q.length > 0 && (item.name || "").toLowerCase().indexOf(q) === -1) continue
            out.push(item)
        }
        var key = page.sortKey
        out.sort(function(a, b) {
            if (key === "name") {
                var sa = String(a.name || "").toLowerCase()
                var sb = String(b.name || "").toLowerCase()
                return sa < sb ? -1 : (sa > sb ? 1 : 0)
            }
            if (key === "time") {
                return (Number(b.open_today_seconds) || 0) - (Number(a.open_today_seconds) || 0)
            }
            return (Number(b[key]) || 0) - (Number(a[key]) || 0)
        })
        return out
    }

    ScrollBar.vertical: ScrollBar {}

    ColumnLayout {
        id: column
        x: Theme.pad
        y: Theme.pad
        width: page.width - Theme.pad * 2
        spacing: Theme.gap

        // -- Header bar with Back + Prev/Next day ------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ActionButton {
                text: "← Report"
                horizontalPadding: 12
                verticalPadding: 6
                onClicked: core.closeDayDetail()
            }

            Text {
                text: page.friendlyDate(page.dayData.day, page.dayData.is_today === true)
                color: Theme.text
                font.pixelSize: Theme.fontHeading
                font.bold: true
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            ActionButton {
                text: "← Prev"
                enabledControl: page.dayData.has_prev === true
                horizontalPadding: 10
                verticalPadding: 6
                onClicked: if (page.dayData.prev_day) core.openDayDetail(page.dayData.prev_day)
            }
            ActionButton {
                text: "Next →"
                enabledControl: page.dayData.has_next === true
                horizontalPadding: 10
                verticalPadding: 6
                onClicked: if (page.dayData.next_day) core.openDayDetail(page.dayData.next_day)
            }
        }

        // -- Quick 7-day pill switcher -----------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: page.allDays
                delegate: ActionButton {
                    required property var modelData
                    text: page.shortDayLabel(modelData)
                    active: modelData === page.dayData.day
                    horizontalPadding: 10
                    verticalPadding: 4
                    Layout.fillWidth: true
                    onClicked: core.openDayDetail(modelData)
                }
            }
        }

        // -- Day KPI strip -----------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            StatCard {
                label: "PC UPTIME"
                value: Theme.formatDuration(page.dayData.uptime_minutes || 0)
                caption: "total powered on"
                accent: Theme.accent
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
            StatCard {
                label: "MOST USED APP"
                value: page.topApp && page.topApp.name ? page.topApp.name : "—"
                caption: page.topApp && page.topApp.open_today_label
                         ? (page.topApp.open_today_label + "  •  " + (page.topApp.sessions || 0) + " sessions")
                         : "No app data recorded"
                accent: Theme.accentBlue
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
            StatCard {
                label: "APPS TRACKED"
                value: String(page.dayData.user_app_count || 0)
                caption: (page.dayData.app_count || 0) + " total incl. system"
                accent: Theme.accentViolet
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
            StatCard {
                label: "BREAKS"
                value: String(page.dayData.breaks || 0)
                caption: (page.dayData.sessions || 0) + " sessions  •  " + Theme.formatDuration(page.dayData.stretch_minutes || 0) + " max"
                accent: Theme.warn
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
        }

        // -- Most used apps ranking card ---------------------------------
        Card {
            title: "Most used apps on this day"
            subtitle: "Ranked by total time open  •  click any app to view Open/Closed status, min / avg / max CPU, RAM, Disk, GPU & history across days"
            compact: true
            Layout.fillWidth: true

            // Filter + Search + Sort row.
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: daySearchBox
                    Layout.preferredWidth: 200
                    placeholderText: "Filter apps..."
                    color: Theme.text
                    placeholderTextColor: Theme.textMuted
                    font.pixelSize: Theme.fontSmall
                    background: Rectangle {
                        color: Theme.dark ? "#0d1117" : Theme.surfaceAlt
                        radius: Theme.radiusSmall
                        border.width: 1
                        border.color: daySearchBox.activeFocus ? Theme.accent : Theme.border
                    }
                    onTextChanged: page.searchQuery = text
                }

                ActionButton { text: "Apps"; active: page.appFilter === "apps"; horizontalPadding: 10; verticalPadding: 4; onClicked: page.appFilter = "apps" }
                ActionButton { text: "All"; active: page.appFilter === "all"; horizontalPadding: 10; verticalPadding: 4; onClicked: page.appFilter = "all" }
                ActionButton { text: "Open"; active: page.appFilter === "open"; horizontalPadding: 10; verticalPadding: 4; onClicked: page.appFilter = "open" }
                ActionButton { text: "Closed"; active: page.appFilter === "closed"; horizontalPadding: 10; verticalPadding: 4; onClicked: page.appFilter = "closed" }

                Item { Layout.fillWidth: true }

                Text { text: "Sort:"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny }
                ActionButton { text: "Time"; active: page.sortKey === "time"; horizontalPadding: 8; verticalPadding: 4; onClicked: page.sortKey = "time" }
                ActionButton { text: "CPU"; active: page.sortKey === "cpu_max"; horizontalPadding: 8; verticalPadding: 4; onClicked: page.sortKey = "cpu_max" }
                ActionButton { text: "RAM"; active: page.sortKey === "ram_max_mb"; horizontalPadding: 8; verticalPadding: 4; onClicked: page.sortKey = "ram_max_mb" }
                ActionButton { text: "Name"; active: page.sortKey === "name"; horizontalPadding: 8; verticalPadding: 4; onClicked: page.sortKey = "name" }
            }

            // Empty state for older days before app_usage.json started tracking.
            Rectangle {
                visible: page.filteredApps.length === 0
                Layout.fillWidth: true
                implicitHeight: 92
                radius: Theme.radiusSmall
                color: Theme.dark ? "#0f141b" : Theme.surfaceAlt
                border.width: 1
                border.color: Theme.borderSubtle

                Column {
                    anchors.centerIn: parent
                    spacing: 4
                    width: parent.width - 32
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: (page.dayData.app_count || 0) === 0
                              ? "No per-app history recorded for this day"
                              : "No apps match the current filter"
                        color: Theme.text
                        font.pixelSize: Theme.fontBase
                        font.bold: true
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: (page.dayData.app_count || 0) === 0
                              ? "Per-app time tracking records while Eye-CareU is running (starting today). Total PC uptime above comes from system boot history."
                              : "Try switching filter to 'All' or clearing the search box."
                        color: Theme.textDim
                        font.pixelSize: Theme.fontSmall
                    }
                }
            }

            // Header row.
            RowLayout {
                visible: page.filteredApps.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                spacing: 10
                Text { text: "#"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 26 }
                Text { text: "APP"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 160 }
                Text { text: "SHARE OF DAY"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.fillWidth: true }
                Text { text: "STATUS"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 62; horizontalAlignment: Text.AlignHCenter }
                Text { text: "TIME OPEN"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 74; horizontalAlignment: Text.AlignRight }
                Text { text: "CPU MAX"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 62; horizontalAlignment: Text.AlignRight }
                Text { text: "RAM MAX"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 74; horizontalAlignment: Text.AlignRight }
            }

            Repeater {
                model: page.filteredApps.slice(0, 60)
                delegate: Rectangle {
                    id: appItem
                    required property int index
                    required property var modelData
                    readonly property bool isOpen: modelData.is_open === true

                    Layout.fillWidth: true
                    radius: Theme.radiusSmall
                    color: itemMouse.containsMouse ? Theme.surfaceAlt : (index === 0 ? Theme.accentBlueSoft : "transparent")
                    implicitHeight: 40

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        Text {
                            text: "#" + (appItem.index + 1)
                            color: appItem.index === 0 ? Theme.accentBlue : Theme.textMuted
                            font.pixelSize: Theme.fontSmall
                            font.bold: appItem.index < 3
                            Layout.preferredWidth: 26
                        }

                        RowLayout {
                            Layout.preferredWidth: 160
                            spacing: 6
                            Rectangle {
                                width: 6
                                height: 6
                                radius: 3
                                color: appItem.modelData.category === "system" ? Theme.accentViolet : Theme.accentBlue
                            }
                            Text {
                                text: appItem.modelData.name
                                color: Theme.text
                                font.pixelSize: Theme.fontSmall
                                font.bold: appItem.index === 0 || appItem.isOpen
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                Layout.fillWidth: true
                                height: 8
                                radius: 4
                                clip: true
                                color: Theme.dark ? "#0f141b" : Theme.surfaceAlt
                                Rectangle {
                                    height: parent.height
                                    radius: 4
                                    color: appItem.index === 0 ? Theme.accentBlue : (appItem.isOpen ? Theme.accent : Theme.accentViolet)
                                    width: parent.width * Math.max(0.02, Number(appItem.modelData.bar_ratio || 0))
                                }
                            }
                            Text {
                                text: ((appItem.modelData.share_percent || 0).toFixed(0)) + "%"
                                color: Theme.textDim
                                font.pixelSize: Theme.fontTiny
                                Layout.preferredWidth: 34
                                horizontalAlignment: Text.AlignRight
                            }
                        }

                        Chip {
                            text: appItem.isOpen ? "OPEN" : "CLOSED"
                            tint: appItem.isOpen ? Theme.accentSoft : Theme.surfaceAlt
                            textColor: appItem.isOpen ? Theme.accent : Theme.textMuted
                            borderColor: "transparent"
                            Layout.preferredWidth: 62
                        }

                        Text {
                            text: appItem.modelData.open_today_label || "0s"
                            color: Theme.accent
                            font.pixelSize: Theme.fontSmall
                            font.bold: true
                            Layout.preferredWidth: 74
                            horizontalAlignment: Text.AlignRight
                        }

                        Text {
                            text: (appItem.modelData.cpu_max || 0).toFixed(1) + "%"
                            color: (appItem.modelData.cpu_max || 0) >= 25 ? Theme.warn : Theme.textDim
                            font.pixelSize: Theme.fontSmall
                            Layout.preferredWidth: 62
                            horizontalAlignment: Text.AlignRight
                        }

                        Text {
                            text: Math.round(appItem.modelData.ram_max_mb || 0) + " MB"
                            color: Theme.text
                            font.pixelSize: Theme.fontSmall
                            Layout.preferredWidth: 74
                            horizontalAlignment: Text.AlignRight
                        }
                    }

                    MouseArea {
                        id: itemMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: core.openAppDetailForDay(appItem.modelData.name, page.dayData.day)
                    }
                }
            }
        }

        Item { implicitHeight: 8 }
    }
}
