// Turns pointer input over the picture into calls on a CameraRig. Lay it over the
// picture (Picture.qml does); it draws nothing.
//   drag (past the usual drag threshold)   orbit
//   two-finger scroll on the trackpad      orbit
//   mouse wheel, trackpad pinch            zoom
//   pointer movement                       the lean towards the pointer
// A plain click or tap never becomes a drag, so whoever owns clicks (the lock screen:
// click = show the password panel) still gets them.
import QtQuick

Item {
    id: input
    property var rig: null             // a CameraRig; null = nothing is moved
    property real lastDrag: 0
    property real hoverX: -1
    property real hoverY: -1
    signal used()                       // a drag, scroll, wheel or pinch moved the camera (the quiet HUD's input)

    HoverHandler {
        onPointChanged: {
            // Qt repeats the hover on every frame while the picture animates, so only a
            // pointer that moved counts; where it first shows up is not a movement either
            const p = point.position;
            if (Math.abs(p.x - input.hoverX) < 0.5 && Math.abs(p.y - input.hoverY) < 0.5) return;
            const first = input.hoverX < 0;
            input.hoverX = p.x; input.hoverY = p.y;
            if (!first && input.rig && input.width > 0 && input.height > 0)
                input.rig.pointer(2 * p.x / input.width - 1, 2 * p.y / input.height - 1);
        }
    }

    DragHandler {
        target: null
        acceptedButtons: Qt.LeftButton
        onActiveChanged: {
            if (active) input.lastDrag = Date.now();
            // let go after holding still: no glide
            else if (input.rig) input.rig.release(Date.now() - input.lastDrag > 90);
        }
        onTranslationChanged: (delta) => {
            if (!input.rig) return;
            const t = Date.now();
            input.rig.drag(delta.x, delta.y, input.width, input.height, (t - input.lastDrag) / 1000);
            input.lastDrag = t;
            input.used();
        }
    }

    // The wheel and the two-finger scroll. A MouseArea that takes no buttons, not a
    // WheelHandler: that listens to one axis only, and a sideways scroll has to orbit.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: (wheel) => {
            if (!input.rig) return;
            input.used();
            // fingers on a trackpad scroll in phases (begin, update, end); a wheel notch has
            // none. Both come with pixel deltas and from the same device, so the phase is
            // the only thing that tells them apart.
            if (wheel.phase !== Qt.NoScrollPhase) {
                const px = wheel.pixelDelta.x !== 0 || wheel.pixelDelta.y !== 0;
                const dx = px ? wheel.pixelDelta.x : wheel.angleDelta.x / 8;
                const dy = px ? wheel.pixelDelta.y : wheel.angleDelta.y / 8;
                if (dx !== 0 || dy !== 0) input.rig.scroll(dx, dy, input.width, input.height);
            } else if (wheel.angleDelta.y !== 0) {
                input.rig.zoomBy(Math.pow(1.1, wheel.angleDelta.y / 120));
            }
        }
    }

    PinchHandler {
        target: null
        onScaleChanged: (delta) => { if (input.rig) { input.rig.zoomBy(delta); input.used(); } }
    }
}
