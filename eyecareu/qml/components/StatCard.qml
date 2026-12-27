import QtQuick
import QtQuick.Layouts
import "../theme"

Rectangle {
    id: root

    property string label: ""
    property string value: ""
    property string caption: ""
    property color accent: Theme.accent
    property int valueFontSize: Theme.fontStat

    color: Theme.surface
    radius: Theme.radius
    border.color: Theme.border
    border.width: 1
    clip: true
    implicitHeight: content.implicitHeight + 24
    implicitWidth: 140

    Rectangle {
        width: 3
        radius: 2
        color: root.accent
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.top: parent.top
        anchors.topMargin: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.leftMargin: 22
        anchors.rightMargin: 14
        anchors.topMargin: 12
        anchors.bottomMargin: 12
        spacing: 2

        Text {
            text: root.label
            color: Theme.textDim
            font.pixelSize: Theme.fontTiny
            font.bold: true
            Layout.fillWidth: true
        }
        Text {
            text: root.value
            color: root.accent
            font.pixelSize: root.valueFontSize
            font.bold: true
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
        Text {
            visible: root.caption.length > 0
            text: root.caption
            color: Theme.textDim
            font.pixelSize: Theme.fontTiny
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
    }
}
