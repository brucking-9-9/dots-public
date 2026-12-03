// The lock screen, as installed (lock/three-body.nix runs `quickshell -p …/lock.qml`).
// Nothing in this file or below it takes authentication settings from the environment:
// the PAM service and the fingerprint command are the literals here. TB_ASSETS, TB_SCALE,
// TB_FPS and TB_LOCK_SCENE=0 (panel on black, no scene) only change what is drawn.
// No IPC handlers, and no reloading when files change.
import QtQuick
import Quickshell

ShellRoot {
    settings.watchFiles: false

    LockScreen {
        id: lockScreen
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
    // "THREE-BODY-LOCK checking" / "check over" for the launcher (LockAuthLog.qml)
    LockAuthLog { context: lockScreen.context }
}
