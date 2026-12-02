import QtQuick

Canvas {
    id: glass
    required property color baseColor
    required property color rimColor
    required property color warmColor
    required property color coolColor
    required property color accentColor
    property real cornerRadius: 24
    property real lighting: 1
    renderTarget: Canvas.Image
    antialiasing: true
    function tint(c,a) { return Qt.rgba(c.r,c.g,c.b,a) }
    onBaseColorChanged: requestPaint()
    onRimColorChanged: requestPaint()
    onWarmColorChanged: requestPaint()
    onCoolColorChanged: requestPaint()
    onAccentColorChanged: requestPaint()
    onCornerRadiusChanged: requestPaint()
    onLightingChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    Component.onCompleted: requestPaint()
    onPaint: {
        const c=getContext("2d")
        c.reset()
        c.clearRect(0,0,width,height)
        if(width<2 || height<2) return
        const w=width,h=height,r=Math.min(cornerRadius,(w-1)/2,(h-1)/2)
        c.beginPath()
        c.moveTo(.5+r,.5); c.lineTo(w-.5-r,.5)
        c.quadraticCurveTo(w-.5,.5,w-.5,.5+r)
        c.lineTo(w-.5,h-.5-r); c.quadraticCurveTo(w-.5,h-.5,w-.5-r,h-.5)
        c.lineTo(.5+r,h-.5); c.quadraticCurveTo(.5,h-.5,.5,h-.5-r)
        c.lineTo(.5,.5+r); c.quadraticCurveTo(.5,.5,.5+r,.5)
        c.closePath()
        c.fillStyle=baseColor; c.fill()
        const extent=Math.max(h,w*.65)
        const warm=c.createRadialGradient(w*.10,h*.72,0,w*.10,h*.72,extent*.83)
        warm.addColorStop(0,tint(warmColor,.20*lighting))
        warm.addColorStop(.48,tint(warmColor,.085*lighting))
        warm.addColorStop(1,tint(warmColor,0))
        c.fillStyle=warm; c.fill()
        const cool=c.createRadialGradient(w*.57,h*.28,0,w*.57,h*.28,extent*.59)
        cool.addColorStop(0,tint(coolColor,.12*lighting))
        cool.addColorStop(.52,tint(accentColor,.055*lighting))
        cool.addColorStop(1,tint(coolColor,0))
        c.fillStyle=cool; c.fill()
        c.strokeStyle=rimColor; c.lineWidth=1; c.stroke()
    }
}
