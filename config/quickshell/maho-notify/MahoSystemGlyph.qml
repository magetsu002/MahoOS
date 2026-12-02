import QtQuick

// Original vector paths on a shared 24-unit optical grid.
Item {
    id: root
    property string symbol: "wifi"
    property color glyphColor: "white"
    property bool disabled: false
    property real strokeWidth: 1.85
    implicitWidth: 24
    implicitHeight: 24
    Canvas {
        id: canvas
        anchors.fill: parent
        renderTarget: Canvas.Image
        antialiasing: true
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()
        onPaint: {
            const c = getContext("2d")
            c.reset()
            c.clearRect(0, 0, width, height)
            const scale = Math.min(width, height) / 24
            if (scale <= 0) return
            c.translate((width-24*scale)/2, (height-24*scale)/2)
            c.scale(scale, scale)
            c.strokeStyle = root.glyphColor
            c.fillStyle = root.glyphColor
            c.lineWidth = root.strokeWidth
            c.lineCap = "round"
            c.lineJoin = "round"
            function line(x,y,x2,y2) {
                c.beginPath(); c.moveTo(x,y); c.lineTo(x2,y2); c.stroke()
            }
            function arc(radius) {
                c.beginPath()
                c.arc(12, 18.1, radius, -Math.PI*0.75, -Math.PI*0.25, false)
                c.stroke()
            }
            if (root.symbol === "wifi") {
                arc(11.2); arc(7.5); arc(3.9)
                c.beginPath(); c.arc(12,18.1,1.35,0,Math.PI*2); c.fill()
                if (root.disabled) line(4,4,20,20)
            } else if (root.symbol === "bluetooth") {
                c.beginPath()
                c.moveTo(12,3); c.lineTo(18,8); c.lineTo(6,19)
                c.moveTo(6,5); c.lineTo(18,16); c.lineTo(12,21); c.lineTo(12,3)
                c.stroke()
            } else if (root.symbol === "headphones") {
                c.beginPath(); c.arc(12,12,8,Math.PI,2*Math.PI); c.stroke()
                line(4,12,4,18); line(20,12,20,18)
                c.beginPath(); c.moveTo(4,13); c.lineTo(7,13); c.lineTo(7,20); c.lineTo(4,20); c.closePath(); c.stroke()
                c.beginPath(); c.moveTo(20,13); c.lineTo(17,13); c.lineTo(17,20); c.lineTo(20,20); c.closePath(); c.stroke()
            } else if (root.symbol === "speaker") {
                c.strokeRect(5,3,14,18); c.beginPath(); c.arc(12,14,3.8,0,Math.PI*2); c.stroke()
                c.beginPath(); c.arc(12,7,1,0,Math.PI*2); c.fill()
            } else if (root.symbol === "keyboard") {
                c.strokeRect(3,6,18,12)
                for (let i=0;i<4;i++) for(let j=0;j<2;j++) line(6+i*4,9+j*3,7+i*4,9+j*3)
                line(8,15,16,15)
            } else if (root.symbol === "mouse") {
                c.beginPath(); c.moveTo(12,3); c.bezierCurveTo(3,3,3,21,12,21); c.bezierCurveTo(21,21,21,3,12,3); c.stroke(); line(12,4,12,10)
            } else if (root.symbol === "phone") {
                c.strokeRect(7,3,10,18); line(10,18,14,18)
            } else if (root.symbol === "computer") {
                c.strokeRect(3,4,18,13); line(12,17,12,21); line(8,21,16,21)
            } else if (root.symbol === "controller") {
                c.beginPath(); c.moveTo(7,7); c.lineTo(17,7); c.quadraticCurveTo(20,7,21,15); c.quadraticCurveTo(22,20,17,17); c.lineTo(14,14); c.lineTo(10,14); c.lineTo(7,17); c.quadraticCurveTo(2,20,3,15); c.quadraticCurveTo(4,7,7,7); c.stroke()
                line(7,9,7,13); line(5,11,9,11); c.beginPath(); c.arc(17,11,1.1,0,Math.PI*2); c.fill()
            } else if (root.symbol === "moon") {
                // Smooth circular crescent, with both tips on the same optical diagonal.
                c.beginPath()
                c.moveTo(12.6,3.3)
                c.bezierCurveTo(6.5,3.0,3.2,7.4,3.2,12)
                c.bezierCurveTo(3.2,17.0,7.2,20.8,12,20.8)
                c.bezierCurveTo(16.6,20.8,20.6,17.2,20.8,11.5)
                c.bezierCurveTo(18.3,14.5,13.9,14.6,11.5,12.0)
                c.bezierCurveTo(9.1,9.4,9.7,5.8,12.6,3.3)
                c.closePath(); c.stroke()
            } else if (root.symbol === "bell") {
                c.beginPath(); c.moveTo(4,17); c.quadraticCurveTo(7,14,7,9)
                c.bezierCurveTo(7,2,17,2,17,9); c.quadraticCurveTo(17,14,20,17)
                c.closePath(); c.stroke(); c.beginPath(); c.arc(12,18,3,0,Math.PI); c.stroke()
            } else if (root.symbol === "settings") {
                c.beginPath(); c.arc(12,12,7,0,Math.PI*2); c.stroke()
                c.beginPath(); c.arc(12,12,2.8,0,Math.PI*2); c.stroke()
                for(let i=0;i<8;i++){const a=i*Math.PI/4; line(12+7*Math.cos(a),12+7*Math.sin(a),12+10*Math.cos(a),12+10*Math.sin(a))}
            } else if (root.symbol === "trash") {
                line(4,6,20,6)
                line(9,3,15,3)
                c.beginPath(); c.moveTo(6,6); c.lineTo(7,20); c.quadraticCurveTo(7,21,9,21)
                c.lineTo(15,21); c.quadraticCurveTo(17,21,17,20); c.lineTo(18,6); c.stroke()
                line(10,10,10,17); line(14,10,14,17)
            } else if (root.symbol === "lock") {
                c.beginPath()
                c.moveTo(8,10); c.lineTo(8,7.4)
                c.bezierCurveTo(8,2.1,16,2.1,16,7.4)
                c.lineTo(16,10); c.stroke()
                c.beginPath()
                c.moveTo(7,10); c.lineTo(17,10)
                c.quadraticCurveTo(19,10,19,12)
                c.lineTo(19,19); c.quadraticCurveTo(19,21,17,21)
                c.lineTo(7,21); c.quadraticCurveTo(5,21,5,19)
                c.lineTo(5,12); c.quadraticCurveTo(5,10,7,10)
                c.closePath(); c.stroke()
                line(12,14,12,17)
            } else if (root.symbol === "back" || root.symbol === "next") {
                const dir = root.symbol === "back" ? -1 : 1
                c.beginPath()
                c.moveTo(12-3*dir,5.5); c.lineTo(12+3*dir,12)
                c.lineTo(12-3*dir,18.5); c.stroke()
            } else if (root.symbol === "close") {
                line(6,6,18,18); line(18,6,6,18)
            } else if (root.symbol === "plus") {
                line(12,4,12,20); line(4,12,20,12)
            }
        }
    }
    onGlyphColorChanged: canvas.requestPaint()
    onSymbolChanged: canvas.requestPaint()
    onDisabledChanged: canvas.requestPaint()
    onStrokeWidthChanged: canvas.requestPaint()
}
