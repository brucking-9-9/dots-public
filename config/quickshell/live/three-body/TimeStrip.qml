// The time strip of the orbit view and the satellite view: pause, slower, the speed (a click: back to normal),
// faster. The look, the sizes and the names are the surface view's strip (SurfaceMarks.qml), so the two can
// become one; there is no air switch here. Picture.qml loads it by name behind a Loader (a missing file is a
// picture without a strip) and lays it over the HUD.
//
// It draws and answers hit(x, y); it takes no click, no key and no hover itself. Whoever owns the clicks asks hit() and
// acts on the name: on the lock that is LockSurface.qml's one click handler (so a click here is never the
// password panel's, and with the panel up it is never the strip's), elsewhere Picture.qml's own.
// The rate itself is the simulation's, one for every screen (SimDriver.qml rateSetting / paused).
//
// HIDDEN BUTTONS (Picture.qml decides when): the buttons are only drawn, and only answer hit() / on(), while `shown`
// (the pointer in the screen's bottom band, a click on the clock, a right click: HudMode.qml); `reveal` is how much
// of them is drawn. Right of the strip, two more: the HUD lock (`hudlock`, a padlock: the HUD never goes quiet) and
// the HUD hide button (`hudhide`, an eye: none of the HUD). The PAUSED tag is not a button: it is drawn whenever
// time stands still, at the level of the clock's time (`tagLevel`: it stays in the quiet HUD, so a paused world
// still says so, and goes only when the HUD is hidden).
//
// QUIET: at rest it is dim. It comes up while the pointer moves over or near it and for a few seconds after a
// click on it, and it stays up for as long as time does not run at its normal speed, so a paused or very slow
// world never looks like a hang: the pause button is lit and shows the way on, and PAUSED breathes over it.
import QtQuick
import "sim.js" as Sim

