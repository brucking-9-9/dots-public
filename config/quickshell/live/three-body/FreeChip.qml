// The satellite view's FREE chip: while a drag has turned the look away from the tracked sun (SatelliteRig.qml
// `freed`), a small chip bottom centre, over the time strip's row, says so. Its thin ring drains over the wait
// before the lock swings back (freeLeft; every drag or scroll fills it again). A click on it holds the look free
// (the ring solid, "FREE · HELD") until it is clicked again or a sun is clicked. Picture.qml loads it by name (a
// missing file is a view without one) and asks hit(); the lock's click handler acts (LockSurface.qml).
//
// Why there: the tracking readout under the sun's label moves with the sun and goes to the edge with it, and the
// distance rows are dense; the bottom centre holds only the (hidden) time strip and the years line, and it is
// where the other time controls are.
import QtQuick
import QtQuick.Shapes

Item {
    id: chip
    property var rig: null                          // SatelliteRig
    property string assets
    property real fade: 1                           // the owner's part of the opacity (the satellite view's share, the quiet HUD)
    property real chipY: 0.815                      // the chip's centre line, screen heights from the top
    readonly property real k: height / 1600
    readonly property color theme: "#97c3ff"

    readonly property bool on: rig !== null && rig.freed === true && rig.tracking >= 0
    readonly property bool held: on && rig.freeHeld === true
    readonly property real remain: on ? rig.freeLeft : 0

    property real shownLevel: on ? 1 : 0
    Behavior on shownLevel { NumberAnimation { duration: 200 } }
    opacity: fade * shownLevel
    visible: opacity > 0.01

    readonly property real ringR: 9 * k
    readonly property real padX: 14 * k
    readonly property real w: padX + 2 * ringR + 10 * k + label.implicitWidth + padX
    readonly property real h: 36 * k
    readonly property var box: ({ x0: width / 2 - w / 2, y0: chipY * height - h / 2, x1: width / 2 + w / 2, y1: chipY * height + h / 2 })
    // the chip as the HUD's zones are written ([x0, x1, y0, y1]: x in screen heights from the centre, y from the top)
    readonly property var zone: {
        const H = Math.max(1, height), b = box, pad = 10 * k;
        return [(b.x0 - pad - width / 2) / H, (b.x1 + pad - width / 2) / H, (b.y0 - pad) / H, (b.y1 + pad) / H];
    }
    // is (px, py) on the chip as it is drawn (and there is a free look to act on)
    function hit(px, py) {
        const b = box, m = 6 * k;
        return on && opacity > 0.3 && px >= b.x0 - m && px <= b.x1 + m && py >= b.y0 - m && py <= b.y1 + m;
    }

    FontLoader { id: rajdhani; source: chip.assets ? chip.assets + "/fonts/Rajdhani-Medium.otf" : "" }

    Rectangle {
        x: chip.box.x0; y: chip.box.y0; width: chip.w; height: chip.h
        radius: chip.h / 2
        color: Qt.alpha(chip.theme, chip.held ? 0.16 : 0.06)
        border.color: chip.theme; border.width: Math.max(1, 1.5 * chip.k)
        opacity: 0.7
    }
    // the ring: a faint track, the time left on it (from the top, clockwise), solid when held
    Shape {
        id: ring
        x: chip.box.x0 + chip.padX; y: chip.chipY * chip.height - chip.ringR
        width: 2 * chip.ringR; height: width
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Qt.alpha(chip.theme, 0.25); strokeWidth: Math.max(1, 1.5 * chip.k); fillColor: "transparent"
            PathAngleArc { centerX: chip.ringR; centerY: chip.ringR; radiusX: chip.ringR; radiusY: chip.ringR; startAngle: 0; sweepAngle: 360 }
        }
        ShapePath {
            strokeColor: chip.theme; strokeWidth: Math.max(1, (chip.held ? 2.5 : 1.5) * chip.k); fillColor: "transparent"
            capStyle: ShapePath.FlatCap
            PathAngleArc { centerX: chip.ringR; centerY: chip.ringR; radiusX: chip.ringR; radiusY: chip.ringR; startAngle: -90; sweepAngle: 360 * (chip.held ? 1 : chip.remain) }
        }
    }
    Rectangle {         // held: a dot in the ring
        visible: chip.held
        x: ring.x + chip.ringR - width / 2; y: ring.y + chip.ringR - height / 2
        width: 6 * chip.k; height: width; radius: width / 2
        color: chip.theme; opacity: 0.9
    }
    Text {
        id: label
        x: ring.x + ring.width + 10 * chip.k
        y: chip.chipY * chip.height - height / 2
        text: chip.held ? "FREE · HELD" : "FREE"
        color: chip.theme; opacity: 0.9
        font.family: rajdhani.name; font.pixelSize: Math.max(1, 20 * chip.k); font.letterSpacing: 4 * chip.k
        textFormat: Text.PlainText
    }
}
