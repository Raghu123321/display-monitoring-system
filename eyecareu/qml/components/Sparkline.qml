import QtQuick
import "../theme"

Rectangle {
    id: root

    property var values: []
    property var secondaryValues: []
    property real maxValue: 100
    property bool autoScale: false
    property color strokeColor: Theme.accent
    property color secondaryColor: Theme.accentBlue
    property color fillColor: Qt.rgba(strokeColor.r, strokeColor.g, strokeColor.b, 0.18)
    property int maxPoints: 60

    color: Theme.dark ? "#0b1016" : "#f6f8fa"
    border.width: 1
    border.color: Theme.borderSubtle
    radius: Theme.radiusSmall
    clip: true
    implicitHeight: 92

    onValuesChanged: canvas.requestPaint()
    onSecondaryValuesChanged: canvas.requestPaint()
    onMaxValueChanged: canvas.requestPaint()
    onStrokeColorChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        anchors.margins: 1

        onPaint: {
            var ctx = getContext("2d")
            var w = width
            var h = height
            ctx.clearRect(0, 0, w, h)

            // Subtle Task Manager gridlines.
            ctx.strokeStyle = Theme.dark ? "rgba(255,255,255,0.06)" : "rgba(0,0,0,0.07)"
            ctx.lineWidth = 1
            for (var gy = 1; gy < 4; gy++) {
                var yy = Math.round(h * gy / 4) + 0.5
                ctx.beginPath()
                ctx.moveTo(0, yy)
                ctx.lineTo(w, yy)
                ctx.stroke()
            }
            for (var gx = 1; gx < 6; gx++) {
                var xx = Math.round(w * gx / 6) + 0.5
                ctx.beginPath()
                ctx.moveTo(xx, 0)
                ctx.lineTo(xx, h)
                ctx.stroke()
            }

            var vals = root.values || []
            var sec = root.secondaryValues || []
            var ceil = Math.max(1, root.maxValue)
            if (root.autoScale) {
                var peak = 1
                for (var i = 0; i < vals.length; i++)
                    peak = Math.max(peak, Number(vals[i]) || 0)
                for (var j = 0; j < sec.length; j++)
                    peak = Math.max(peak, Number(sec[j]) || 0)
                ceil = peak * 1.15
            }

            function drawSeries(arr, stroke, fill, doFill) {
                if (!arr || arr.length < 2) return
                var count = Math.max(2, root.maxPoints)
                var step = w / (count - 1)
                var startX = w - (arr.length - 1) * step

                ctx.beginPath()
                for (var k = 0; k < arr.length; k++) {
                    var x = startX + k * step
                    var v = Math.max(0, Math.min(ceil, Number(arr[k]) || 0))
                    var y = h - 2 - (v / ceil) * (h - 4)
                    if (k === 0) ctx.moveTo(x, y)
                    else ctx.lineTo(x, y)
                }
                ctx.strokeStyle = stroke
                ctx.lineWidth = 1.8
                ctx.stroke()

                if (doFill) {
                    ctx.lineTo(startX + (arr.length - 1) * step, h)
                    ctx.lineTo(startX, h)
                    ctx.closePath()
                    ctx.fillStyle = fill
                    ctx.fill()
                }
            }

            if (sec.length >= 2)
                drawSeries(sec, root.secondaryColor, "transparent", false)
            drawSeries(vals, root.strokeColor, root.fillColor, true)
        }
    }
}
