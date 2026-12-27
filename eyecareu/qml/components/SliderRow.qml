import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../theme"

ColumnLayout {
    id: root

    property string label: ""
    property string suffix: ""
    property string display: ""
    property real value: 0
    property real from: 0
    property real to: 100
    property real stepSize: 1
    property bool enabledControl: true
    property bool formatAsDuration: false
    property color accentColor: Theme.accent
    signal moved(real value)

    Layout.fillWidth: true
    spacing: 4

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Text {
            text: root.label
            color: root.enabledControl ? Theme.text : Theme.textMuted
            font.pixelSize: Theme.fontBase
            Layout.fillWidth: true
            elide: Text.ElideRight
        }

        Rectangle {
            radius: 6
            color: Theme.surfaceAlt
            border.width: 1
            border.color: Theme.borderSubtle
            implicitWidth: Math.max(48, readout.implicitWidth + 12)
            implicitHeight: readout.implicitHeight + 4

            Text {
                id: readout
                anchors.centerIn: parent
                text: root.display.length > 0 ? root.display
                      : (root.formatAsDuration ? Theme.formatDuration(slider.value)
                         : (Math.round(slider.value) + root.suffix))
                color: root.enabledControl ? Theme.text : Theme.textMuted
                font.pixelSize: Theme.fontSmall
                font.bold: true
            }
        }
    }

    Slider {
        id: slider
        Layout.fillWidth: true
        implicitHeight: 24
        enabled: root.enabledControl
        from: root.from
        to: root.to
        stepSize: root.stepSize
        Binding on value {
            value: root.value
            restoreMode: Binding.RestoreBindingOrValue
        }
        onMoved: root.moved(value)

        background: Rectangle {
            x: slider.leftPadding
            y: slider.topPadding + slider.availableHeight / 2 - height / 2
            implicitWidth: 200
            implicitHeight: 6
            width: slider.availableWidth
            height: 6
            radius: 3
            color: Theme.surfaceAlt
            border.width: 1
            border.color: Theme.borderSubtle

            Rectangle {
                width: Math.max(0, slider.visualPosition * parent.width)
                height: parent.height
                radius: 3
                color: root.enabledControl ? root.accentColor : Theme.textMuted
            }
        }

        handle: Rectangle {
            x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
            y: slider.topPadding + slider.availableHeight / 2 - height / 2
            implicitWidth: 16
            implicitHeight: 16
            radius: 8
            color: root.enabledControl ? "#ffffff" : Theme.surfaceAlt
            border.width: slider.pressed ? 3 : 2
            border.color: root.enabledControl
                          ? (slider.hovered || slider.pressed ? root.accentColor : Theme.border)
                          : Theme.textMuted

            Behavior on border.width { NumberAnimation { duration: 90 } }
        }
    }
}
