// The lock screen, waiting (lock/three-body.nix: the three-body-standby user service runs
// `lockscreen --standby`, which starts `quickshell -p …/lock-standby.qml`).
//
// The same lock as lock.qml, with the same literals: the PAM service and the fingerprint command
// below are written here and nothing takes authentication settings from the environment.
// LockScreen is compiled with this file but not created: until a request arrives there is no
// session lock, no window, no timer, no PAM conversation and no fingerprint run, and the process
// sleeps in the kernel (no CPU, no wake-ups).
//
// A request is one line on the socket the launcher names in TB_STANDBY_SOCK: a token, a uuid
// (/proc/sys/kernel/random/uuid) and nothing else. The first one creates LockScreen, which locks.
// Every token is answered with the line "THREE-BODY-STANDBY locked <token>" once the compositor
// has confirmed the lock (LockContext `armed`) and as long as no password is being checked and
// nobody has authenticated: that line is what the launcher waits for, so a request is only ever
// answered by a lock that is up after it arrived and is staying up. While a password is checked
// (LockContext `auth` "checking": PAM may say yes any moment) and from the grant on (`granted`: the
// dive and the hand-over still to come, then the release) the lock is on its way out and nothing is
// answered; the launcher then kills this process (the compositor keeps the session locked) and locks
// again. The process exits by itself when the hand-over is done (LockScreen.qml).
// There is no way back: nothing here stops, reloads or unlocks the lock; the only way out is
// LockContext's own, an authenticated PAM or fingerprint success.
//
// No IPC handlers, and no reloading when files change.
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root
    settings.watchFiles: false

    readonly property var lock: lockLoader.item
    property var waiting: []          // tokens not answered yet

    function request(line) {
        const token = line.trim();
        if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(token)) return;
        if (lock && outgoing(lock.context)) return;      // on its way out: not this one
        if (!lockLoader.active) {
            console.log("THREE-BODY-STANDBY requested " + token);
            lockLoader.active = true;
        }
        if (waiting.length < 16) waiting = waiting.concat([token]);
        answer();
    }
    function outgoing(c) { return c.auth === "checking" || c.granted || c.released; }
    function answer() {
        if (!lock || !lock.context.armed || outgoing(lock.context)) return;
        for (const token of waiting) console.log("THREE-BODY-STANDBY locked " + token);
        waiting = [];
    }

    LazyLoader {
        id: lockLoader
        active: false
        LockScreen {
            pamConfig: "hyprlock"           // /etc/pam.d/hyprlock: password only (touchid.nix)
            fingerprint: Fingerprint {
                command: ["/run/current-system/sw/bin/setpriv", "--pdeathsig", "TERM",
                          "/run/current-system/sw/bin/fprintd-verify"]
            }
            power: PowerSource {}
            caps: CapsLock {}
            showScene: Quickshell.env("TB_LOCK_SCENE") !== "0"
            assets: "file://" + (Quickshell.env("TB_ASSETS") || (Quickshell.env("HOME") + "/.local/share/wallpaper-live/three-body"))
            renderScale: parseFloat(Quickshell.env("TB_SCALE") || "0.75")
            fps: parseInt(Quickshell.env("TB_FPS") || "30")
        }
    }
    Connections {
        target: root.lock ? root.lock.context : null
        function onArmedChanged() { root.answer(); }
    }
    // "THREE-BODY-LOCK checking" / "check over" for the launcher (LockAuthLog.qml)
    LockAuthLog { context: root.lock ? root.lock.context : null }

    SocketServer {
        active: Quickshell.env("TB_STANDBY_SOCK") !== ""
        path: Quickshell.env("TB_STANDBY_SOCK")
        handler: Socket {
            parser: SplitParser { onRead: line => root.request(line) }
        }
    }

    Component.onCompleted: {
        // the lock-in lines are loaded by name the moment the lock is up: compile them now (nothing is created)
        Qt.createComponent("LockIntro.qml");
        console.log("THREE-BODY-STANDBY ready");
    }
}