Item {
    id: strip
    property string assets
    property real rateSetting: 1
    property bool paused: false
    property real clock: 0                          // seconds on the wall, from the scene's driver
    property real stripY: 0.885                     // the strip's centre line, screen heights from the top
    // clicks count (the owner's: the picture is lit, not diving, not veiled). hit() answers "" without it
    property bool live: true
    property real fade: 1                           // the owner's part of the opacity (the HUD's intro, the dive)
    property real rest: 0.42                        // how dim at rest
    property bool shown: true                       // the buttons are wanted; false: as if there were none
    property real reveal: 1                         // how much of them is drawn (the owner eases it)
    // they take clicks only once they are drawn (a third of the way in): never a button that cannot be seen yet
    readonly property bool clickable: shown && reveal >= 0.3
    property real tagLevel: 1                       // the PAUSED tag's part of the opacity (the clock time's level)
    property bool hudLocked: false                  // the two HUD buttons' states (HudMode.qml lockOn, hidden)
    property bool hudHidden: false
    readonly property real k: height / 1600
    readonly property color theme: "#97c3ff"
    readonly property color pink: "#ff0055"

    readonly property var buttons: {
        const bw = 46 * k, gap = 10 * k, rw = 110 * k, apart = 26 * k;
        const total = 3 * bw + rw + 3 * gap, x0 = width / 2 - total / 2, y = stripY * height - bw / 2;
        const x4 = x0 + total + apart;              // (the time buttons stay centred; the HUD's two sit right of them)
        return [
            { name: "pause", x: x0, y: y, w: bw, h: bw },
            { name: "slower", x: x0 + bw + gap, y: y, w: bw, h: bw },
            { name: "normal", x: x0 + 2 * (bw + gap), y: y, w: rw, h: bw },
            { name: "faster", x: x0 + 2 * (bw + gap) + rw + gap, y: y, w: bw, h: bw },
            { name: "hudlock", x: x4, y: y, w: bw, h: bw },
            { name: "hudhide", x: x4 + bw + gap, y: y, w: bw, h: bw }
        ];
    }
    readonly property var stripRect: ({ x0: buttons[0].x, y0: buttons[0].y, x1: buttons[5].x + buttons[5].w, y1: buttons[0].y + buttons[0].h })
    // the strip with its tag, as the HUD's zones are written ([x0, x1, y0, y1]: x in screen heights from the
    // centre, y from the top), for whatever moves and should keep off it
    readonly property var zone: {
        const h = Math.max(1, height), s = stripRect, pad = 10 * k;
        return [(s.x0 - pad - width / 2) / h, (s.x1 + pad - width / 2) / h, (s.y0 - 40 * k) / h, (s.y1 + pad) / h];
    }
    // the readout, as the surface view writes it (surface.js rateText): "1×", "16×", "1/8×"
    readonly property string rateText: !(rateSetting > 0) ? "0×" : rateSetting >= 1 ? Math.round(rateSetting) + "×" : "1/" + Math.round(1 / rateSetting) + "×"
    readonly property bool normal: rateSetting === 1 && !paused

    // what is at a point: a button's name, or "" (also between two buttons, and while clicks do not count: see on())
    function hit(px, py) {
        if (!live || !visible || !clickable) return "";
        for (const b of buttons) if (px >= b.x - 4 * k && px <= b.x + b.w + 4 * k && py >= b.y - 4 * k && py <= b.y + b.h + 4 * k) return b.name;
        return "";
    }
    // is a point on the strip as drawn (the gaps between its buttons included), whether or not clicks count yet:
    // a click on a strip that can be seen is never anybody else's
    function on(px, py) {
        const s = stripRect;
        return visible && clickable && px >= s.x0 - 4 * k && px <= s.x1 + 4 * k && py >= s.y0 - 4 * k && py <= s.y1 + 4 * k;
    }

    // ── quiet ──
    property bool near: false                       // the pointer moved over or near it a moment ago
    property bool used: false                       // a click on it a moment ago
    function woke() { used = true; usedOff.restart(); }
    Timer { id: usedOff; interval: 4000; onTriggered: strip.used = false }
    Timer { id: nearOff; interval: 3000; onTriggered: strip.near = false }
    readonly property real level: near || used || !normal ? 1 : rest
    property real shownLevel: level
    Behavior on shownLevel { NumberAnimation { duration: 260; easing.type: Easing.InOutQuad } }
    opacity: fade
    visible: opacity > 0.01
    // the pointer moved to (px, py) (the owner's hover: this item is under the camera's input layer and gets none)
    function pointerAt(px, py) {
        const s = stripRect, m = 70 * k;
        if (px < s.x0 - m || px > s.x1 + m || py < s.y0 - m || py > s.y1 + m) return;
        near = true; nearOff.restart();
    }

    FontLoader { id: rajdhani; source: strip.assets ? strip.assets + "/fonts/Rajdhani-Medium.otf" : "" }

    Item {
        id: row
        anchors.fill: parent
        opacity: strip.shownLevel * strip.reveal
        visible: opacity > 0.01
        Repeater {
            model: strip.buttons
            Item {
                id: btn
                required property var modelData
                readonly property string name: modelData.name
                readonly property bool icon: name === "hudlock" || name === "hudhide"
                readonly property bool lit: (name === "pause" && strip.paused) || (name === "normal" && strip.normal)
                                            || (name === "hudlock" && strip.hudLocked) || (name === "hudhide" && strip.hudHidden)
                // (the ladder's ends: nothing slower than 1/64, nothing faster than 16)
                readonly property bool spent: (name === "slower" && strip.rateSetting <= Sim.RATE_MIN) || (name === "faster" && strip.rateSetting >= Sim.RATE_MAX)
                readonly property color ink: name === "pause" && strip.paused ? strip.pink : strip.theme
                x: modelData.x; y: modelData.y; width: modelData.w; height: modelData.h
                Rectangle { anchors.fill: parent; color: Qt.alpha(btn.ink, btn.lit ? 0.16 : 0.05); border.color: btn.ink; border.width: Math.max(1, strip.k * 1.5); opacity: btn.spent ? 0.25 : 0.55; radius: 2 * strip.k }
                Text {
                    visible: !btn.icon
                    anchors.centerIn: parent
                    text: btn.name === "pause" ? (strip.paused ? "▶" : "❚❚")
                          : btn.name === "slower" ? "«" : btn.name === "faster" ? "»" : strip.rateText
                    color: btn.ink; opacity: btn.spent || (btn.name === "normal" && strip.paused) ? 0.4 : 0.85
                    font.family: rajdhani.name; // (the pause and play signs come from a fallback face, drawn larger than Rajdhani's letters: a size down)
                    font.pixelSize: Math.max(1, (btn.name === "normal" ? 28 : btn.name === "pause" ? 21 : 26) * strip.k); font.letterSpacing: 1 * strip.k
                    textFormat: Text.PlainText
                }
                // the HUD lock: a padlock, shut while the lock is on
                Item {
                    id: padlock
                    visible: btn.name === "hudlock"
                    anchors.centerIn: parent
                    width: 18 * strip.k; height: 22 * strip.k
                    readonly property real line: Math.max(1, 1.5 * strip.k)
                    Item {          // the shackle: the top half of a rounded loop, lifted and open while the lock is off
                        x: 3 * strip.k; y: strip.hudLocked ? 0 : -3 * strip.k
                        width: 12 * strip.k; height: 10 * strip.k
                        clip: true
                        Behavior on y { NumberAnimation { duration: 150 } }
                        Rectangle { width: parent.width; height: 20 * strip.k; radius: width / 2; color: "transparent"; border.color: strip.theme; border.width: padlock.line; opacity: 0.85 }
                    }
                    Rectangle { y: 10 * strip.k; width: parent.width; height: 12 * strip.k; radius: 1.5 * strip.k; color: Qt.alpha(strip.theme, strip.hudLocked ? 0.5 : 0); border.color: strip.theme; border.width: padlock.line; opacity: 0.85 }
                    Rectangle { x: parent.width / 2 - width / 2; y: 14 * strip.k; width: Math.max(1, 2 * strip.k); height: 4 * strip.k; color: strip.theme; opacity: 0.85 }
                }
                // the HUD hide button: an eye, struck through while the HUD is hidden
                Item {
                    visible: btn.name === "hudhide"
                    anchors.centerIn: parent
                    width: 24 * strip.k; height: 14 * strip.k
                    Rectangle { anchors.fill: parent; radius: height / 2; color: "transparent"; border.color: strip.theme; border.width: Math.max(1, 1.5 * strip.k); opacity: 0.85 }
                    Rectangle { anchors.centerIn: parent; width: 6 * strip.k; height: width; radius: width / 2; color: strip.theme; opacity: 0.85 }
                    Rectangle {
                        visible: strip.hudHidden
                        anchors.centerIn: parent
                        width: 30 * strip.k; height: Math.max(1, 1.5 * strip.k); rotation: -35; antialiasing: true
                        color: strip.theme; opacity: 0.9
                    }
                }
            }
        }
    }
    // paused: said in words over the strip, breathing on the wall clock (the world stands still, the lock does not)
    Text {
        id: tag
        visible: strip.paused && strip.tagLevel > 0.01
        x: strip.width / 2 - width / 2
        y: strip.stripRect.y0 - 12 * strip.k - height
        text: "PAUSED"
        color: strip.pink
        font.family: rajdhani.name; font.pixelSize: Math.max(1, 20 * strip.k); font.letterSpacing: 5 * strip.k
        textFormat: Text.PlainText
        // (from the scene's own clock, which a pause does not stop: no animation of its own, so a paused lock
        // draws no more frames than a running one)
        opacity: strip.tagLevel * (0.725 + 0.275 * Math.cos(2 * Math.PI * strip.clock / 1.8))
    }
}
