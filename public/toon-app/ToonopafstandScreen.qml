import QtQuick 2.1
import qb.components 1.0

// Groot scherm: QR-code en in gewone taal wat je ermee doet.
Screen {
    id: screen
    screenTitle: "Toon op Afstand"

    onShown: app.readTile()

    Rectangle {
        anchors.fill: parent
        color: "white"

        QrCode {
            id: bigQr
            anchors { left: parent.left; leftMargin: isNxt ? 40 : 30; verticalCenter: parent.verticalCenter }
            width: Math.min(parent.height - 40, isNxt ? 360 : 280)
            height: width
            text: app.qrUrl
            visible: app.ready
        }

        Column {
            anchors { left: bigQr.right; leftMargin: isNxt ? 40 : 28; right: parent.right; rightMargin: 30; verticalCenter: parent.verticalCenter }
            spacing: isNxt ? 14 : 10

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: !app.ready ? "De app wordt geïnstalleerd. Dit scherm ververst vanzelf."
                    : app.tsUrl.length > 0 ? "Scan de code met je telefoon. Deze link werkt thuis én onderweg (de Tailscale-app moet aan staan)."
                    : "Scan de code met je telefoon terwijl je thuis op wifi bent."
                color: "#565656"
                font { family: qfont.semiBold.name; pixelSize: isNxt ? 22 : 18 }
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: app.ready
                text: "Zet de pagina daarna op je beginscherm: iPhone via Deel en Zet op beginscherm, Android via het menu en App installeren."
                color: "#8c8c8c"
                font.pixelSize: isNxt ? 17 : 14
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: app.ready && app.tsUrl.length === 0
                text: "Ook onderweg bedienen? Kies in de app Menu en dan Buitenshuis."
                color: "#E64F09"
                font.pixelSize: isNxt ? 17 : 14
            }
            Text {
                width: parent.width
                wrapMode: Text.WrapAnywhere
                visible: app.ready
                text: app.qrUrl
                color: "#8c8c8c"
                font.pixelSize: isNxt ? 15 : 12
            }
            Text {
                text: app.appVersion.length > 0 ? "Versie " + app.appVersion : ""
                color: "#bbbbbb"
                font.pixelSize: isNxt ? 13 : 11
            }
        }
    }
}
