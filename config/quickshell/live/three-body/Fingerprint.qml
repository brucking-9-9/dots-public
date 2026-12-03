// Touch ID for the lock screen behind one small interface: start(), stop(), matched(), status.
//
// One verification is one run of `command` (fprintd-verify): it claims the reader, waits
// for a finger, prints "Verify result: verify-match (done)" and exits 0. Only that line
// together with exit code 0 counts as a match; every other outcome is "no" and the run is
// repeated for as long as the lock is up:
//   * finger not recognised (exit 1 some time after "Verify started!"): again after 0.4 s
//   * reader not there (the T2 sensor drops on suspend and returns a few seconds after
//     resume), or a run that ends within 1.5 s for any reason: again after 1, 2, 4, 8,
//     15 s, so a missing reader costs one short process every 15 s at most
//   * the command cannot be run at all (exit 126/127, three times): given up, password only
//   * the machine slept (the wall clock jumped): the run in progress is dropped, since
//     fprintd-verify waits forever on a daemon that went away, and a new one starts 3.5 s later
// The command is an argv array set by the entry file. The production entry runs it under
// `setpriv --pdeathsig TERM`, so the run dies with the locker and whatever locks next
// (hyprlock) finds the reader free.
import QtQuick
import Quickshell.Io

Item {
    id: fp
    visible: false
    property var command: []             // argv of one verification run; [] = no reader, password only
    readonly property bool available: command && command.length > 0 && phase !== "unavailable"
    property string phase: "off"         // off | starting | ready | nomatch | waiting | unavailable
    readonly property string status: phase === "ready" ? "Touch ID ready"
        : phase === "nomatch" ? "Touch ID : no match"
        : phase === "waiting" ? "Touch ID : sensor restarting…"
        : phase === "starting" ? "Touch ID …" : ""
    property int runs: 0                 // verification runs started so far
    signal matched()

    readonly property string matchLine: "Verify result: verify-match (done)"
    readonly property var backoff: [1000, 2000, 4000, 8000, 15000]
    property bool wanted: false
    property int failures: 0             // runs in a row that never got to wait for a finger
    property int gen: 0                  // bumps when a run is dropped: its exit is then ignored
    property int runGen: -1
    property bool sawReady: false
    property bool sawMatch: false
    property bool exitSeen: true
    property real startedAt: 0
    property int exitCode: -1

    function start() {
        if (wanted || !command || command.length === 0 || phase === "unavailable") return;
        wanted = true; failures = 0;
        _run();
    }
    function stop() {
        wanted = false; gen++;
        retry.stop(); settle.stop();
        proc.running = false;
        if (phase !== "unavailable") phase = "off";
    }
    function _run() {
        if (!wanted || proc.running) return;
        sawReady = false; sawMatch = false; exitSeen = false; exitCode = -1;
        runGen = gen; runs++; startedAt = Date.now();
        if (phase !== "nomatch") phase = "starting";
        proc.running = true;
    }
    function _line(line) {
        if (runGen !== gen) return;
        const l = line.trim();
        if (l === "Verify started!") { sawReady = true; if (phase !== "nomatch") phase = "ready"; else hold.restart(); }
        else if (l === matchLine) sawMatch = true;
        else if (l.indexOf("Verify result: verify-no-match") === 0) phase = "nomatch";
    }
    function _exited(code) {
        if (exitSeen) return;
        exitSeen = true;
        if (runGen !== gen || !wanted) return;
        if (code === 0) { exitCode = 0; settle.restart(); return; }     // let the last output lines arrive first
        _failed(code);
    }
    function _judge() {
        if (runGen !== gen || !wanted) return;
        if (exitCode === 0 && sawMatch) { wanted = false; phase = "off"; matched(); }
        else _failed(exitCode);
    }
    function _failed(code) {
        // a run that waited for a finger for a while and then said no: straight back to waiting.
        // Anything quicker than that (no reader, or a run that ends at once) backs off.
        if (sawReady && Date.now() - startedAt >= 1500) {
            failures = 0;
            retry.interval = 400;
        } else {
            failures++;
            if ((code === 126 || code === 127) && failures >= 3) { wanted = false; phase = "unavailable"; return; }
            retry.interval = backoff[Math.min(failures, backoff.length) - 1];
            if (!sawReady) phase = "waiting";
        }
        retry.restart();
    }
    function _resumed() {
        if (!wanted) return;
        gen++; settle.stop();
        proc.running = false;
        failures = 0; phase = "waiting";
        retry.interval = 3500; retry.restart();
    }

    Process {
        id: proc
        command: fp.command
        stdout: SplitParser { onRead: line => fp._line(line) }
        onExited: (exitCode, exitStatus) => fp._exited(exitStatus === 0 ? exitCode : 128)
        // a command that could not be started at all ends without an exit code
        onRunningChanged: if (!running) lost.restart()
    }
    Timer { id: lost; interval: 50; onTriggered: fp._exited(127) }
    Timer { id: settle; interval: 120; onTriggered: fp._judge() }
    Timer { id: retry; onTriggered: fp._run() }
    Timer { id: hold; interval: 1500; onTriggered: if (fp.phase === "nomatch" && fp.sawReady) fp.phase = "ready" }
    Timer {
        property real last: 0
        interval: 5000; repeat: true; running: fp.wanted
        onRunningChanged: last = 0
        onTriggered: {
            const now = Date.now();
            if (last > 0 && now - last > interval + 4000) fp._resumed();
            last = now;
        }
    }
}
