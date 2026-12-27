import QtQuick
import "../theme"

Rectangle {
    id: root

    property string text: ""
    property color tint: Theme.surfaceAlt
    property color textColor: Theme.textDim
    property color borderColor: Theme.border

    color: tint
    border.color: borderColor
    border.width: 1
    radius: height / 2
    implicitWidth: label.implicitWidth + 16
    implicitHeight: Math.max(22, label.implicitHeight + 6)

    Text {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: root.textColor
        font.pixelSize: Theme.fontTiny
        font.bold: true
    }
}
