import QtQuick
import QtQuick.Layouts
import "../theme"

Rectangle {
    id: root

    property string title: ""
    property string subtitle: ""
    property string badge: ""
    property bool active: false
    property color accentColor: Theme.accent
    property color accentSoftColor: Theme.accentSoft
    property bool compact: false
    signal clicked()

    radius: Theme.radius
    color: root.active
           ? root.accentSoftColor
           : (hoverArea.containsMouse ? Theme.surfaceHover : Theme.surface)
    border.width: root.active ? 2 : 1
    border.color: root.active
                  ? root.accentColor
                  : (hoverArea.containsMouse ? root.accentColor : Theme.border)

    implicitHeight: layout.implicitHeight + (root.compact ? 22 : 28)
    implicitWidth: 160

    Behavior on color { ColorAnimation { duration: 130 } }
    Behavior on border.color { ColorAnimation { duration: 130 } }

    // Crisp left accent bar.
    Rectangle {
        width: 4
        radius: 2
        color: root.accentColor
        opacity: root.active ? 1.0 : (hoverArea.containsMouse ? 0.85 : 0.45)
        anchors.left: parent.left
        anchors.leftMargin: 6
        anchors.top: parent.top
        anchors.topMargin: root.compact ? 10 : 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.compact ? 10 : 12

        Behavior on opacity { NumberAnimation { duration: 130 } }
    }

    ColumnLayout {
        id: layout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 18
        anchors.rightMargin: 12
        spacing: root.compact ? 2 : 4

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Text {
                text: root.title
                color: root.active ? root.accentColor : Theme.text
                font.pixelSize: root.compact ? Theme.fontBase : Theme.fontTitle
                font.bold: true
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Rectangle {
                visible: root.badge.length > 0
                radius: 4
                color: root.active ? root.accentColor : Theme.surfaceAlt
                border.width: root.active ? 0 : 1
                border.color: Theme.border
                implicitWidth: badgeText.implicitWidth + 10
                implicitHeight: badgeText.implicitHeight + 4

                Text {
                    id: badgeText
                    anchors.centerIn: parent
                    text: root.badge
                    color: root.active ? "#0d1117" : Theme.textDim
                    font.pixelSize: Theme.fontTiny - 1
                    font.bold: root.active
                }
            }
        }

        Text {
            visible: root.subtitle.length > 0
            text: root.subtitle
            color: root.active ? Theme.text : Theme.textDim
            font.pixelSize: Theme.fontSmall
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            Layout.fillWidth: true
        }
    }

    MouseArea {
        id: hoverArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
