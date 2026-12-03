// The picture switching on like an old tube: a bright line across the middle of the
// screen, which then opens to the full height with the picture in it, and a slight
// flicker while it settles. It wraps what it shows (Picture.qml puts the scene and the
// HUD inside).
//   lit: false   the content is kept dark until switchOn(). It is drawn all the same, next
//                to invisible, so the scene has warmed up by the time it shows; but only
//                once the window has shown its first frames (warmAfter): a lock surface
//                gets the keyboard with those, and they must not wait for the scene
//   ready        held and drawing (dark), the picture has been drawn and then kept up a steady
//                pace for steadyNeed frames in a row: whatever its first frames cost (shaders
//                compiled, the sky's texture and stars uploaded, the post pass made) is paid, so
//                it can be shown. If that does not come within readyCapMs it counts as ready all
//                the same. Not held, it is ready from the start.
//   switchOn()   plays the switch-on, once
//   settle()     ends it at once: the picture is simply there
// Lit and settled, nothing of this is left in the frame: scale 1, full opacity, the line
// and the wash not drawn, no animation running. Plain QtQuick: no layer, no shader.
import QtQuick

Item {
    id: tube
    default property alias content: screen.data
    property bool lit: true
    readonly property bool running: play.running
    readonly property int warmAfter: 2  // frames of the window before dark content is drawn at all
    property int frames: 0
    readonly property bool warm: frames >= warmAfter
    property int steadyNeed: 6          // frames in a row …
    property int steadyGapMs: 50        // … each at most this long after the one before (no hitch; a busy GPU may run slower)
    property int readyCapMs: 3500
    property bool ready: lit
    property int drawn: 0               // frames swapped since the dark content was first drawn
    property int steady: 0
    property real lastSwap: 0
    Connections {
        target: tube.Window.window
        enabled: !tube.ready
        function onFrameSwapped() {
            if (!tube.warm) { tube.frames++; return; }
            const now = Date.now();
            // the first frame after warm is the one the content was first drawn in: its cost
            // shows as the gap before the next, so the steady run starts after it
            if (++tube.drawn >= 2) tube.steady = now - tube.lastSwap <= tube.steadyGapMs ? tube.steady + 1 : 0;
            tube.lastSwap = now;
            if (tube.steady >= tube.steadyNeed) tube.ready = true;
        }
    }
    Timer { interval: tube.readyCapMs; running: tube.warm && !tube.ready; onTriggered: tube.ready = true }

    // timings, ms
    property int lineMs: 200            // the line runs out to both edges
    property int holdMs: 80             // … and stands
    property int openMs: 480            // it opens to the full height
    property int flickerMs: 360         // the picture settles

    // state: all at rest unless the switch-on is playing
    property real open: 1               // height of the picture, 0..1
    property real level: 1              // its brightness
    property real beam: 0               // the line's length, 0..1 of the width
    property real beamLevel: 0          // … and brightness
    property real wash: 0               // light over the opening picture

    function switchOn() {
        if (lit) return;
        // dark, with the line about to start, before anything of the picture can show
        open = 0.004; level = 0.002; wash = 0.7; beam = 0; beamLevel = 1;
        lit = true;
        play.restart();
    }
    function settle() {
        play.stop();
        lit = true; ready = true;
        open = 1; level = 1; beam = 0; beamLevel = 0; wash = 0;
    }

    Item {
        id: screen
        anchors.fill: parent
        opacity: tube.lit ? tube.level : (tube.warm ? 0.002 : 0)
        transform: Scale { origin.y: tube.height / 2; yScale: tube.open }
        Rectangle {
            z: 1
            anchors.fill: parent
            color: "#97c3ff"            // the HUD's blue, at about half strength (wash starts at 0.7)
            opacity: tube.wash * 0.7
            visible: opacity > 0
        }
    }

    Item {
        id: line
        visible: tube.beamLevel > 0
        opacity: tube.beamLevel
        anchors.centerIn: parent
        width: tube.width * tube.beam
        height: Math.max(2, Math.round(tube.height / 320))
        Rectangle {         // the glow around it
            anchors.centerIn: parent
            width: parent.width; height: parent.height * 14
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0.59, 0.76, 1, 0) }
                GradientStop { position: 0.5; color: Qt.rgba(0.59, 0.76, 1, 0.5) }
                GradientStop { position: 1; color: Qt.rgba(0.59, 0.76, 1, 0) }
            }
        }
        Rectangle { anchors.fill: parent; color: "#f2f8ff" }
    }

    SequentialAnimation {
        id: play
        NumberAnimation { target: tube; property: "beam"; from: 0; to: 1; duration: tube.lineMs; easing.type: Easing.OutCubic }
        PauseAnimation { duration: tube.holdMs }
        ScriptAction { script: tube.level = 1 }
        ParallelAnimation {
            NumberAnimation { target: tube; property: "open"; from: 0.004; to: 1; duration: tube.openMs; easing.type: Easing.OutCubic }
            NumberAnimation { target: tube; property: "beamLevel"; to: 0; duration: tube.openMs * 0.6 }
            NumberAnimation { target: tube; property: "wash"; to: 0; duration: tube.openMs; easing.type: Easing.OutCubic }
        }
        NumberAnimation { target: tube; property: "level"; to: 0.7; duration: tube.flickerMs * 0.10 }
        NumberAnimation { target: tube; property: "level"; to: 1; duration: tube.flickerMs * 0.17 }
        NumberAnimation { target: tube; property: "level"; to: 0.85; duration: tube.flickerMs * 0.12 }
        NumberAnimation { target: tube; property: "level"; to: 1; duration: tube.flickerMs * 0.22 }
        NumberAnimation { target: tube; property: "level"; to: 0.94; duration: tube.flickerMs * 0.11 }
        NumberAnimation { target: tube; property: "level"; to: 1; duration: tube.flickerMs * 0.28 }
        ScriptAction { script: tube.settle() }
    }
}
