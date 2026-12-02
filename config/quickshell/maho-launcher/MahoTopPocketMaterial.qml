import QtQuick

// Top-edge rotation of the accepted Link/Notify organic contour.
// The canvas remains bounded and stationary; only the contour evolves.
Canvas {
    id: glass
    required property real progress
    required property real wing
    required property color baseColor
    required property color rimColor
    required property color warmColor
    required property color coolColor
    required property color accentColor
    renderTarget: Canvas.Image
    antialiasing: true
    function tint(c,a) { return Qt.rgba(c.r,c.g,c.b,a) }
    onProgressChanged: requestPaint()
    onWingChanged: requestPaint()
    onBaseColorChanged: requestPaint()
    onRimColorChanged: requestPaint()
    onWarmColorChanged: requestPaint()
    onCoolColorChanged: requestPaint()
    onAccentColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    Component.onCompleted: requestPaint()
    onPaint: {
        const c = getContext("2d")
        c.reset(); c.clearRect(0,0,width,height)
        const p = Math.max(0,Math.min(1,progress))
        if (p <= .001 || width < 2 || height < 2) return
        const w=width, h=height, phase=Math.max(0,Math.min(1,(p-.68)/.32))
        const tension=Math.pow(Math.sin(Math.PI*phase),2)
        const bottom=Math.min(h,h*p+12*tension)-.5
        if (bottom <= .5) return
        const inset=wing+Math.min(110,(w-2*wing)*.18)*Math.pow(1-p,1.8)-10*tension
        const l=Math.max(wing*.5,inset), r=w-l
        const shoulder=Math.min(wing,l,bottom*.35)
        const radius=Math.min(34,(r-l)*.2,Math.max(0,(bottom-shoulder)*.46))
        c.beginPath()
        c.moveTo(l-shoulder,0)
        c.bezierCurveTo(l-shoulder*.38,0,l,shoulder*.38,l,shoulder)
        c.lineTo(l,bottom-radius)
        c.quadraticCurveTo(l,bottom,l+radius,bottom)
        c.lineTo(r-radius,bottom)
        c.quadraticCurveTo(r,bottom,r,bottom-radius)
        c.lineTo(r,shoulder)
        c.bezierCurveTo(r,shoulder*.38,r+shoulder*.38,0,r+shoulder,0)
        c.fillStyle=baseColor; c.fill()
        const extent=Math.max(h,w*.65)
        const warm=c.createRadialGradient(w*.10,h*.72,0,w*.10,h*.72,extent*.83)
        warm.addColorStop(0,tint(warmColor,.20)); warm.addColorStop(.48,tint(warmColor,.085)); warm.addColorStop(1,tint(warmColor,0))
        c.fillStyle=warm; c.fill()
        const cool=c.createRadialGradient(w*.57,h*.28,0,w*.57,h*.28,extent*.59)
        cool.addColorStop(0,tint(coolColor,.12)); cool.addColorStop(.52,tint(accentColor,.055)); cool.addColorStop(1,tint(coolColor,0))
        c.fillStyle=cool; c.fill()
        // Open stroke: no horizontal line against the actual screen edge.
        c.strokeStyle=rimColor; c.lineWidth=1; c.stroke()
    }
}
