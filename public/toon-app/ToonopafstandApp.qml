import QtQuick 2.1
import FileIO 1.0
import qb.components 1.0
import qb.base 1.0

// Toon op Afstand: tegel met een QR-code naar de app. Bij elke start van het Toon-scherm vraagt de
// tegel het tsc-script om toonopafstand.sh te draaien; dat installeert de app of herstelt hem na een
// firmware-update. De tegel leest daarna /mnt/data/toon-pwa/tile.json (adres thuis en via Tailscale).
App {
    id: tpaApp

    property url tileUrl: "ToonopafstandTile.qml"
    property url screenUrl: "ToonopafstandScreen.qml"
    property url thumbnailIcon: "drawables/icon.svg"

    property string lanUrl: ""
    property string tsUrl: ""
    property string tsState: ""
    property string appVersion: ""
    property bool ready: false
    // de link voor de QR-code: via Tailscale als dat klaar is (werkt thuis én onderweg), anders thuis
    property string qrUrl: tsUrl.length > 0 ? tsUrl : lanUrl
    property int tries: 0

    function init() {
        registry.registerWidget("tile", tileUrl, this, "toonopafstandTile", {
            thumbLabel: "Op afstand",
            thumbIcon: thumbnailIcon,
            thumbCategory: "general",
            thumbWeight: 30,
            baseTileWeight: 10,
            thumbIconVAlignment: "center"
        })
        registry.registerWidget("screen", screenUrl, this, "toonopafstandScreen", {lazyLoadScreen: true})
    }

    Component.onCompleted: {
        requestScript()
        readTile()
    }

    // vraag tsc om toonopafstand.sh te draaien, alleen als er geen andere opdracht klaarstaat
    function requestScript() {
        var pending = ""
        try { pending = tscCommandFile.read() } catch (e) {}
        if (pending.length === 0)
            tscCommandFile.write("external-toonopafstand")
    }

    function readTile() {
        var x = new XMLHttpRequest()
        x.onreadystatechange = function() {
            if (x.readyState !== 4) return
            try {
                var j = JSON.parse(x.responseText)
                lanUrl = String(j.lan || "")
                tsUrl = String(j.ts || "")
                tsState = String(j.tsState || "")
                appVersion = String(j.version || "")
                ready = lanUrl.length > 0 || tsUrl.length > 0
            } catch (e) {
                ready = false
            }
        }
        x.open("GET", "file:///mnt/data/toon-pwa/tile.json")
        x.send()
    }

    // eerst vaak (installatie loopt), daarna elke minuut (IP-adres of Tailscale kan veranderen)
    Timer {
        interval: tpaApp.ready ? 60000 : 10000
        running: true
        repeat: true
        onTriggered: {
            tpaApp.readTile()
            tpaApp.tries++
            if (!tpaApp.ready && tpaApp.tries === 30) tpaApp.requestScript()
        }
    }

    FileIO {
        id: tscCommandFile
        source: "file:///tmp/tsc.command"
    }
}
