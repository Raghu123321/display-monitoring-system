import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../theme"
import "../components"

Item {
    id: page

    property int activeTab: 0          // 0 = Processes, 1 = Performance
    property string categoryFilter: "all" // "all" | "app" | "system"
    property string searchQuery: ""
    property string sortKey: "ram_mb"
    property bool sortDesc: true
    property string selectedName: ""
    property bool confirmEnd: false
    property string actionFeedback: ""

    readonly property var summary: core.systemSummary || ({})
    readonly property var rawProcesses: core.processList || []

    Timer {
        id: confirmResetTimer
        interval: 4000
        onTriggered: page.confirmEnd = false
    }

    function formatRamGb(mb) {
        var val = Number(mb) || 0
        if (val >= 1024) return (val / 1024).toFixed(1) + " GB"
        return Math.round(val) + " MB"
    }

    function toggleSort(key) {
        if (page.sortKey === key) {
            page.sortDesc = !page.sortDesc
        } else {
            page.sortKey = key
            page.sortDesc = (key !== "name")
        }
    }

    function sortIndicator(key) {
        if (page.sortKey !== key) return ""
        return page.sortDesc ? " ▼" : " ▲"
    }

    readonly property var filteredProcesses: {
        var list = page.rawProcesses
        var q = (page.searchQuery || "").trim().toLowerCase()
        var cat = page.categoryFilter
        var out = []
        for (var i = 0; i < list.length; i++) {
            var item = list[i]
            if (cat !== "all" && item.category !== cat) continue
            if (q.length > 0 && (item.name || "").toLowerCase().indexOf(q) === -1) continue
            out.push(item)
        }
        var key = page.sortKey
        var desc = page.sortDesc
        out.sort(function(a, b) {
            if (key === "name" || key === "status") {
                var sa = String(a[key] || "").toLowerCase()
                var sb = String(b[key] || "").toLowerCase()
                if (sa < sb) return desc ? 1 : -1
                if (sa > sb) return desc ? -1 : 1
                return 0
            }
            var va = Number(a[key])
            var vb = Number(b[key])
            if (isNaN(va)) va = -1
            if (isNaN(vb)) vb = -1
            return desc ? (vb - va) : (va - vb)
        })
        return out
    }

    readonly property var selectedEntry: {
        if (!page.selectedName) return null
        var list = page.rawProcesses
        for (var i = 0; i < list.length; i++) {
            if (list[i].name === page.selectedName) return list[i]
        }
        return null
    }

    Component.onCompleted: core.taskManagerActive = true
    Component.onDestruction: core.taskManagerActive = false

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.pad
        spacing: Theme.gap

        // -- Top KPI strip ------------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            StatCard {
                label: "CPU"
                value: ((page.summary.cpu_percent || 0).toFixed(1)) + "%"
                valueFontSize: 20
                caption: (page.summary.cpu_temp_c >= 0 ? (Math.round(page.summary.cpu_temp_c) + "°C  •  ") : "")
                         + (page.summary.process_count || 0) + " procs"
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
                         + ((page.summary.net_ifaces || []).length > 0 ? ("  •  " + page.summary.net_ifaces[0]) : "")
                accent: Theme.warn
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
            StatCard {
                label: "GPU"
                value: page.summary.gpu_value || "N/A"
                valueFontSize: 20
                caption: page.summary.gpu_short_caption || page.summary.gpu_label || "No sensor"
                accent: Theme.accentCoral
                Layout.fillWidth: true
                Layout.preferredWidth: 0
            }
        }

        // -- Tab bar & refresh --------------------------------------------
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            ActionButton {
                text: "Processes"
                active: page.activeTab === 0
                onClicked: page.activeTab = 0
            }
            ActionButton {
                text: "Performance"
                active: page.activeTab === 1
                onClicked: page.activeTab = 1
            }

            Item { Layout.fillWidth: true }

            Chip {
                text: page.summary.helper_connected
                      ? ("Helper: " + (page.summary.net_backend || "on").toUpperCase())
                      : ("Direct: /proc + " + (page.summary.net_backend || "ss"))
                tint: page.summary.helper_connected ? Theme.accentSoft : Theme.surfaceAlt
                textColor: page.summary.helper_connected ? Theme.accent : Theme.textDim
                borderColor: page.summary.helper_connected ? Theme.accent : Theme.borderSubtle
            }

            Text {
                text: "Uptime: " + (page.summary.system_uptime_label || "-")
                color: Theme.textDim
                font.pixelSize: Theme.fontSmall
            }

            ActionButton { text: "250ms"; active: core.taskManagerIntervalMs === 250; horizontalPadding: 8; verticalPadding: 4; onClicked: core.taskManagerIntervalMs = 250 }
            ActionButton { text: "500ms"; active: core.taskManagerIntervalMs === 500; horizontalPadding: 8; verticalPadding: 4; onClicked: core.taskManagerIntervalMs = 500 }
            ActionButton { text: "1s"; active: core.taskManagerIntervalMs === 1000; horizontalPadding: 8; verticalPadding: 4; onClicked: core.taskManagerIntervalMs = 1000 }
            ActionButton { text: "2s"; active: core.taskManagerIntervalMs === 2000; horizontalPadding: 8; verticalPadding: 4; onClicked: core.taskManagerIntervalMs = 2000 }

            ActionButton {
                text: "Refresh"
                horizontalPadding: 12
                verticalPadding: 6
                onClicked: core.refreshTaskManager()
            }
        }

        // =================================================================
        // TAB 0: PROCESSES
        // =================================================================
        Rectangle {
            visible: page.activeTab === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Theme.radius
            color: Theme.surface
            border.width: 1
            border.color: Theme.border

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                // Search + filter bar.
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TextField {
                        id: searchInput
                        Layout.preferredWidth: 240
                        placeholderText: "Search app or process..."
                        color: Theme.text
                        placeholderTextColor: Theme.textMuted
                        font.pixelSize: Theme.fontSmall
                        background: Rectangle {
                            color: Theme.dark ? "#0d1117" : Theme.surfaceAlt
                            radius: Theme.radiusSmall
                            border.width: 1
                            border.color: searchInput.activeFocus ? Theme.accent : Theme.border
                        }
                        onTextChanged: page.searchQuery = text
                    }

                    ActionButton {
                        text: "All"
                        active: page.categoryFilter === "all"
                        horizontalPadding: 12
                        verticalPadding: 5
                        onClicked: page.categoryFilter = "all"
                    }
                    ActionButton {
                        text: "Apps"
                        active: page.categoryFilter === "app"
                        horizontalPadding: 12
                        verticalPadding: 5
                        onClicked: page.categoryFilter = "app"
                    }
                    ActionButton {
                        text: "System"
                        active: page.categoryFilter === "system"
                        horizontalPadding: 12
                        verticalPadding: 5
                        onClicked: page.categoryFilter = "system"
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: page.filteredProcesses.length + " items"
                        color: Theme.textDim
                        font.pixelSize: Theme.fontSmall
                    }
                }

                // Sortable column header.
                Rectangle {
                    Layout.fillWidth: true
                    height: 30
                    radius: Theme.radiusSmall
                    color: Theme.dark ? "#0f141b" : Theme.surfaceAlt

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Text {
                            text: "NAME" + page.sortIndicator("name")
                            color: page.sortKey === "name" ? Theme.accent : Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                            Layout.fillWidth: true
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.toggleSort("name") }
                        }
                        Text {
                            text: "STATUS" + page.sortIndicator("status")
                            color: Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                            Layout.preferredWidth: 60
                            horizontalAlignment: Text.AlignHCenter
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.toggleSort("status") }
                        }
                        Text {
                            text: "CPU" + page.sortIndicator("cpu_percent")
                            color: page.sortKey === "cpu_percent" ? Theme.accent : Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                            Layout.preferredWidth: 64
                            horizontalAlignment: Text.AlignRight
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.toggleSort("cpu_percent") }
                        }
                        Text {
                            text: "RAM" + page.sortIndicator("ram_mb")
                            color: page.sortKey === "ram_mb" ? Theme.accent : Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                            Layout.preferredWidth: 96
                            horizontalAlignment: Text.AlignRight
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.toggleSort("ram_mb") }
                        }
                        Text {
                            text: "DISK" + page.sortIndicator("disk_bps")
                            color: page.sortKey === "disk_bps" ? Theme.accent : Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                            Layout.preferredWidth: 82
                            horizontalAlignment: Text.AlignRight
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.toggleSort("disk_bps") }
                        }
                        Text {
                            text: "GPU" + page.sortIndicator("gpu_percent")
                            color: page.sortKey === "gpu_percent" ? Theme.accent : Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                            Layout.preferredWidth: 58
                            horizontalAlignment: Text.AlignRight
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.toggleSort("gpu_percent") }
                        }
                        Text {
                            text: "NET" + page.sortIndicator("net_bps")
                            color: page.sortKey === "net_bps" ? Theme.accent : Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                            Layout.preferredWidth: 74
                            horizontalAlignment: Text.AlignRight
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.toggleSort("net_bps") }
                        }
                        Text {
                            text: "FOR" + page.sortIndicator("uptime_seconds")
                            color: page.sortKey === "uptime_seconds" ? Theme.accent : Theme.textMuted
                            font.pixelSize: Theme.fontTiny - 1
                            font.bold: true
                            Layout.preferredWidth: 66
                            horizontalAlignment: Text.AlignRight
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.toggleSort("uptime_seconds") }
                        }
                    }
                }

                // Process ListView.
                ListView {
                    id: procList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: page.filteredProcesses
                    ScrollBar.vertical: ScrollBar {}
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Rectangle {
                        id: rowItem
                        required property var modelData
                        readonly property bool isSelected: page.selectedName === modelData.name
                        readonly property real cpuVal: Number(modelData.cpu_percent || 0)
                        readonly property real memVal: Number(modelData.mem_percent || 0)

                        width: procList.width
                        height: 34
                        radius: 6
                        color: isSelected
                               ? Theme.accentSoft
                               : (rowMouse.containsMouse ? Theme.surfaceAlt : "transparent")
                        border.width: isSelected ? 1 : 0
                        border.color: isSelected ? Theme.accent : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Rectangle {
                                    width: 6
                                    height: 6
                                    radius: 3
                                    color: rowItem.modelData.category === "system" ? Theme.accentViolet : Theme.accentBlue
                                }
                                Text {
                                    text: rowItem.modelData.name + (rowItem.modelData.count > 1 ? (" (" + rowItem.modelData.count + ")") : "")
                                    color: Theme.text
                                    font.pixelSize: Theme.fontSmall
                                    font.bold: rowItem.isSelected || rowItem.cpuVal >= 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            Text {
                                text: rowItem.modelData.status || "Open"
                                color: Theme.accent
                                font.pixelSize: Theme.fontTiny
                                font.bold: true
                                Layout.preferredWidth: 60
                                horizontalAlignment: Text.AlignHCenter
                            }

                            // CPU heat tint.
                            Rectangle {
                                Layout.preferredWidth: 64
                                height: 22
                                radius: 4
                                color: rowItem.cpuVal >= 25
                                       ? Theme.warnSoft
                                       : (rowItem.cpuVal >= 5 ? Theme.accentBlueSoft : "transparent")
                                Text {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 4
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: rowItem.cpuVal.toFixed(1) + "%"
                                    color: rowItem.cpuVal >= 25 ? Theme.warn : (rowItem.cpuVal >= 5 ? Theme.accentBlue : Theme.textDim)
                                    font.pixelSize: Theme.fontSmall
                                }
                            }

                            // RAM heat tint.
                            Rectangle {
                                Layout.preferredWidth: 96
                                height: 22
                                radius: 4
                                color: rowItem.memVal >= 10
                                       ? Theme.accentVioletSoft
                                       : "transparent"
                                Text {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 4
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Math.round(rowItem.modelData.ram_mb || 0) + " MB"
                                    color: rowItem.memVal >= 10 ? Theme.accentViolet : Theme.text
                                    font.pixelSize: Theme.fontSmall
                                }
                            }

                            Text {
                                text: rowItem.modelData.disk_label || "N/A"
                                color: rowItem.modelData.disk_label === "N/A" ? Theme.textMuted : Theme.textDim
                                font.pixelSize: Theme.fontSmall
                                Layout.preferredWidth: 82
                                horizontalAlignment: Text.AlignRight
                            }

                            Text {
                                text: rowItem.modelData.gpu_label || "N/A"
                                color: rowItem.modelData.gpu_label === "N/A" ? Theme.textMuted : Theme.accentCoral
                                font.pixelSize: Theme.fontSmall
                                Layout.preferredWidth: 58
                                horizontalAlignment: Text.AlignRight
                            }

                            Text {
                                text: rowItem.modelData.net_label || "N/A"
                                color: (rowItem.modelData.net_bps || 0) > 0
                                       ? Theme.warn
                                       : (rowItem.modelData.net_label === "N/A" ? Theme.textMuted : Theme.textDim)
                                font.pixelSize: Theme.fontSmall
                                font.bold: (rowItem.modelData.net_bps || 0) >= 1024
                                Layout.preferredWidth: 74
                                horizontalAlignment: Text.AlignRight
                            }

                            Text {
                                text: rowItem.modelData.duration || "-"
                                color: Theme.textDim
                                font.pixelSize: Theme.fontSmall
                                Layout.preferredWidth: 66
                                horizontalAlignment: Text.AlignRight
                            }
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                page.selectedName = rowItem.modelData.name
                                page.confirmEnd = false
                                page.actionFeedback = ""
                            }
                            onDoubleClicked: {
                                page.selectedName = rowItem.modelData.name
                                core.openAppDetail(rowItem.modelData.name)
                            }
                        }
                    }
                }

                // Bottom action bar.
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: Theme.radiusSmall
                    color: Theme.dark ? "#0f141b" : Theme.surfaceAlt
                    border.width: 1
                    border.color: Theme.borderSubtle

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        Text {
                            text: page.selectedEntry
                                  ? (page.selectedEntry.name + "  •  " + page.selectedEntry.count + " PID(s)  •  Started " + page.selectedEntry.started)
                                  : "Click a process to select, double-click for daily min/avg/max details."
                            color: page.selectedEntry ? Theme.text : Theme.textMuted
                            font.pixelSize: Theme.fontSmall
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            visible: page.actionFeedback.length > 0
                            text: page.actionFeedback
                            color: Theme.warn
                            font.pixelSize: Theme.fontTiny
                        }

                        ActionButton {
                            visible: page.selectedEntry !== null
                            text: "Details"
                            horizontalPadding: 12
                            verticalPadding: 5
                            onClicked: core.openAppDetail(page.selectedEntry.name)
                        }

                        ActionButton {
                            visible: page.selectedEntry !== null
                            danger: true
                            text: page.confirmEnd ? "Confirm End" : "End task"
                            horizontalPadding: 12
                            verticalPadding: 5
                            onClicked: {
                                if (page.confirmEnd) {
                                    page.confirmEnd = false
                                    confirmResetTimer.stop()
                                    page.actionFeedback = core.endAppTask(page.selectedEntry.name, false)
                                } else {
                                    page.confirmEnd = true
                                    confirmResetTimer.restart()
                                }
                            }
                        }

                        ActionButton {
                            visible: page.selectedEntry !== null && page.confirmEnd
                            danger: true
                            text: "Force"
                            horizontalPadding: 10
                            verticalPadding: 5
                            onClicked: {
                                page.confirmEnd = false
                                confirmResetTimer.stop()
                                page.actionFeedback = core.endAppTask(page.selectedEntry.name, true)
                            }
                        }
                    }
                }
            }
        }

        // =================================================================
        // TAB 1: PERFORMANCE
        // =================================================================
        Flickable {
            visible: page.activeTab === 1
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: perfGrid.implicitHeight + 12
            clip: true
            ScrollBar.vertical: ScrollBar {}

            GridLayout {
                id: perfGrid
                width: parent.width
                columns: 2
                columnSpacing: Theme.gap
                rowSpacing: Theme.gap

                // CPU card.
                Card {
                    title: "CPU  —  " + ((page.summary.cpu_percent || 0).toFixed(1)) + "%"
                    subtitle: page.summary.cpu_model || ""
                    Layout.fillWidth: true

                    Sparkline {
                        Layout.fillWidth: true
                        implicitHeight: 110
                        values: page.summary.cpu_history || []
                        maxValue: 100
                        strokeColor: Theme.accentBlue
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Cores: " + (page.summary.cpu_cores || 1)
                                  + (page.summary.cpu_temp_c >= 0 ? ("  •  Temp: " + page.summary.cpu_temp_c.toFixed(0) + "°C") : "")
                            color: Theme.textDim
                            font.pixelSize: Theme.fontSmall
                            Layout.fillWidth: true
                        }
                        Text { text: "Load: " + (page.summary.load_avg || "-"); color: Theme.textDim; font.pixelSize: Theme.fontSmall }
                    }
                }

                // Memory card.
                Card {
                    title: "Memory (RAM)  —  " + ((page.summary.ram_percent || 0).toFixed(1)) + "%"
                    subtitle: page.formatRamGb(page.summary.ram_used_mb) + " used of " + page.formatRamGb(page.summary.ram_total_mb)
                    Layout.fillWidth: true

                    Sparkline {
                        Layout.fillWidth: true
                        implicitHeight: 110
                        values: page.summary.ram_history || []
                        maxValue: 100
                        strokeColor: Theme.accentViolet
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: "Available: " + page.formatRamGb(page.summary.ram_available_mb); color: Theme.textDim; font.pixelSize: Theme.fontSmall; Layout.fillWidth: true }
                        Text { text: "Swap: " + page.formatRamGb(page.summary.swap_used_mb) + " / " + page.formatRamGb(page.summary.swap_total_mb); color: Theme.textDim; font.pixelSize: Theme.fontSmall }
                    }
                }

                // Disk card.
                Card {
                    title: "Disk throughput"
                    subtitle: "Read " + (page.summary.disk_read_label || "0 B/s") + "  •  Write " + (page.summary.disk_write_label || "0 B/s")
                    Layout.fillWidth: true

                    Sparkline {
                        Layout.fillWidth: true
                        implicitHeight: 110
                        values: page.summary.disk_history || []
                        autoScale: true
                        strokeColor: Theme.accent
                    }

                    Text {
                        text: "Scale: auto (MB/s combined R+W across physical drives)"
                        color: Theme.textMuted
                        font.pixelSize: Theme.fontTiny
                    }
                }

                // Network / Internet card.
                Card {
                    title: "Internet / Network"
                    subtitle: "Download ↓ " + (page.summary.net_rx_label || "0 B/s") + "  •  Upload ↑ " + (page.summary.net_tx_label || "0 B/s")
                    Layout.fillWidth: true

                    Sparkline {
                        Layout.fillWidth: true
                        implicitHeight: 110
                        values: page.summary.net_rx_history || []
                        secondaryValues: page.summary.net_tx_history || []
                        autoScale: true
                        strokeColor: Theme.warn
                        secondaryColor: Theme.accentBlue
                    }

                    Text {
                        text: "Interfaces: " + ((page.summary.net_ifaces || []).join(", ") || "none")
                              + "  (Download = amber, Upload = blue)"
                        color: Theme.textMuted
                        font.pixelSize: Theme.fontTiny
                    }
                }

                // GPU cards (one per detected GPU, active display GPU first).
                Repeater {
                    model: page.summary.gpus || []
                    delegate: Card {
                        required property int index
                        required property var modelData
                        title: modelData.name + "  —  " + (modelData.percent_label || "N/A")
                        subtitle: (modelData.active ? ("Active display: " + (modelData.connected_ports || []).join(", ")) : "No display connected")
                                  + (modelData.temp_c >= 0 ? ("  •  " + modelData.temp_c.toFixed(0) + "°C") : "")
                                  + (modelData.fan_pct >= 0 ? ("  •  Fan " + modelData.fan_pct + "%") : "")
                                  + (modelData.voltage_mv >= 0 ? ("  •  Core " + modelData.voltage_mv + " mV") : "")
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0

                        Sparkline {
                            Layout.fillWidth: true
                            implicitHeight: 92
                            values: (modelData.percent >= 0 || modelData.temp_c >= 0) && index === 0
                                    ? (page.summary.gpu_history || [])
                                    : []
                            maxValue: modelData.percent >= 0 ? 100 : 95
                            strokeColor: Theme.accentCoral
                        }

                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: modelData.driver === "nouveau"
                                  ? (modelData.pstate
                                     ? ("PState: " + modelData.pstate)
                                     : ("Live hwmon sensor graph (°C, 0–95°C). GeForce GT 610 on nouveau does not expose GPU % counters."
                                        + (modelData.voltage_min_mv > 0 ? ("  Range: " + modelData.voltage_min_mv + "–" + modelData.voltage_max_mv + " mV") : "")))
                                  : (modelData.estimated
                                     ? ("Clock estimate (" + (modelData.freq_mhz || 0) + " / " + (modelData.max_freq_mhz || 0) + " MHz)"
                                        + (!modelData.active ? " — sleeping because no monitor is plugged into this GPU" : ""))
                                     : (modelData.vram_total_mb > 0
                                        ? ("VRAM: " + Math.round(modelData.vram_used_mb) + " / " + Math.round(modelData.vram_total_mb) + " MB")
                                        : modelData.card))
                            color: Theme.textMuted
                            font.pixelSize: Theme.fontTiny
                        }
                    }
                }
            }
        }
    }
}
