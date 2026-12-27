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

    property int hoveredBar: -1
    property bool confirmClear: false

    Timer {
        id: confirmResetTimer
        interval: 4000
        onTriggered: page.confirmClear = false
    }

    function shortDayLabel(isoDay, isLast) {
        if (isLast) return "Today"
        if (!isoDay || isoDay.length < 10) return isoDay || "-"
        var parts = isoDay.split("-")
        var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
        var days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return days[d.getDay()]
    }

    function friendlyDate(isoDay, isLast) {
        if (isLast) return "Today"
        if (!isoDay || isoDay.length < 10) return isoDay || "-"
        var parts = isoDay.split("-")
        var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
        var days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                      "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return days[d.getDay()] + ", " + months[d.getMonth()] + " " + d.getDate()
    }

    readonly property var weekList: core.weekData || []
    readonly property int weekBreaks: {
        var total = 0
        for (var i = 0; i < weekList.length; i++)
            total += (weekList[i].breaks || 0)
        return total
    }
    readonly property int activeDays: {
        var n = 0
        for (var i = 0; i < weekList.length; i++)
            if ((weekList[i].minutes || 0) > 0) n++
        return n
    }
    readonly property var peakDay: {
        var best = null
        for (var i = 0; i < weekList.length; i++) {
            var item = weekList[i]
            if (!best || (item.minutes || 0) > (best.minutes || 0))
                best = item
        }
        return best
    }
    readonly property int avgStretch: {
        if (activeDays === 0) return 0
        var sum = 0
        for (var i = 0; i < weekList.length; i++)
            if ((weekList[i].minutes || 0) > 0)
                sum += (weekList[i].stretch_minutes || 0)
        return Math.round(sum / activeDays)
    }
    readonly property int chartCeiling: {
        var peak = Math.max(60, core.dailyGoalMinutes)
        for (var i = 0; i < weekList.length; i++)
            peak = Math.max(peak, weekList[i].minutes || 0)
        return peak
    }
    readonly property color goalColor: core.goalPercent > 100
                                       ? Theme.danger
                                       : (core.goalPercent >= 80 ? Theme.warn : Theme.accent)

    ScrollBar.vertical: ScrollBar {}

    ColumnLayout {
        id: column
        x: Theme.pad
        y: Theme.pad
        width: page.width - Theme.pad * 2
        spacing: Theme.gap

        // -- top KPI row -------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            StatCard {
                label: "TODAY"
                value: Theme.formatDuration(core.todayMinutes)
                caption: "goal " + Theme.formatDuration(core.dailyGoalMinutes)
                accent: page.goalColor
                Layout.fillWidth: true
            }
            StatCard {
                label: "THIS WEEK"
                value: Theme.formatDuration(core.weekMinutes)
                caption: "avg " + Theme.formatDuration(core.weekAverageMinutes) + "/day"
                accent: Theme.accentBlue
                Layout.fillWidth: true
            }
            StatCard {
                label: "LONGEST STRETCH"
                value: Theme.formatDuration(core.todayStretchMinutes)
                caption: core.todayBreaks + " breaks today"
                accent: Theme.warn
                Layout.fillWidth: true
            }
            StatCard {
                label: "WEEK BREAKS"
                value: String(page.weekBreaks)
                caption: page.activeDays + " active " + (page.activeDays === 1 ? "day" : "days")
                accent: Theme.accentViolet
                Layout.fillWidth: true
            }
        }

        // -- goal ring + 7-day highlights --------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.gap

            Card {
                title: "Daily goal progress"
                subtitle: core.goalPercent > 100
                          ? "Over daily limit — consider taking a longer break"
                          : (core.goalPercent >= 80
                             ? "Approaching your daily screen-time goal"
                             : "Within your daily screen-time target")
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.pad

                    TimerRing {
                        progress: Math.min(1, core.goalPercent / 100)
                        centerText: core.goalPercent + "%"
                        caption: Theme.formatDuration(core.todayMinutes)
                        ringColor: page.goalColor
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: core.todayMinutes >= core.dailyGoalMinutes
                                  ? "Goal reached"
                                  : Theme.formatDuration(core.dailyGoalMinutes - core.todayMinutes) + " left today"
                            color: Theme.text
                            font.pixelSize: Theme.fontHeading
                            font.bold: true
                        }
                        Text {
                            text: "Target: " + Theme.formatDuration(core.dailyGoalMinutes)
                                  + "  •  Sessions: " + core.todaySessions
                            color: Theme.textDim
                            font.pixelSize: Theme.fontSmall
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            height: 6
                            radius: 3
                            color: Theme.surfaceAlt
                            Rectangle {
                                height: parent.height
                                radius: 3
                                color: page.goalColor
                                width: parent.width * Math.min(1, core.goalPercent / 100)
                                Behavior on width { NumberAnimation { duration: 220 } }
                            }
                        }
                        Text {
                            text: core.reportEnabled
                                  ? "Tracking active screen time locally"
                                  : "Recording paused in settings below"
                            color: core.reportEnabled ? Theme.accent : Theme.warn
                            font.pixelSize: Theme.fontTiny
                            font.bold: true
                        }
                    }
                }
            }

            Card {
                title: "7-day highlights"
                subtitle: "Summary computed from local history"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1

                GridLayout {
                    columns: 2
                    columnSpacing: Theme.gap
                    rowSpacing: 10
                    Layout.fillWidth: true

                    Rectangle {
                        Layout.fillWidth: true
                        radius: Theme.radiusSmall
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: Theme.borderSubtle
                        implicitHeight: 62
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 2
                            Text { text: "BUSIEST DAY"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true }
                            Text {
                                text: page.peakDay && (page.peakDay.minutes || 0) > 0
                                      ? Theme.formatDuration(page.peakDay.minutes)
                                      : "0m"
                                color: Theme.accentBlue
                                font.pixelSize: Theme.fontTitle
                                font.bold: true
                            }
                            Text {
                                text: page.peakDay && (page.peakDay.minutes || 0) > 0
                                      ? page.friendlyDate(page.peakDay.day, page.peakDay.day === (page.weekList[page.weekList.length - 1] || {}).day)
                                      : "No data yet"
                                color: Theme.textDim
                                font.pixelSize: Theme.fontTiny
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: Theme.radiusSmall
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: Theme.borderSubtle
                        implicitHeight: 62
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 2
                            Text { text: "AVG STRETCH"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true }
                            Text {
                                text: Theme.formatDuration(page.avgStretch)
                                color: Theme.warn
                                font.pixelSize: Theme.fontTitle
                                font.bold: true
                            }
                            Text { text: "per active day"; color: Theme.textDim; font.pixelSize: Theme.fontTiny }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: Theme.radiusSmall
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: Theme.borderSubtle
                        implicitHeight: 62
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 2
                            Text { text: "TODAY SESSIONS"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true }
                            Text {
                                text: String(core.todaySessions)
                                color: Theme.accent
                                font.pixelSize: Theme.fontTitle
                                font.bold: true
                            }
                            Text { text: "active blocks"; color: Theme.textDim; font.pixelSize: Theme.fontTiny }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        radius: Theme.radiusSmall
                        color: Theme.surfaceAlt
                        border.width: 1
                        border.color: Theme.borderSubtle
                        implicitHeight: 62
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 2
                            Text { text: "ACTIVE DAYS"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true }
                            Text {
                                text: page.activeDays + " / 7"
                                color: Theme.accentViolet
                                font.pixelSize: Theme.fontTitle
                                font.bold: true
                            }
                            Text { text: "this week"; color: Theme.textDim; font.pixelSize: Theme.fontTiny }
                        }
                    }
                }
            }
        }

        // -- vertical 7-day bar chart ------------------------------------
        Card {
            title: "Last 7 days"
            subtitle: page.hoveredBar >= 0 && page.hoveredBar < page.weekList.length
                      ? (page.friendlyDate(page.weekList[page.hoveredBar].day,
                                           page.hoveredBar === page.weekList.length - 1)
                         + "  •  " + Theme.formatDuration(page.weekList[page.hoveredBar].minutes || 0)
                         + "  •  longest " + Theme.formatDuration(page.weekList[page.hoveredBar].stretch_minutes || 0)
                         + "  •  " + (page.weekList[page.hoveredBar].breaks || 0) + " breaks")
                      : ("Hover a bar for details  •  dashed line = " + Theme.formatDuration(core.dailyGoalMinutes) + " goal")
            Layout.fillWidth: true

            Item {
                id: chartArea
                Layout.fillWidth: true
                Layout.topMargin: 6
                implicitHeight: 196

                readonly property int plotTop: 22
                readonly property int plotBottom: 146
                readonly property int plotHeight: plotBottom - plotTop
                readonly property real goalY: plotBottom - (core.dailyGoalMinutes / Math.max(1, page.chartCeiling)) * plotHeight

                // Subtle baseline.
                Rectangle {
                    x: 0
                    y: chartArea.plotBottom
                    width: parent.width
                    height: 1
                    color: Theme.border
                }

                // Dashed daily goal reference line.
                Row {
                    x: 0
                    y: Math.max(chartArea.plotTop, Math.min(chartArea.plotBottom, chartArea.goalY))
                    width: parent.width
                    spacing: 6
                    clip: true
                    Repeater {
                        model: Math.ceil(chartArea.width / 12)
                        Rectangle {
                            width: 6
                            height: 1
                            color: Theme.warn
                            opacity: 0.65
                        }
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    spacing: 10

                    Repeater {
                        model: page.weekList
                        delegate: Item {
                            id: barCol
                            required property int index
                            required property var modelData
                            readonly property bool isToday: index === page.weekList.length - 1
                            readonly property bool isHover: page.hoveredBar === index
                            readonly property int mins: modelData.minutes || 0
                            readonly property int barH: mins > 0
                                                        ? Math.max(6, Math.round((mins / Math.max(1, page.chartCeiling)) * chartArea.plotHeight))
                                                        : 3
                            readonly property color barColor: isToday
                                                              ? (mins > core.dailyGoalMinutes ? Theme.danger : Theme.accent)
                                                              : (mins > core.dailyGoalMinutes ? Theme.warn : Theme.accentBlue)

                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            // Hover column background.
                            Rectangle {
                                anchors.fill: parent
                                anchors.bottomMargin: 2
                                radius: Theme.radiusSmall
                                color: barCol.isHover ? Theme.surfaceAlt : "transparent"
                                Behavior on color { ColorAnimation { duration: 100 } }
                            }

                            // Value readout above bar.
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: Math.max(2, chartArea.plotBottom - barCol.barH - 18)
                                text: barCol.mins > 0 ? Theme.formatDuration(barCol.mins) : "-"
                                color: barCol.isHover || barCol.isToday ? Theme.text : Theme.textDim
                                font.pixelSize: Theme.fontTiny
                                font.bold: barCol.isToday || barCol.isHover
                            }

                            // The bar.
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: chartArea.plotBottom - barCol.barH
                                width: Math.min(48, Math.max(20, parent.width * 0.56))
                                height: barCol.barH
                                radius: 6
                                color: barCol.mins > 0 ? barCol.barColor : Theme.borderSubtle
                                opacity: barCol.isHover ? 1.0 : (barCol.isToday ? 0.95 : 0.78)

                                Behavior on height { NumberAnimation { duration: 200 } }
                                Behavior on opacity { NumberAnimation { duration: 100 } }
                            }

                            // Day label + breaks under baseline.
                            Column {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: chartArea.plotBottom + 8
                                spacing: 2
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: page.shortDayLabel(barCol.modelData.day, barCol.isToday)
                                    color: barCol.isToday ? Theme.accent : Theme.text
                                    font.pixelSize: Theme.fontSmall
                                    font.bold: barCol.isToday
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: (barCol.modelData.breaks || 0) + " brk"
                                    color: Theme.textMuted
                                    font.pixelSize: Theme.fontTiny - 1
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                onEntered: page.hoveredBar = barCol.index
                                onExited: if (page.hoveredBar === barCol.index) page.hoveredBar = -1
                            }
                        }
                    }
                }
            }
        }

        // -- daily breakdown table ---------------------------------------
        Card {
            title: "Daily breakdown"
            compact: true
            Layout.fillWidth: true

            // Header row.
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                spacing: Theme.gap
                Text { text: "DAY"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 110 }
                Text { text: "GOAL"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.fillWidth: true }
                Text { text: "TIME"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 74; horizontalAlignment: Text.AlignRight }
                Text { text: "STRETCH"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 74; horizontalAlignment: Text.AlignRight }
                Text { text: "BREAKS"; color: Theme.textMuted; font.pixelSize: Theme.fontTiny - 1; font.bold: true; Layout.preferredWidth: 58; horizontalAlignment: Text.AlignRight }
            }

            Repeater {
                model: page.weekList
                delegate: Rectangle {
                    required property int index
                    required property var modelData
                    readonly property bool isToday: index === page.weekList.length - 1
                    readonly property int mins: modelData.minutes || 0
                    readonly property int pct: Math.round((mins * 100) / Math.max(1, core.dailyGoalMinutes))

                    Layout.fillWidth: true
                    radius: Theme.radiusSmall
                    color: isToday ? Theme.accentSoft : (rowHover.containsMouse ? Theme.surfaceAlt : "transparent")
                    implicitHeight: 36

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: Theme.gap

                        Text {
                            text: page.friendlyDate(modelData.day, isToday)
                            color: isToday ? Theme.accent : Theme.text
                            font.pixelSize: Theme.fontSmall
                            font.bold: isToday
                            Layout.preferredWidth: 110
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                Layout.fillWidth: true
                                height: 8
                                radius: 4
                                color: Theme.dark ? "#0f141b" : Theme.surfaceAlt
                                Rectangle {
                                    height: parent.height
                                    radius: 4
                                    color: pct > 100 ? Theme.danger : (isToday ? Theme.accent : Theme.accentBlue)
                                    width: parent.width * Math.min(1, mins / Math.max(1, core.dailyGoalMinutes))
                                }
                            }
                            Text {
                                text: pct + "%"
                                color: Theme.textDim
                                font.pixelSize: Theme.fontTiny
                                Layout.preferredWidth: 36
                                horizontalAlignment: Text.AlignRight
                            }
                        }

                        Text {
                            text: Theme.formatDuration(mins)
                            color: Theme.text
                            font.pixelSize: Theme.fontSmall
                            font.bold: mins > 0
                            Layout.preferredWidth: 74
                            horizontalAlignment: Text.AlignRight
                        }
                        Text {
                            text: Theme.formatDuration(modelData.stretch_minutes || 0)
                            color: Theme.textDim
                            font.pixelSize: Theme.fontSmall
                            Layout.preferredWidth: 74
                            horizontalAlignment: Text.AlignRight
                        }
                        Text {
                            text: String(modelData.breaks || 0)
                            color: Theme.textDim
                            font.pixelSize: Theme.fontSmall
                            Layout.preferredWidth: 58
                            horizontalAlignment: Text.AlignRight
                        }
                    }

                    MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                    }
                }
            }
        }

        // -- report settings ---------------------------------------------
        Card {
            title: "Report settings"
            subtitle: "All screen-time numbers stay strictly on this PC"
            Layout.fillWidth: true

            ToggleRow {
                label: "Record screen time"
                description: "Stored locally in " + core.reportFilePath
                checked: core.reportEnabled
                onActivated: function(value) { core.reportEnabled = value }
            }

            GridLayout {
                columns: 2
                columnSpacing: Theme.gap * 2
                Layout.fillWidth: true

                SliderRow {
                    label: "Daily goal"
                    from: 60
                    to: 960
                    stepSize: 30
                    value: core.dailyGoalMinutes
                    formatAsDuration: true
                    onMoved: function(value) { core.dailyGoalMinutes = value }
                }

                SliderRow {
                    label: "History retention"
                    from: 7
                    to: 365
                    stepSize: 7
                    value: core.reportRetentionDays
                    suffix: " days"
                    onMoved: function(value) { core.reportRetentionDays = value }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                ActionButton {
                    text: page.confirmClear ? "Confirm clear all history" : "Clear history"
                    danger: true
                    onClicked: {
                        if (page.confirmClear) {
                            page.confirmClear = false
                            confirmResetTimer.stop()
                            core.clearReport()
                        } else {
                            page.confirmClear = true
                            confirmResetTimer.restart()
                        }
                    }
                }
                Text {
                    visible: page.confirmClear
                    text: "Click again within 4 s to erase saved history."
                    color: Theme.warn
                    font.pixelSize: Theme.fontSmall
                }
                Item { Layout.fillWidth: true }
            }
        }

        Item { implicitHeight: 8 }
    }
}
