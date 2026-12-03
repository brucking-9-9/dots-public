pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// nixos-rebuild progress for the top strip (SwitchHud). The rebuild runs in
// the `nixos-switch` user unit (quickshell-bottom.nix), not under the bar:
// the switch restarts quickshell.service, so the bar only reads the unit's
// files in $XDG_RUNTIME_DIR/nixos-switch and picks up a run in progress
// after its own restart.
//   log      nixos-rebuild output; stays empty until sudo has authenticated
//            (a preview run fills it with the user-side build first)
//   status   exit code, written when the run ends; `cancel` = the preview
//            was turned down (or timed out), which reads as idle
//   phase    build | ready | switch, preview runs only
//   preview  what the built system changes, while phase is ready
// States: idle | running | preview | ok | failed. dismiss() renames log →
// log.last so a finished run doesn't come back on the next bar restart.
Singleton {
    id: root
    readonly property string dir: Quickshell.env("XDG_RUNTIME_DIR") + "/nixos-switch"
    property string logText: ""
    property string statusText: ""
    property string phaseText: ""
    property string previewText: ""

    readonly property string phase: phaseText.trim()
    readonly property string state: {
        const st = statusText.trim();
        if (st === "cancel") return "idle";
        if (st !== "") return logText === "" ? "idle" : (st === "0" ? "ok" : "failed");
        if (phase === "ready") return "preview";
        // phase switch with an empty log = sudo is asking; stay down meanwhile
        return logText !== "" || phase !== "" ? "running" : "idle";
    }
    // the preview file: `@same`, `@size <MiB>`, `@units <n> <names…>`,
    // `@kernel <name>`, then diff-closures lines ("firefox: 158.0 → 159.0, +1.2 MiB";
    // ∅ → ε is an added path, shown as "new")
    readonly property var preview: {
        const p = { same: false, size: null, units: 0, unitNames: [], kernel: "", changes: [] };
        for (const raw of previewText.split("\n")) {
            const l = raw.replace(/\x1b\[[0-9;]*[A-Za-z]/g, "").trim();
            if (l === "") continue;
            const w = l.split(" ");
            if (w[0] === "@same") p.same = true;
            else if (w[0] === "@size") p.size = parseInt(w[1]);
            else if (w[0] === "@units") { p.units = parseInt(w[1]) || 0; p.unitNames = w.slice(2); }
            else if (w[0] === "@kernel") p.kernel = w[1] || "";
            else if (l[0] !== "@") p.changes.push(l.replace("∅ → ε", "new").replace("ε → ∅", "gone"));
        }
        return p;
    }
    // last non-empty lines (the hover view), ANSI codes and store hashes stripped
    readonly property var lines: {
        const out = [];
        const ls = logText.split("\n");
        for (let i = ls.length - 1; i >= 0 && out.length < 10; i--) {
            const l = ls[i].replace(/\x1b\[[0-9;]*[A-Za-z]/g, "").replace(/\/nix\/store\/[a-z0-9]{32}-/g, "").trim();
            if (l !== "") out.unshift(l);
        }
        return out;
    }
    readonly property string line: lines.length ? lines[lines.length - 1] : ""
    // start of the run the HUD's elapsed counter measures: stamped on every
    // entry into "running" (nixos-switch truncates the log before it clears
    // status, so a finished run goes ok/failed → idle → running; an undismissed
    // one must not hand its stamp to the next)
    property real startedAt: 0
    onStateChanged: if (state === "running") startedAt = Date.now()

    // the bar's click: build and show what changes first; direct = the old
    // straight-to-sudo switch
    function start(direct) {
        Niri.spawn(direct ? ["nixos-switch"] : ["nixos-switch", "--preview"]);
    }
    // the HUD's chips, while state is "preview"
    function go() { Quickshell.execDetached(["nixos-switch", "--go"]); }
    function cancel() { Quickshell.execDetached(["nixos-switch", "--cancel"]); }
    function dismiss() {
        Quickshell.execDetached(["sh", "-c", 'cd "$1" && mv -f log log.last && rm -f status phase', "sh", dir]);
        logText = ""; statusText = ""; phaseText = ""; startedAt = 0;
    }
    // one shell: the rename lands before the viewer opens (two detached
    // processes raced); the spawn still goes through niri for the session env
    function openLog() {
        Quickshell.execDetached(["sh", "-c", 'cd "$1" && mv -f log log.last && rm -f status phase; exec niri msg action spawn -- kitty --title "nixos-switch log" less -R +G "$1/log.last"', "sh", dir]);
        logText = ""; statusText = ""; phaseText = ""; startedAt = 0;
    }

    FileView {
        id: logFile
        path: root.dir + "/log"
        printErrors: false
        onLoaded: root.logText = text()
        onLoadFailed: root.logText = ""
    }
    FileView {
        id: statusFile
        path: root.dir + "/status"
        printErrors: false
        onLoaded: root.statusText = text()
        onLoadFailed: root.statusText = ""
    }
    FileView {
        id: phaseFile
        path: root.dir + "/phase"
        printErrors: false
        onLoaded: root.phaseText = text()
        onLoadFailed: root.phaseText = ""
    }
    FileView {   // read only while it matters: written once, before phase turns ready
        id: previewFile
        path: root.dir + "/preview"
        printErrors: false
        onLoaded: root.previewText = text()
        onLoadFailed: root.previewText = ""
    }
    // the files appear only once a run starts, so poll (tmpfs, tiny files):
    // quick while a run is live, slow otherwise
    Timer {
        interval: root.state === "idle" ? 1500 : 400
        running: true
        repeat: true
        onTriggered: {
            logFile.reload(); statusFile.reload(); phaseFile.reload();
            if (root.phase === "ready" && root.previewText === "") previewFile.reload();
            else if (root.phase !== "ready") root.previewText = "";
        }
    }
}
