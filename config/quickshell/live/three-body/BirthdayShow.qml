// The birthday show on the lock screen: a line under the HUD's clock and fireworks. It is
// set off by a word typed into the password field (LockContext.qml partyWord) and by nothing
// else. Loaded by name behind a Loader (LockSurface.qml), above the picture and the dimmer,
// under the login panel; a failure to load it is the lock without it.
// It takes no keys and no pointer: nothing in here handles input.
//
//   shown   the line is up
//   pending the countdown before the show: SIGNAL PENDING and the time left (delayMs from arm()),
//           a rule under it filling up; then SIGNAL RECEIVED and the words
//   live    the fireworks run
//   arm()   the word was typed (again): the countdown starts from the top
//
// The fireworks: an opening volley when `live` begins, then a shell every few seconds. Each
// shell rises from the bottom edge with a spark trail and bursts into one of the palette's
// colours, as a ball or a ring, with a short flash of white glitter. Between shells the
// particle system is paused; the line's colour keeps changing for as long as the show runs.
import QtQuick
import QtQuick.Particles

Item {
    id: show
    property string text: ""
    property string assets: ""          // "file:///…": fonts/ lives under it ("" = none)
    property bool shown: false
    property bool live: false
    property bool pending: false
    property int delayMs: 5000
    property real gap: 6.5              // s between shells after the volley (± 40 %)
    property int volley: 5              // shells in the opening volley
    property int sparks: 110            // particles in one burst

    readonly property real k: height / 1600
    readonly property var palette: ["#00ffc8", "#ff0055", "#d57bff", "#ffd27a", "#97c3ff"]

    // ── the line ─────────────────────────────────────────────────────────
    FontLoader { id: rajdhani; source: show.assets ? show.assets + "/fonts/Rajdhani-Medium.otf" : "" }
    readonly property string face: rajdhani.status === FontLoader.Ready ? rajdhani.name : "sans-serif"

    // the countdown: from the wall clock, so it ends with the context's timer whatever the frames do
    property real armedAt: 0
    property real remaining: 0          // s
    function arm() { armedAt = Date.now(); _tick(); }
    function _tick() { remaining = Math.max(0, (delayMs - (Date.now() - armedAt)) / 1000); }
    onPendingChanged: if (pending && Date.now() - armedAt > 250) arm()
    Timer { interval: 100; repeat: true; running: show.pending && show.shown; onTriggered: show._tick() }
    readonly property real filled: pending ? (delayMs > 0 ? 1 - Math.min(1, remaining * 1000 / delayMs) : 1) : 1

    Item {
        id: line
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0.198 * show.height           // under the HUD's clock and date, over the panel's title
        width: Math.max(label.width, tag.width, rule.full)
        height: label.y + label.height + 8 * show.k
        opacity: show.shown && show.text !== "" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 700 } }

        Text {
            id: tag
            anchors.horizontalCenter: parent.horizontalCenter
            text: show.pending ? "// SIGNAL PENDING" : "// SIGNAL RECEIVED"
            textFormat: Text.PlainText
            color: show.pending ? "#ff0055" : "#97c3ff"; opacity: 0.75
            // waiting: it blinks
            SequentialAnimation on opacity {
                running: show.pending && line.visible
                loops: Animation.Infinite
                NumberAnimation { to: 0.4; duration: 450 }
                NumberAnimation { to: 1; duration: 450 }
                onRunningChanged: if (!running) tag.opacity = 0.75
            }
            font.family: show.face
            readonly property real px: Math.max(10, 24 * show.k)
            font.pixelSize: px
            font.letterSpacing: px * 0.3
        }
        Text {
            id: label
            anchors.horizontalCenter: parent.horizontalCenter
            y: tag.height + 2 * show.k
            text: show.pending ? "T-" + show.remaining.toFixed(1).padStart(4, "0") : show.text.toUpperCase()
            textFormat: Text.PlainText
            color: "#00ffc8"
            style: Text.Outline; styleColor: "#66000000"
            font.family: show.face
            readonly property real px: Math.max(16, 50 * show.k)
            font.pixelSize: px
            font.letterSpacing: px * 0.12
            // the palette, slowly, while the fireworks run; cyan and still otherwise
            SequentialAnimation on color {
                running: show.live && line.visible
                loops: Animation.Infinite
                ColorAnimation { to: "#d57bff"; duration: 2600 }
                ColorAnimation { to: "#ff0055"; duration: 2600 }
                ColorAnimation { to: "#ffd27a"; duration: 2600 }
                ColorAnimation { to: "#00ffc8"; duration: 2600 }
                onRunningChanged: if (!running) label.color = "#00ffc8"
            }
        }
        // a rule under it that draws out from the middle; in the countdown it fills with the time
        Rectangle {
            id: rule
            readonly property real full: show.pending ? 560 * show.k : label.width + 60 * show.k
            anchors.horizontalCenter: parent.horizontalCenter
            y: label.y + label.height + 4 * show.k
            height: Math.max(1, 2 * show.k)
            width: line.opacity * full * show.filled
            color: show.pending ? "#ff0055" : label.color; opacity: 0.6
        }
    }

    // ── the fireworks ────────────────────────────────────────────────────
    property int busy: 0                // shells in the air
    property real level: live ? 1 : 0   // leaving (the lock opened, the power pulled): they fade
    Behavior on level { NumberAnimation { duration: 400 } }

    ParticleSystem {
        id: sky
        running: show.level > 0
        paused: show.busy === 0 && !linger.running
    }
    // sparks still falling after the last shell burst
    Timer { id: linger; interval: 2600 }

    Item {
        anchors.fill: parent
        opacity: show.level
        visible: opacity > 0

        Repeater {
            model: show.palette
            ImageParticle {
                required property string modelData
                required property int index
                system: sky
                groups: ["c" + index]
                source: "qrc:///particleresources/glowdot.png"
                color: modelData
                colorVariation: 0.12
                alpha: 0.9
            }
        }
        ImageParticle {
            system: sky
            groups: ["trail"]
            source: "qrc:///particleresources/glowdot.png"
            color: "#ffe2b0"; alpha: 0.7
        }
        ImageParticle {
            system: sky
            groups: ["glitter"]
            source: "qrc:///particleresources/star.png"
            color: "#ffffff"; colorVariation: 0.1
            rotationVariation: 180
        }
        // everything falls a little
        Gravity { system: sky; magnitude: 70 * show.k; angle: 90 }

        // one emitter per colour, twice: a ball (speeds spread out) and a ring (one speed)
        Repeater {
            id: balls
            model: show.palette.length
            Emitter {
                required property int index
                system: sky; group: "c" + index
                enabled: false
                lifeSpan: 1700; lifeSpanVariation: 500
                size: 28 * show.k + 8; endSize: 4
                velocity: AngleDirection { angleVariation: 360; magnitude: 250 * show.k; magnitudeVariation: 230 * show.k }
            }
        }
        Repeater {
            id: rings
            model: show.palette.length
            Emitter {
                required property int index
                system: sky; group: "c" + index
                enabled: false
                lifeSpan: 1500; lifeSpanVariation: 200
                size: 26 * show.k + 8; endSize: 4
                velocity: AngleDirection { angleVariation: 360; magnitude: 420 * show.k; magnitudeVariation: 14 * show.k }
            }
        }
        Emitter {
            id: glitter
            system: sky; group: "glitter"
            enabled: false
            lifeSpan: 700; lifeSpanVariation: 400
            size: 22 * show.k + 6; endSize: 0
            velocity: AngleDirection { angleVariation: 360; magnitude: 90 * show.k; magnitudeVariation: 90 * show.k }
        }

        // The shells: a few slots, each a rising spark with its trail, then the burst and its flash.
        Repeater {
            id: shells
            model: 4
            Item {
                id: shell
                property bool flying: false
                property real tx: 0
                property real ty: 0
                property int hue: 0
                property bool ring: false
                function launch(px, py, colour, asRing) {
                    tx = px; ty = py; hue = colour; ring = asRing;
                    flying = true;
                    show.busy++;
                    rise.restart();
                }
                function _burst() {
                    const e = (ring ? rings : balls).itemAt(hue);
                    if (e) e.burst(show.sparks, tx, ty);
                    glitter.burst(Math.round(show.sparks / 4), tx, ty);
                    flash.x = tx; flash.y = ty;
                    flashOut.restart();
                    flying = false;
                    show.busy--;
                    linger.restart();
                }
                Emitter {
                    id: spark
                    system: sky; group: "trail"
                    enabled: shell.flying
                    width: 2; height: 2
                    emitRate: 70
                    lifeSpan: 420; lifeSpanVariation: 160
                    size: 16 * show.k + 5; endSize: 1
                    velocity: AngleDirection { angle: 90; angleVariation: 25; magnitude: 40 * show.k }
                }
                SequentialAnimation {
                    id: rise
                    ParallelAnimation {
                        NumberAnimation { target: spark; property: "x"; from: shell.tx + (shell.tx - show.width / 2) * -0.12; to: shell.tx; duration: 950 }
                        NumberAnimation { target: spark; property: "y"; from: show.height; to: shell.ty; duration: 950; easing.type: Easing.OutQuad }
                    }
                    ScriptAction { script: shell._burst() }
                }
                // the burst lights the sky around it for a moment
                Image {
                    id: flash
                    source: "qrc:///particleresources/glowdot.png"
                    width: 900 * show.k; height: width
                    transform: Translate { x: -flash.width / 2; y: -flash.height / 2 }
                    opacity: 0
                    visible: opacity > 0
                    NumberAnimation { id: flashOut; target: flash; property: "opacity"; from: 0.5; to: 0; duration: 520; easing.type: Easing.OutQuad }
                }
            }
        }
    }

    // One shell somewhere in the upper sky (a burst may cross the line). False when every slot is in the air.
    property int lastHue: -1
    function fire() {
        if (!live || width <= 0) return false;
        for (let i = 0; i < shells.count; i++) {
            const s = shells.itemAt(i);
            if (!s || s.flying) continue;
            let hue = Math.floor(Math.random() * palette.length);
            if (hue === lastHue) hue = (hue + 1) % palette.length;
            lastHue = hue;
            s.launch((0.14 + 0.72 * Math.random()) * width, (0.2 + 0.26 * Math.random()) * height,
                     hue, Math.random() < 0.35);
            return true;
        }
        return false;
    }

    // the volley, then one now and then
    property int toFire: 0
    onLiveChanged: {
        if (live) { later.stop(); toFire = volley; opening.interval = 250; opening.restart(); }
        else { opening.stop(); later.stop(); toFire = 0; }
    }
    Timer {
        id: opening
        onTriggered: {
            show.fire();
            if (--show.toFire > 0) { interval = 330 + Math.random() * 260; restart(); }
            else later.restart();
        }
    }
    Timer {
        id: later
        interval: show.gap * 1000
        onTriggered: {
            show.fire();
            if (Math.random() < 0.3) Qt.callLater(show.fire);       // now and then two at once
            interval = show.gap * 1000 * (0.6 + 0.8 * Math.random());
            restart();
        }
    }
}
