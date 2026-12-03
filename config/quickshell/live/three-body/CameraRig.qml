// Mouse and trackpad control of the camera, on top of its automatic motion.
//
// The scene's camera has three numbers: yaw (degrees around the vertical axis), tilt
// (degrees it looks down on the orbit plane) and zoom. Left alone they follow the
// automatic motion given in autoYaw / autoTilt / autoZoom (slow circling, rise and sink).
//   drag, two-finger scroll   orbit: across = yaw, up/down = tilt; a drag glides on briefly
//   pinch, mouse wheel        zoom
//   pointer movement          the camera leans a little towards the pointer for as long
//                             as it keeps moving (only while on automatic)
// After idleSeconds without input the tilt and zoom ease back to the automatic values.
// The yaw keeps whatever offset it was given: the circling just carries on from there.
//
// No drawing and no input handling here: CameraInput.qml feeds it, the driver calls
// tick() once per frame and reads yaw / tilt / zoom.
import QtQml

QtObject {
    id: rig

    // the automatic motion
    property real autoYaw: 0
    property real autoTilt: 21
    property real autoZoom: 1.2

    // limits: the camera stays above the orbit plane, from nearly level to almost overhead
    property real minTilt: 6
    property real maxTilt: 75
    property real minZoom: 0.8
    property real maxZoom: 2.0

    // feel
    property real orbitPerWidth: 200    // degrees of yaw for a drag across the whole view
    property real tiltPerHeight: 80     // degrees of tilt for a drag down the whole view
    property real followYaw: 12         // degrees the camera leans towards a moving pointer, sideways
    property real followTilt: 5         // and up/down
    property real followSeconds: 4      // the lean lasts this long after the pointer stops
    property real idleSeconds: 5        // without input for this long: start easing back
    property real returnSeconds: 3      // the ease back takes this long
    property real glide: 0.25           // time constant (seconds) of the drift after a drag is released
    property int yawSign: 1             // flip if dragging right turns the scene the wrong way
    property int tiltSign: 1            // flip if dragging down tilts the wrong way

    // what the scene uses
    readonly property real yaw: autoYaw + yawOff + leanYaw
    readonly property real tilt: clamp(mix(autoTilt, tiltUser, hold) + leanTilt, minTilt, maxTilt)
    readonly property real zoom: clamp(mix(autoZoom, zoomUser, hold), minZoom, maxZoom)
    readonly property bool userActive: hold > 0.01

    // state
    property real yawOff: 0             // the user's turn, kept for good
    property real yawVel: 0             // degrees per second, the glide after a drag
    property real tiltUser: 21          // the user's tilt and zoom, applied by `hold`
    property real tiltVel: 0
    property real zoomUser: 1.2
    property real hold: 0               // 1 = the user's tilt and zoom, 0 = automatic
    property real lean: 0               // 0..1, how much of the pointer lean applies
    property real leanYaw: 0
    property real leanTilt: 0
    property real px: 0                 // pointer, -1..1 from the centre of the view
    property real py: 0
    property real now: 0
    property real lastInput: -1e9
    property real lastPointer: -1e9
    property bool dragging: false

    function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
    function mix(a, b, t) { return a + (b - a) * t; }

    // Any direct input starts here: take over from exactly where the camera is now.
    function grab() {
        if (hold < 1) {
            tiltUser = clamp(mix(autoTilt, tiltUser, hold) + leanTilt, minTilt, maxTilt);
            zoomUser = clamp(mix(autoZoom, zoomUser, hold), minZoom, maxZoom);
            hold = 1;
        } else {
            tiltUser = clamp(tiltUser + leanTilt, minTilt, maxTilt);
        }
        yawOff += leanYaw;
        leanYaw = 0; leanTilt = 0; lean = 0;
        lastInput = now;
    }

    // dx, dy: pixels moved since the last call; w, h: the view's size; dt: seconds since the last call
    function drag(dx, dy, w, h, dt) {
        grab();
        dragging = true;
        const dyaw = yawSign * dx / Math.max(1, w) * orbitPerWidth;
        const dtilt = tiltSign * dy / Math.max(1, h) * tiltPerHeight;
        yawOff += dyaw;
        tiltUser = clamp(tiltUser + dtilt, minTilt, maxTilt);
        if (dt > 0.001) {
            yawVel = mix(yawVel, dyaw / dt, 0.5);
            tiltVel = mix(tiltVel, dtilt / dt, 0.5);
        }
    }
    // still: the pointer had stopped before the button went up, so nothing drifts on
    function release(still) {
        dragging = false; lastInput = now;
        if (still) { yawVel = 0; tiltVel = 0; }
    }

    // two-finger scroll: it stops with the fingers, no glide
    function scroll(dx, dy, w, h) {
        grab();
        yawOff += yawSign * dx / Math.max(1, w) * orbitPerWidth;
        tiltUser = clamp(tiltUser + tiltSign * dy / Math.max(1, h) * tiltPerHeight, minTilt, maxTilt);
        yawVel = 0; tiltVel = 0;
    }

    // factor > 1 zooms in
    function zoomBy(factor) {
        grab();
        zoomUser = clamp(zoomUser * factor, minZoom, maxZoom);
    }

    // nx, ny: -1..1 from the centre of the view
    function pointer(nx, ny) {
        px = clamp(nx, -1, 1); py = clamp(ny, -1, 1);
        lastPointer = now;
    }

    // once per frame; t = seconds on any steady clock
    function tick(dt, t) {
        now = t;
        if (!dragging) {
            if (yawVel !== 0 || tiltVel !== 0) {
                const k = Math.exp(-dt / Math.max(0.01, glide));
                yawOff += yawVel * dt;
                tiltUser = clamp(tiltUser + tiltVel * dt, minTilt, maxTilt);
                yawVel *= k; tiltVel *= k;
                // under half a degree per second the drift is over
                if (Math.abs(yawVel) < 0.5) yawVel = 0;
                if (Math.abs(tiltVel) < 0.5) tiltVel = 0;
            }
            if (hold > 0) {
                const u = clamp((now - lastInput - idleSeconds) / Math.max(0.01, returnSeconds), 0, 1);
                hold = u >= 1 ? 0 : 1 - u * u * (3 - 2 * u);
            }
        }
        const want = hold < 0.05 && !dragging && now - lastPointer < followSeconds ? 1 : 0;
        lean += (want - lean) * (1 - Math.exp(-dt / 0.8));
        if (lean < 0.001 && want === 0) lean = 0;
        const s = 1 - Math.exp(-dt / 0.35);
        leanYaw += (yawSign * px * followYaw * lean - leanYaw) * s;
        leanTilt += (tiltSign * py * followTilt * lean - leanTilt) * s;
    }
}
