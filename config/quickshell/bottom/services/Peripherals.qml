pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth

// The Royal Kludge RK-S70 keyboard for the control panel's peripherals rows
// (the G305 mouse needs nothing here: Sys already reads its battery).
//
// The rk-s70-ripple service (home/modules/tools/rk-s70) owns the board. It
// writes two small JSON files and this singleton only reads them:
//   ~/.local/state/rk-s70/state.json        {"mode": ring|beams|mix|cross, "light": react|white|accent|off, "bright": 1-5, "style": solid|touch}
//   $XDG_RUNTIME_DIR/rk-s70/status.json     {"link": wired|bluetooth|2.4G|off, "cable": bool, "service": bool}
// Changes go back through `rk-s70-ripple set light|mode|bright|style <name>`, which rewrites
// the state file; the service picks that up within half a second. The M1/M5
// keys on the board write the same file, so the chips follow them too.
//
// The lighting can only be set over the USB cable (in every mode of the
// board's switch), hence `canLight`. The battery is only reported over
// Bluetooth, by BlueZ.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string stateFile: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/rk-s70/state.json"
    readonly property string statusFile: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/rk-s70/status.json"

    readonly property var lights: ["react", "white", "accent", "off"]
    readonly property var modes: ["ring", "beams", "mix", "cross"]

    property string light: "react"
    property string mode: "ring"
    property int bright: 5            // 1..5, all of the lighting
    readonly property var styles: ["solid", "touch"]
    property string style: "solid"    // solid accent: plain, or pressed keys flash the second accent
    property string link: "off"       // how the keys arrive
    property bool cable: false        // USB cable in: lighting can be set
    property bool service: false      // rk-s70-ripple is running
    readonly property bool present: service && (link !== "off" || cable)
    readonly property bool canLight: service && cable

    // "RK-S70 5.0" by its real name; `name` is the alias the user gave it
    readonly property var btDev: Bluetooth.devices.values.find(d => /RK-?S70/i.test(d.deviceName || "") || /RK-?S70/i.test(d.name || "")) ?? null
    readonly property int battery: btDev && btDev.connected && btDev.batteryAvailable ? Math.round(btDev.battery * 100) : -1

    function setLight(x) {
        if (!canLight || lights.indexOf(x) < 0) return;
        light = x;   // optimistic; the file watch corrects it
        Quickshell.execDetached(["rk-s70-ripple", "set", "light", x]);
    }
    function setMode(x) {
        if (!canLight || modes.indexOf(x) < 0) return;
        mode = x; light = "react";   // picking a wave mode turns the waves on (the CLI does the same)
        Quickshell.execDetached(["rk-s70-ripple", "set", "mode", x]);
    }

    function setStyle(x) {
        if (!canLight || styles.indexOf(x) < 0) return;
        style = x; light = "accent";   // a style belongs to solid accent (the CLI does the same)
        Quickshell.execDetached(["rk-s70-ripple", "set", "style", x]);
    }
    function setBright(n) {
        n = Math.max(1, Math.min(5, Math.round(n)));
        if (!canLight || n === bright) return;
        bright = n;
        Quickshell.execDetached(["rk-s70-ripple", "set", "bright", String(n)]);
    }

    FileView {
        id: stateView
        path: root.stateFile
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const j = JSON.parse(text());
                if (root.lights.indexOf(j.light) >= 0) root.light = j.light;
                if (root.modes.indexOf(j.mode) >= 0) root.mode = j.mode;
                if (j.bright >= 1 && j.bright <= 5) root.bright = Math.round(j.bright);
                if (root.styles.indexOf(j.style) >= 0) root.style = j.style;
            } catch (e) {}
        }
    }
    FileView {
        id: statusView
        path: root.statusFile
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const j = JSON.parse(text());
                root.link = typeof j.link === "string" ? j.link : "off";
                root.cable = j.cable === true;
                root.service = j.service === true;
            } catch (e) {}
        }
        onLoadFailed: { root.service = false; root.cable = false; root.link = "off"; }
    }
    // Both files are replaced by rename and neither has to exist when the bar
    // starts (the status file lives in the runtime dir), which a file watch can
    // miss: re-read every few seconds as well. Two small reads, no process.
    Timer {
        interval: 3000; running: true; repeat: true
        onTriggered: { stateView.reload(); statusView.reload(); }
    }
}
