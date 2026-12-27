import QtQuick
import "../theme"

Rectangle {
    id: root

    property string text: ""
    property bool primary: false
    property bool danger: false
    property bool active: false
    property bool enabledControl: true
    property int horizontalPadding: 14
    property int verticalPadding: 8
    signal clicked()

    readonly property bool isHighlighted: root.primary || root.active
    readonly property color fillNormal: root.danger
                                        ? Theme.dangerSoft
                                        : (root.isHighlighted ? Theme.accent : Theme.surfaceAlt)
    readonly property color fillHover: root.danger
                                       ? Theme.danger
                                       : (root.isHighlighted ? Qt.lighter(Theme.accent, 1.12) : Theme.surfaceHover)
    readonly property color strokeColor: root.danger
                                         ? Theme.danger
                                         : (root.isHighlighted ? Theme.accent : Theme.border)
    readonly property color labelColor: root.danger
                                        ? (mouse.containsMouse && root.enabledControl ? "#ffffff" : Theme.danger)
                                        : (root.isHighlighted ? "#0d1117" : Theme.text)

    opacity: root.enabledControl ? 1.0 : 0.45
    radius: Theme.radiusSmall
    color: (mouse.containsMouse && root.enabledControl) ? root.fillHover : root.fillNormal
    border.width: 1
    border.color: root.strokeColor
    implicitWidth: label.implicitWidth + root.horizontalPadding * 2
    implicitHeight: Math.max(32, label.implicitHeight + root.verticalPadding * 2)

    Behavior on color { ColorAnimation { duration: 110 } }

    Text {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: root.labelColor
        font.pixelSize: Theme.fontBase
        font.bold: root.isHighlighted
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabledControl
        hoverEnabled: true
        cursorShape: root.enabledControl ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
