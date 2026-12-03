// Three-Body live wallpaper: a native port of Wallpaper Engine workshop item
// 3509243656 ("三体实时演算 | Three-Body problem - SYKM").
//   sim.js   the creator's MAIN script (integrator, restart logic) on a small shim
//   hud.js   the creator's HUD text scripts as pure functions
//   SimDriver.qml  the simulation state and its per-frame step
//   Picture.qml    what Wallpaper Engine drew, rebuilt on Qt Quick 3D: Scene.qml, Hud.qml
//                  over it, and the final pass (post.frag)
//   CameraRig.qml, CameraInput.qml  mouse and trackpad control of the camera, where the
//                  picture gets the pointer (the lock screen)
//   TubeOn.qml, DiveHaze.qml  the lock screen's way in and out of the picture: it switches
//                  on like an old tube, and the camera dives into the planet (SimDriver.qml
//                  dive()). Neither happens here: the wallpaper is simply there.
// This file is the preview runner; the lock screen (lock.qml) shows the same picture.
// Textures and fonts are not in the repo: they are read from
// ~/.local/share/wallpaper-live/three-body (TB_ASSETS overrides).
// The chosen look is the default (SimDriver.qml). Env switches for trying others:
//      TB_LAYER=overlay (testing), TB_SCALE (3D render scale, default 0.75),
//      TB_FPS (default 30), TB_SEED (reproducible start), TB_MENU=0 (HUD menu closed),
//      TB_DEPTH = any of "ribbon dots grid" (depth aids, see Scene.qml; default "grid ribbon",
//      "none" or empty for none),
//      TB_SPATIAL=0 gives the creator's flat view and HUD layout back (no camera tilt,
//      log under the clock, flat centre circle),
//      TB_TILT = degrees the camera looks down on the system (default 21),
//      TB_TILT_SWING = how far it rises and sinks around that (default 11),
//      TB_ZOOM = how much larger than the creator's framing everything is drawn (default 1.2),
//      TB_POST=0 turns the final lens/sensor pass (post.frag) off,
//      TB_TRAILS=all gives the stars trails too (default: only the planet has one),
//      TB_TIME=1 shows the time strip (pause, slower, the speed, faster: TimeStrip.qml), as the lock has it,
//      with the lock's quiet HUD and its hidden buttons (HudMode.qml); TB_HUD_IDLE = seconds before it goes quiet.
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    id: root
    readonly property string assets: "file://" + (Quickshell.env("TB_ASSETS") || (Quickshell.env("HOME") + "/.local/share/wallpaper-live/three-body"))
    readonly property real renderScale: parseFloat(Quickshell.env("TB_SCALE") || "0.75")

    // one simulation for every screen
    SimDriver {
        id: driver
        fps: parseInt(Quickshell.env("TB_FPS") || "30")
        seed: Quickshell.env("TB_SEED") ? parseInt(Quickshell.env("TB_SEED")) : undefined
        menuOpen: Quickshell.env("TB_MENU") !== "0"
        depth: Quickshell.env("TB_DEPTH") === null ? "grid ribbon" : (Quickshell.env("TB_DEPTH") === "none" ? "" : Quickshell.env("TB_DEPTH"))
        spatial: Quickshell.env("TB_SPATIAL") !== "0"
        tiltBase: Quickshell.env("TB_TILT") ? parseFloat(Quickshell.env("TB_TILT")) : (spatial ? 21 : 0)
        tiltSwing: Quickshell.env("TB_TILT_SWING") ? parseFloat(Quickshell.env("TB_TILT_SWING")) : (spatial ? 11 : 0)
        zoom: parseFloat(Quickshell.env("TB_ZOOM") || "1.2")
        trailsAll: Quickshell.env("TB_TRAILS") === "all"
        hudIdle: parseFloat(Quickshell.env("TB_HUD_IDLE") || "0")
    }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; left: true; right: true; bottom: true }
            WlrLayershell.layer: Quickshell.env("TB_LAYER") === "overlay" ? WlrLayer.Overlay : WlrLayer.Background
            WlrLayershell.namespace: "wallpaper-live"
            exclusionMode: ExclusionMode.Ignore
            color: "black"

            Picture {
                anchors.fill: parent
                sim: driver
                assets: root.assets
                renderScale: root.renderScale
                post: Quickshell.env("TB_POST") !== "0"
                timeStrip: Quickshell.env("TB_TIME") === "1"
            }
        }
    }
}
