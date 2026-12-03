// A look at the lock screen that locks nothing: the same state, surface and picture as
// lock.qml, in an ordinary window instead of a session lock. The prompt is the real one
// (PAM service hyprlock, the fingerprint reader), so a password or a finger can be tried;
// a success plays the way out and closes the window. Close it like any other window.
// Both animations play as on the lock: the typed lines and the picture switching on when
// the window opens, the dive into the planet after a success (the window then fades to
// black instead of to the desktop, there being no lock to hand over).
//   QML_IMPORT_PATH=<qtquick3d qml dir> quickshell -p …/three-body/lock-preview.qml
//   (installed as `three-body-lock-preview` by lock/three-body.nix)
// TB_LOCK_SCENE=0 shows the panel on black, as on battery; TB_HUD_IDLE = seconds before the HUD goes quiet.
import QtQuick
import Quickshell

ShellRoot {
    id: root
    settings.watchFiles: false
    readonly property string assets: "file://" + (Quickshell.env("TB_ASSETS") || (Quickshell.env("HOME") + "/.local/share/wallpaper-live/three-body"))

    LockContext {
        id: core
        pamConfig: "hyprlock"
        fingerprint: Fingerprint {
            command: ["/run/current-system/sw/bin/setpriv", "--pdeathsig", "TERM",
                      "/run/current-system/sw/bin/fprintd-verify"]
        }
        power: PowerSource {}
        caps: CapsLock {}
        showScene: Quickshell.env("TB_LOCK_SCENE") !== "0"
        assets: root.assets
        armed: true                     // there is no lock to wait for
        onStageChanged: {
            if (stage === "handoff") skipHandoff();
            else if (stage === "done") Qt.quit();
        }
    }
    Loader {
        id: simLoader
        active: core.sceneOk
        source: "SimDriver.qml"
        onStatusChanged: if (status === Loader.Error) core.sceneFail("the simulation did not load")
        // TB_HUD_IDLE: seconds before the HUD goes quiet (HudMode.qml)
        onLoaded: { const s = parseFloat(Quickshell.env("TB_HUD_IDLE") || "0"); if (s > 0 && typeof item.hudIdle === "number") item.hudIdle = s; }
    }
    FloatingWindow {
        title: "three-body lock (preview, nothing is locked)"
        implicitWidth: 1280; implicitHeight: 800
        color: "black"
        onClosed: Qt.quit()

        LockSurface {
            anchors.fill: parent
            ctx: core
            sim: simLoader.item
            assets: root.assets
            opacity: core.released ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: core.fadeMs } }
        }
        Text {
            anchors { left: parent.left; bottom: parent.bottom; margins: 12 }
            text: "preview: nothing is locked"
            color: "#97c3ff"; opacity: 0.5
            font.pixelSize: 14
        }
    }
}
