import QtQuick 2.1
import "qrcode.js" as QR

// QR-code op een Canvas. Wit kader (quiet zone) hoort bij de code, zodat telefoons hem goed lezen.
Item {
    id: qr
    property string text: ""
    property color dark: "black"
    property color light: "white"
    property int modules: 0

    onTextChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.fillStyle = qr.light
            ctx.fillRect(0, 0, width, height)
            if (qr.text.length === 0) return
            var code
            try {
                code = QR.qrcode(0, "M")
                code.addData(qr.text)
                code.make()
            } catch (e) {
                console.log("Toon op Afstand: QR-code mislukt: " + e)
                return
            }
            var n = code.getModuleCount()
            qr.modules = n
            var size = Math.min(width, height)
            var cell = Math.floor(size / (n + 4))   // 2 modules wit rondom
            var off = Math.floor((size - cell * n) / 2)
            ctx.fillStyle = qr.dark
            for (var r = 0; r < n; r++)
                for (var c = 0; c < n; c++)
                    if (code.isDark(r, c))
                        ctx.fillRect(off + c * cell, off + r * cell, cell, cell)
        }
    }
}
