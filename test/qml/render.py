# Rendert de Toon-app (tegel en scherm) met nep-qb-componenten, en leest de QR-codes terug met OpenCV.
#   python3 test/qml/render.py <uitvoermap>
import os, sys, json, pathlib
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen"); os.environ["QML_XHR_ALLOW_FILE_READ"] = "1"
from PySide6.QtCore import QUrl, QObject, Slot, Property, QTimer
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlEngine, QQmlComponent
from PySide6.QtQuick import QQuickWindow, QQuickItem
import cv2
HERE = pathlib.Path(__file__).resolve().parent; APP = HERE.parents[1] / "public" / "toon-app"; OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "/tmp")
OUT.mkdir(parents=True, exist_ok=True)
class Reg(QObject):
    @Slot(str, "QVariant", "QVariant", "QVariant", "QVariant")
    def registerWidget(self, *a): pass
class Font(QObject):
    def __init__(self): super().__init__(); self._s = SemiBold()
    @Property(QObject, constant=True)
    def semiBold(self): return self._s
class SemiBold(QObject):
    @Property(str, constant=True)
    def name(self): return "Sans"
class Dim(QObject):
    @Property(bool, constant=True)
    def dimmedColors(self): return False
g = QGuiApplication([]); eng = QQmlEngine(); eng.addImportPath(str(HERE / "stubs"))
ctx = eng.rootContext(); reg, font, dim = Reg(), Font(), Dim()
ctx.setContextProperty("registry", reg); ctx.setContextProperty("qfont", font); ctx.setContextProperty("screenStateController", dim)
ctx.setContextProperty("isNxt", True); ctx.setContextProperty("stage", None)
KEEP = []
def make(f, parent=None):
    c = QQmlComponent(eng, QUrl.fromLocalFile(str(APP / f)))
    o = c.create(); KEEP.append((c, o))
    if o is not None: QQmlEngine.setObjectOwnership(o, QQmlEngine.CppOwnership)
    if o is None: raise SystemExit("QML-fout in %s: %s" % (f, [e.toString() for e in c.errors()]))
    return o
ok = True
for case, tile in [("thuis", {"lan": "http://192.168.1.23/pwa/", "ts": "", "tsState": "", "version": "v3.6.0"}),
                   ("tailscale", {"lan": "http://192.168.1.23/pwa/", "ts": "https://toon.tail1234.ts.net/pwa/", "tsState": "Running", "version": "v3.6.0"})]:
    pathlib.Path("/mnt/data/toon-pwa").mkdir(parents=True, exist_ok=True)
    pathlib.Path("/mnt/data/toon-pwa/tile.json").write_text(json.dumps(tile))
    app = make("ToonopafstandApp.qml"); ctx.setContextProperty("app", app)
    for _ in range(20): g.processEvents()
    QTimer.singleShot(300, g.quit); g.exec()
    want = tile["ts"] or tile["lan"]
    if app.property("qrUrl") != want: print("✗ qrUrl", app.property("qrUrl")); ok = False
    if app.property("tscCommandFile") is None: pass
    for name, f, w, h in [("tegel", "ToonopafstandTile.qml", 232, 218), ("scherm", "ToonopafstandScreen.qml", 1024, 520)]:
        win = QQuickWindow(); win.resize(w, h); item = make(f); item.setParentItem(win.contentItem()); item.setWidth(w); item.setHeight(h)
        win.show()
        for _ in range(30): g.processEvents()
        QTimer.singleShot(500, g.quit); g.exec()
        img = win.grabWindow(); p = str(OUT / f"toon-app-{case}-{name}.png"); img.save(p)
        data, pts, _ = cv2.QRCodeDetector().detectAndDecode(cv2.imread(p))
        if data == want: print(f"✓ {case} {name}: QR leest '{data}'")
        else: print(f"✗ {case} {name}: QR leest '{data}', verwacht '{want}'"); ok = False
        win.close()
    # de app moet tsc gevraagd hebben het script te draaien
    fio = [o for o in app.children() if o.property('source') == 'file:///tmp/tsc.command']
    if not fio or fio[0].property('written') != 'external-toonopafstand': print('✗ tsc-opdracht niet geschreven'); ok = False
    else: print('✓ tsc-opdracht external-toonopafstand geschreven')
print("klaar" if ok else "FOUTEN"); sys.exit(0 if ok else 1)
