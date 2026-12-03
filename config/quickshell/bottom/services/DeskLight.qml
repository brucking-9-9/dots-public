pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The lights of the desk that are not on this laptop, for the control panel's
// lighting page: mbp13's screen and the Stream Deck plugged into it. Both go
// through the `desk-light` script (modules/bar/quickshell-bottom.nix), one ssh
// to mbp13 per call. The deck has no level of its own: the kioskdeck plugin on
// mbp13 makes it follow that screen, and `trim` is how many percentage points
// above or below it runs.
//
// Also seeds the laptop keys' level, which Osd only learns once a key or this
// page changes it.
Singleton {
    id: root

    property bool watch: false       // the page is on screen: keep the values fresh
    property bool reach: false       // mbp13 answered the last call
    property bool asked: false       // at least one call has finished
    property int screen13: -1        // percent, -1 unknown
    property int trim: 0             // percentage points
    // what the plugin makes of it while the deck is awake (kiosk-deck-plugin.py: LIGHT_MIN 15)
    readonly property int deck: screen13 < 0 ? -1 : Math.max(5, Math.min(100, Math.round(15 + 0.85 * screen13) + trim))

    function refresh() { call.run(["get"]); }
    function set13(pct) {
        pct = Math.max(1, Math.min(100, Math.round(pct)));
        screen13 = pct;   // optimistic; the answer corrects it
        call.run(["13", String(pct)]);
    }
    function setTrim(n) {
        n = Math.max(-60, Math.min(60, Math.round(n)));
        trim = n;
        call.run(["trim", String(n)]);
    }

    // one ssh at a time; of the calls that arrive meanwhile only the last is kept
    Process {
        id: call
        property var pending: null
        function run(args) {
            if (running) { if (args[0] !== "get" || pending === null) pending = args; return; }
            command = ["desk-light"].concat(args);
            running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split(/\s+/).map(Number);
                if (f.length === 2 && !isNaN(f[0]) && !isNaN(f[1]) && call.pending === null) { root.screen13 = f[0]; root.trim = f[1]; }
            }
        }
        onExited: code => {
            root.reach = code === 0;
            root.asked = true;
            if (code !== 0) root.screen13 = -1;
            if (pending) { const p = pending; pending = null; run(p); }
        }
    }
    onWatchChanged: if (watch) { refresh(); kbdSeed.running = true; }
    Timer { interval: 10000; running: root.watch; repeat: true; onTriggered: root.refresh() }

    Process {
        id: kbdSeed
        command: ["bash", "-c", "d='/sys/class/leds/apple::kbd_backlight'; read -r b < \"$d/brightness\"; read -r m < \"$d/max_brightness\"; echo $((b * 1000 / m))"]
        stdout: StdioCollector { onStreamFinished: { const v = Number(text.trim()); if (!isNaN(v)) Osd.kbdLevel = v / 1000; } }
    }
}
