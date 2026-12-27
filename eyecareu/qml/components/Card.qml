import QtQuick
import QtQuick.Layouts
import "../theme"

Rectangle {
    id: root

    default property alias content: inner.data
    property string title: ""
    property string subtitle: ""
    property bool compact: false

    color: Theme.surface
    radius: Theme.radius
    border.color: Theme.border
    border.width: 1
    clip: true
    implicitHeight: column.implicitHeight + (root.compact ? 24 : Theme.pad * 2)
    implicitWidth: 320

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.compact ? 12 : Theme.pad
        spacing: root.compact ? 8 : Theme.gap

        ColumnLayout {
            visible: root.title.length > 0 || root.subtitle.length > 0
            Layout.fillWidth: true
            spacing: 2

            Text {
                visible: root.title.length > 0
                text: root.title
                color: Theme.text
                font.pixelSize: Theme.fontTitle
                font.bold: true
                Layout.fillWidth: true
            }

            Text {
                visible: root.subtitle.length > 0
                text: root.subtitle
                color: Theme.textDim
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        ColumnLayout {
            id: inner
            Layout.fillWidth: true
            spacing: root.compact ? 8 : Theme.gap
        }
    }
}
