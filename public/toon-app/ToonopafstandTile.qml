import QtQuick 2.1
import qb.components 1.0

// Tegel: kleine QR-code met "Scan voor de app". Tik voor een groot scherm met uitleg.
Tile {
    id: root
    property bool dimmed: screenStateController.dimmedColors

    onClicked: stage.openFullscreen(app.screenUrl)
    onVisibleChanged: if (visible) app.readTile()

    Rectangle {
        anchors.fill: parent
        anchors.margins: 6
        radius: 9
        color: root.dimmed ? "black" : "white"

        Text {
            id: title
            anchors { top: parent.top; topMargin: 10; horizontalCenter: parent.horizontalCenter }
            text: "Op afstand"
            color: root.dimmed ? "#dddddd" : "#565656"
            font { family: qfont.semiBold.name; pixelSize: isNxt ? 18 : 15 }
        }

        QrCode {
            anchors { top: title.bottom; topMargin: 4; horizontalCenter: parent.horizontalCenter }
            width: Math.min(parent.width - 30, parent.height - title.height - 44)
            height: width
            text: app.qrUrl
            visible: app.ready && !root.dimmed
        }

        Text {
            anchors.centerIn: parent
            visible: !app.ready
            width: parent.width - 24
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            text: "Bezig met installeren…"
            color: root.dimmed ? "#cccccc" : "#8c8c8c"
            font.pixelSize: isNxt ? 15 : 13
        }

        Text {
            anchors { bottom: parent.bottom; bottomMargin: 8; horizontalCenter: parent.horizontalCenter }
            text: app.ready ? (app.tsUrl.length > 0 ? "Scan: thuis en onderweg" : "Scan met je telefoon") : ""
            color: root.dimmed ? "#cccccc" : "#E64F09"
            font.pixelSize: isNxt ? 14 : 12
        }
    }
}
