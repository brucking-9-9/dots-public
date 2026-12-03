// How much of the HUD shows, one state for every screen of a lock (SimDriver.qml hudMode: one per
// simulation, so a new lock starts afresh: full, the HUD lock off, not hidden, the buttons away).
//
//   full     everything, as always
//   quiet    after idleSeconds (hudIdle, the HUD_IDLE) without input the HUD fades (1.5 s) to the clock's time and the
//            years line (and PAUSED, while time stands still: keepLevel, TimeStrip.qml); the brackets on the bodies
//            stay, faint. Any input brings it all back at once (0.25 s).
//   hidden   the HUD hide button: none of it, the scene alone, until the button is pressed again
// The HUD lock (lockOn) keeps it from going quiet. The buttons themselves (Picture.qml, TimeStrip.qml) are
// not the HUD: they come and go by their own rules and stay reachable while the HUD is hidden.
//
// Everything here runs on `clock` (the driver's own clock, seconds, stepped with every frame): no timer and
// no animation of its own, so an idle or paused lock draws no more than it did.
import QtQml

QtObject {
    id: mode
    readonly property real hudIdle: 20              // HUD_IDLE: seconds without input before the HUD goes quiet
    property real idleSeconds: hudIdle
    property real clock: 0                          // seconds (SimDriver.qml runtime)
    readonly property real inSeconds: 0.25          // quiet -> full
    readonly property real outSeconds: 1.5          // full -> quiet
    readonly property real hideSeconds: 0.25        // hidden <-> shown
    readonly property real faint: 0.3               // the brackets' level when quiet

    property bool lockOn: false                     // the HUD lock: never quiet
    property bool hidden: false                     // the HUD hide button
    property real lastInput: 0
    property real fromQuiet: 0                      // how quiet it was when the last input came (the fade back starts there)
    property real hiddenAt: -1e9

    function smooth(t) { t = Math.min(1, Math.max(0, t)); return t * t * (3 - 2 * t); }
    // 0 full .. 1 quiet
    readonly property real quiet: {
        const since = clock - lastInput;
        if (since < idleSeconds) return fromQuiet * (1 - smooth(since / inSeconds));
        return lockOn ? 0 : smooth((since - idleSeconds) / outSeconds);
    }
    readonly property real hideP: hidden ? smooth((clock - hiddenAt) / hideSeconds) : 1 - smooth((clock - hiddenAt) / hideSeconds)
    // what the HUD multiplies its parts by: everything but the time and the years; the time and the years; the brackets
    readonly property real restLevel: (1 - quiet) * (1 - hideP)
    readonly property real keepLevel: 1 - hideP
    readonly property real bracketLevel: (1 - (1 - faint) * quiet) * (1 - hideP)
    readonly property string state: hidden ? "hidden" : (quiet >= 0.99 ? "quiet" : "full")

    // any input on any screen: a pointer move, a click, a scroll, a drag, a key
    function input() { fromQuiet = quiet; lastInput = clock; }
    // the picture is on: the idle time counts from here (not from the driver's start, hidden behind the lock-in)
    function wake() { if (lastInput < clock) { fromQuiet = 0; lastInput = clock; } }
    function toggleLock() { input(); lockOn = !lockOn; return true; }
    function toggleHidden() {
        input();
        // (turned round half way: from where the fade is)
        const p = hideP;
        hidden = !hidden;
        hiddenAt = clock - hideSeconds * (hidden ? p : 1 - p) * 0.999;
        return true;
    }

    // ── the buttons' toggle (a click on the clock or the years, a right click / two-finger tap) ──
    // On until toggled off, or until the pointer has been away from the buttons (out of the bottom band on every
    // screen: bandScreens, nearAt) for awaySeconds.
    readonly property real awaySeconds: 8
    property bool buttonsOn: false
    property real toggledAt: -1e9
    property real nearAt: -1e9                      // the last time a pointer was in a screen's bottom band
    property int bandScreens: 0                     // screens whose pointer is in their band now
    function near() { nearAt = clock; }
    function setButtons(on) { input(); buttonsOn = on; if (on) toggledAt = clock; }
    onClockChanged: if (buttonsOn && bandScreens <= 0 && clock - Math.max(toggledAt, nearAt) > awaySeconds) buttonsOn = false
}
