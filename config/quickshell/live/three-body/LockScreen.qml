// The session lock: one lock surface per screen (LockSurface.qml), the shared state
// (LockContext.qml), the simulation behind a Loader, and the hand-over on the way out.
//
// Imports QtQuick and Quickshell only. The surfaces are black with the prompt logic ready
// before anything of the scene is touched: the simulation (SimDriver.qml) and each
// screen's picture (Picture.qml) are loaded by name once the compositor has confirmed
// the lock, and if any of it is missing or fails the lock carries on as the panel on black.
//
// Handshake for the launcher (lock/three-body.nix): one line "THREE-BODY-LOCK locked" on
// stdout when WlSessionLock.secure turns true, i.e. the compositor says the screen is
// locked. Exit codes: 0 only after an authenticated release; 3 = no confirmation in time,
// 4 = the compositor refused or dropped the lock. Anything non-zero, a crash or a kill
// leaves the session locked (the compositor keeps it) and the launcher starts hyprlock.
import QtQuick
import Quickshell
import Quickshell.Wayland

Scope {
    id: root
    property alias pamConfig: ctx.pamConfig
    property alias pamConfigDirectory: ctx.pamConfigDirectory
    property alias showScene: ctx.showScene
    property alias power: ctx.power
    property alias caps: ctx.caps
    property alias fingerprint: ctx.fingerprint
    property alias assets: ctx.assets
    property real renderScale: 0.75
    property int fps: 30
    property real hudIdle: 0            // seconds before the HUD goes quiet; 0: HudMode.qml's HUD_IDLE
    readonly property alias context: ctx

    LockContext {
        id: ctx
        armed: sessionLock.secure
        onStageChanged: if (stage === "done") Qt.quit()
    }

    WlSessionLock {
        id: sessionLock
        locked: !ctx.released
        property bool reported: false
        onSecureStateChanged: {
            if (secure) {
                if (!reported) { reported = true; console.log("THREE-BODY-LOCK locked"); }
            } else if (!ctx.released) {
                // refused (something else holds the lock) or taken away: not ours to keep up
                console.log("THREE-BODY-LOCK lost");
                Qt.exit(4);
            }
        }

        WlSessionLockSurface {
            id: lockSurface
            color: "black"
            LockSurface {
                anchors.fill: parent
                ctx: root.context
                sim: simLoader.item
                assets: root.assets
                renderScale: root.renderScale
                screenName: lockSurface.screen ? lockSurface.screen.name : ""
            }
        }
    }
    Timer { interval: 10000; running: !sessionLock.reported; onTriggered: { console.log("THREE-BODY-LOCK not confirmed"); Qt.exit(3); } }

    // one simulation for every screen, alive only while the scene is the face of the lock
    Loader {
        id: simLoader
        active: ctx.sceneOk
        source: "SimDriver.qml"
        onStatusChanged: if (status === Loader.Error) ctx.sceneFail("the simulation did not load")
        onLoaded: {
            item.fps = Qt.binding(() => root.fps);
            if (root.hudIdle > 0 && typeof item.hudIdle === "number") item.hudIdle = root.hudIdle;
        }
    }

    // hand-over: the last locked frame (or black) on an overlay layer over the desktop,
    // up before the lock is released, fading out after it
    Variants {
        model: ctx.overlays ? Quickshell.screens : []
        PanelWindow {
            id: overlay
            required property var modelData
            screen: modelData
            anchors { top: true; left: true; right: true; bottom: true }
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "three-body-unlock"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            mask: Region {}
            property int frames: 0
            readonly property var grab: ctx.grabs[modelData.name] || null

            Item {
                id: face
                anchors.fill: parent
                opacity: ctx.released ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: ctx.fadeMs; easing.type: Easing.InOutQuad } }
                Rectangle { anchors.fill: parent; color: "black" }
                Image { anchors.fill: parent; source: overlay.grab ? overlay.grab.url : ""; visible: status === Image.Ready }
            }
            Connections {
                target: face.Window.window
                function onFrameSwapped() { if (++overlay.frames === 2) ctx.overlayUp(); }
            }
        }
    }
}
