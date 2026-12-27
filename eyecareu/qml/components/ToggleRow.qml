import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../theme"

RowLayout {
    id: root

    property string label: ""
    property string description: ""
    property bool checked: false
    property bool compact: false
    property color activeColor: Theme.accent
    signal activated(bool value)

    Layout.fillWidth: true
    spacing: 12

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        Text {
            text: root.label
            color: Theme.text
            font.pixelSize: Theme.fontBase
            font.bold: root.checked && root.compact
            Layout.fillWidth: true
        }
        Text {
            visible: root.description.length > 0
            text: root.description
            color: Theme.textDim
            font.pixelSize: Theme.fontSmall
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }
    }

    Switch {
        id: control
        Binding on checked {
            value: root.checked
            restoreMode: Binding.RestoreBindingOrValue
        }
        indicator: Rectangle {
            implicitWidth: 42
            implicitHeight: 22
            x: control.leftPadding
            y: parent.height / 2 - height / 2
            radius: 11
            color: control.checked ? root.activeColor : Theme.surfaceAlt
            border.color: control.checked ? root.activeColor : Theme.border
            border.width: 1

            Behavior on color { ColorAnimation { duration: 120 } }

            Rectangle {
                x: control.checked ? parent.width - width - 3 : 3
                y: 3
                width: 16
                height: 16
                radius: 8
                color: control.checked ? "#ffffff" : (Theme.dark ? "#c9d1d9" : "#ffffff")
                border.color: control.checked ? root.activeColor : Theme.border
                border.width: 1

                Behavior on x { NumberAnimation { duration: 120 } }
            }
        }
        onToggled: root.activated(checked)
    }
}
