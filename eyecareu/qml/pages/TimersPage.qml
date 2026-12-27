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

        // -- 20-20-20 -----------------------------------------------------
        Card {
            title: "20-20-20 rule"
            Layout.fillWidth: true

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
                    spacing: Theme.gap

                    Text {
                        text: core.twentyRunning
                              ? (core.twentyPaused ? "Paused" : "Running - " + core.twentyPhase)
                              : "Stopped"
                        color: Theme.text
                        font.pixelSize: Theme.fontHeading
                        font.bold: true
                    }
                    Text {
                        text: "Completed cycles: " + core.twentyCycles
                        color: Theme.textDim
                        font.pixelSize: Theme.fontSmall
                    }

                    RowLayout {
                        spacing: 8
                        ActionButton {
                            text: core.twentyRunning ? (core.twentyPaused ? "Resume" : "Pause") : "Start"
                            primary: !core.twentyRunning
                            onClicked: core.toggleTwenty()
                        }
                        ActionButton { text: "Skip"; onClicked: core.skipTwenty(); enabledControl: core.twentyRunning }
                        ActionButton { text: "Stop"; danger: true; onClicked: core.stopTwenty(); enabledControl: core.twentyRunning }
                    }

                    SliderRow {
                        label: "Work interval"
                        from: 5
                        to: 90
                        value: core.twentyWorkMinutes
                        formatAsDuration: true
                        onMoved: function(value) { core.twentyWorkMinutes = value }
                    }
                    SliderRow {
                        label: "Break length"
                        from: 10
                        to: 120
                        stepSize: 5
                        value: core.twentyBreakSeconds
                        suffix: " s"
                        onMoved: function(value) { core.twentyBreakSeconds = value }
                    }
                }
            }
        }

        // -- Pomodoro -----------------------------------------------------
        Card {
            title: "Pomodoro"
            Layout.fillWidth: true

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.pad

                TimerRing {
                    progress: core.pomodoroProgress
                    centerText: Theme.formatTimer(core.pomodoroRemaining)
                    caption: core.pomodoroPhase
                    ringColor: core.pomodoroPhase === "work" ? Theme.accent : Theme.accentBlue
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.gap

                    Text {
                        text: core.pomodoroRunning
                              ? (core.pomodoroPaused ? "Paused" : "Running - " + core.pomodoroPhase)
                              : "Stopped"
                        color: Theme.text
                        font.pixelSize: Theme.fontHeading
                        font.bold: true
                    }
                    Text {
                        text: "Completed work blocks: " + core.pomodoroCycles
                        color: Theme.textDim
                        font.pixelSize: Theme.fontSmall
                    }

                    RowLayout {
                        spacing: 8
                        ActionButton {
                            text: core.pomodoroRunning ? (core.pomodoroPaused ? "Resume" : "Pause") : "Start"
                            primary: !core.pomodoroRunning
                            onClicked: core.togglePomodoro()
                        }
                        ActionButton { text: "Skip"; onClicked: core.skipPomodoro(); enabledControl: core.pomodoroRunning }
                        ActionButton { text: "Stop"; danger: true; onClicked: core.stopPomodoro(); enabledControl: core.pomodoroRunning }
                    }
                }
            }

            GridLayout {
                columns: 2
                columnSpacing: Theme.gap * 2
                rowSpacing: 8
                Layout.fillWidth: true

                SliderRow {
                    label: "Work"
                    from: 5
                    to: 90
                    value: core.pomodoroWorkMinutes
                    formatAsDuration: true
                    onMoved: function(value) { core.pomodoroWorkMinutes = value }
                }
                SliderRow {
                    label: "Short break"
                    from: 1
                    to: 30
                    value: core.pomodoroShortBreakMinutes
                    formatAsDuration: true
                    onMoved: function(value) { core.pomodoroShortBreakMinutes = value }
                }
                SliderRow {
                    label: "Long break"
                    from: 5
                    to: 60
                    value: core.pomodoroLongBreakMinutes
                    formatAsDuration: true
                    onMoved: function(value) { core.pomodoroLongBreakMinutes = value }
                }
                SliderRow {
                    label: "Blocks before long break"
                    from: 2
                    to: 8
                    value: core.pomodoroCyclesBeforeLong
                    onMoved: function(value) { core.pomodoroCyclesBeforeLong = value }
                }
            }

            ToggleRow {
                label: "Start the next block automatically"
                checked: core.pomodoroAutoStart
                onActivated: function(value) { core.pomodoroAutoStart = value }
            }
        }

        Item { implicitHeight: 8 }
    }
}
