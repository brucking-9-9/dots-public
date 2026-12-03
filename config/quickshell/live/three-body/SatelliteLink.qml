// The satellite view's link to the lock's simulation: one per lock, shared by every screen.
// SimDriver.qml makes it on demand (wantSatellite(), when a lock picture asks for it) and calls
// step(dt) at the end of each of its own steps, in the same handler (never on a timer of its own).
// Nothing of the orbit view depends on it: if this file or anything it imports is missing, SimDriver
// simply has no satellite (satLink stays null) and the lock carries on as before.
//
// It sleeps while no screen draws it (after the warm-up, until it is entered): a step then only keeps
// count of the system's restarts, so the orbit view pays nothing for it.
// What it does each step it is awake:
//   * the bodies in the simulation's OWN frame for the satellite camera (SatelliteRig.qml): the driver's
//     sx/sy/sz are turned with the orbit view's yaw (rotY), so they are turned back here
//   * a restart of the system (a body escaped): a fresh satellite orbit, and restarted() after the
//     planet's lore is updated (each screen's LivingWorld then resets: Sim.simTime keeps counting across
//     restarts, only reset() separates two systems)
//   * the planet's lore (World.lore: temperature, hydration, civilization) and its time, for LivingWorld
//   * the rig's tick with the step's wall time; on the way in or out its other end follows the orbit
//     view's camera as it moves on
// The way in and out: enter(), leave(), toggle(), from and to the orbit view's camera pose as it is now.
// dive(ms): the lock's way out from this view (SatelliteRig.sink: straight down into the planet).
// startLink(): the way in when the satellite view is not ready yet (see THE LINK below).
// filesOk: the satellite view's own shader and texture files are there (its QML and JS files fail on their
// own, when they are loaded); a missing one leaves the satellite view out (Picture.qml).
import QtQml
import Quickshell
import Quickshell.Io
import "sim.js" as Sim
import "world.js" as World
import "satellite.js" as Sat

QtObject {
    id: link
    property var driver: null                       // SimDriver
    property real travelSeconds: 2.5
    readonly property SatelliteRig rig: SatelliteRig {
        presence: 0                                 // the lock starts in the orbit view
        radius: link.driver ? link.driver.radii[3] : 0.01
        luminosity: link.driver && link.driver.hudState && link.driver.hudState.cfg
                    ? [link.driver.hudState.cfg.sL1 ?? 1.5, link.driver.hudState.cfg.sL2 ?? 0.5, link.driver.hudState.cfg.sL3 ?? 0.1] : [1.5, 0.5, 0.1]
    }
    // 0 = the orbit view only, 1 = the satellite view only; in between on the way in or out
    readonly property real presence: rig.presence
    // in, or on the way in (Escape and Tab take it back out)
    readonly property bool inside: rig.travel > 0 || (rig.presence > 0 && rig.travel >= 0)
    readonly property bool sinking: rig.sinking
    readonly property real sinkP: rig.sinkP
    property var lore: ({})
    property real worldTime: 0
    property int resets: -1
    property real clock: 0
    signal restarted()
    property bool restartDue: false
    // pictures drawing it to pay its first-use costs (Picture.qml), and the rest of the time while it is on screen
    property int warming: 0
    readonly property bool awake: warming > 0 || linking
                                  || ((rig.presence > 0 || rig.travel !== 0 || rig.sinking) && !(rig.sinking && rig.sinkP >= 1))

    // ── THE LINK: the way in when the satellite view is not ready (the lock-in was cut short by a key or a
    // click, so the picture came on before its satellite view was loaded and warmed, which is never done
    // where it can be seen). Every screen's picture (Picture.qml) veils itself black, loads and warms its
    // satellite view under the veil, and types "> LINK  satellite ......", its caret holding meanwhile.
    // When every screen's view is ready the line ends in OK, the satellite is put in place under the veil
    // (no flight), and once it has drawn at a steady pace the veil lifts on it. Not ready after linkCapMs
    // (wall time), or a view failed: the line ends in LOST and the veil lifts on the orbit view.
    // cancelLink() (Escape, any other key or click, a grant) lifts the veil at once, on the orbit view.
    // Its clock moves at most 50 ms a step: a stall under the veil only pauses the typing. Whatever happens
    // to the steps, linkCapMs + 2.5 s of wall time after it began it is over (the veil gone, nothing linked).
    // linkBusy: the phases that keys and clicks act on (black, or LOST); the veil lifting is not.
    property int views: 0                           // pictures with a satellite view (Picture.qml counts these)
    property int okViews: 0                         // … whose view is loaded and warm
    property int failedViews: 0                     // … whose view failed
    readonly property bool allOk: views > 0 && okViews >= views && failedViews === 0
    property int linkCapMs: 4000
    property string linkPhase: ""                   // "" | veil | load | ok | show | lost | lift
    readonly property bool linking: linkPhase !== ""
    readonly property bool linkBusy: linkPhase === "veil" || linkPhase === "load" || linkPhase === "ok" || linkPhase === "lost"
    readonly property bool veiled: linkPhase === "load" || linkPhase === "ok"     // black: the views may load and warm
    property real veil: 0                           // the veil's opacity, 0..1
    readonly property string linkLine: "> LINK  satellite "
    readonly property int linkDots: 6
    property string linkTyped: ""
    property string linkWord: ""                    // "" | OK | LOST
    property real linkClock: 0
    property real phaseAt: 0
    property real linkWall: 0
    property real liftFrom: 1
    property int steadySteps: 0
    property real lastStepWall: 0
    property Timer _watchdog: Timer {
        interval: 200; repeat: true; running: link.linking
        onTriggered: if (Date.now() - link.linkWall > link.linkCapMs + 2500) link._abandon()
    }
    function _abandon() {
        console.log("three-body: satellite link abandoned in " + linkPhase);
        if (linkPhase === "ok") rig.leave(null);
        veil = 0; linkTyped = ""; linkWord = ""; linkPhase = "";
    }
    function startLink() {
        if (linking || !driver || driver.diving || allOk || failedViews > 0) return false;
        linkClock = 0; phaseAt = 0; linkWall = Date.now(); veil = 0; linkTyped = ""; linkWord = "";
        linkPhase = "veil";
        console.log("three-body: satellite link");
        return true;
    }
    function cancelLink() {
        if (!linking || linkPhase === "show" || linkPhase === "lift") return;
        if (linkPhase === "ok") rig.leave(null);       // (it was put in place under the veil: back out at once)
        _lift();
    }
    function _phase(p) { linkPhase = p; phaseAt = linkClock; }
    function _lift() { liftFrom = veil; _phase("lift"); }
    function _ramp(a, b, x) { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); }
    function _linkStep(dt) {
        linkClock += Math.min(50, Math.max(0, dt * 1000));
        const el = linkClock - phaseAt;
        if (linkPhase === "veil") {
            veil = _ramp(0, 220, el);
            if (el >= 220) _phase("load");
        } else if (linkPhase === "load") {
            veil = 1;
            const nText = linkLine.length, n = el < nText * 10 ? Math.floor(el / 10) + 1 : nText + Math.min(linkDots, Math.floor((el - nText * 10) / 16));
            const t = (linkLine + ".".repeat(linkDots)).substring(0, n);
            if (t !== linkTyped) linkTyped = t;
            if (n < nText + linkDots) return;
            if (allOk) {
                linkWord = "OK"; _phase("ok");
                rig.enter(null);                        // in place at once, under the veil
                steadySteps = 0; lastStepWall = 0;
            } else if (failedViews > 0 || Date.now() - linkWall >= linkCapMs) {
                linkWord = "LOST"; _phase("lost");
                console.log("three-body: satellite link lost (" + (failedViews > 0 ? "a view failed" : "not ready in time") + ")");
            }
        } else if (linkPhase === "ok") {
            // drawn in place, then a steady pace (as TubeOn.qml), on the wall clock (the step's dt is clamped)
            const now = Date.now();
            steadySteps = lastStepWall > 0 && now - lastStepWall <= 100 ? steadySteps + 1 : 0;
            lastStepWall = now;
            if (el >= 250 && steadySteps >= 6) _phase("show");
        } else if (linkPhase === "show") {
            veil = 1 - _ramp(0, 400, el);
            if (el >= 400) { veil = 0; linkPhase = ""; }
        } else if (linkPhase === "lost") {
            if (el >= 700) _lift();
        } else if (linkPhase === "lift") {
            // (black a moment longer: letting go of a view still loading can take a frame)
            veil = liftFrom * (1 - _ramp(0, 350, el - 80));
            if (el >= 430) { veil = 0; linkPhase = ""; }
        }
    }

    // the files that only the satellite view uses and that nothing would report missing (a shader or a
    // texture that is not there only leaves a hole in the picture): each read once, from the shell's dir
    readonly property var needs: ["world.vert", "world.frag", "satsun.frag", "satair.frag", "satair-dim.frag", "habitable-biomes.png"]
    property int filesFound: 0
    property string filesMissing: ""
    readonly property bool filesOk: filesFound >= needs.length && filesMissing === ""
    property Instantiator _files: Instantiator {
        model: link.needs
        delegate: FileView {
            required property string modelData
            path: Quickshell.shellPath(modelData)
            printErrors: false
            onLoaded: link.filesFound++
            onLoadFailed: error => {
                if (link.filesMissing === "") console.log("three-body: no satellite view (" + modelData + " missing)");
                link.filesMissing = modelData;
            }
        }
    }

    // the orbit view's camera as it is now, as enter() / leave() take it (satellite.js orbitViewPose)
    function orbitPose() {
        const d = driver;
        const p = Sat.orbitViewPose(d.rotY, d.viewTilt, d.gjz, d.fov, 1.6);
        return { position: { x: p.x, y: p.y, z: p.z }, rotation: { scalar: p.qw, x: p.qx, y: p.qy, z: p.qz }, hfov: d.fov };
    }
    function enter() {
        if (!driver || driver.diving || rig.sinking || rig.pose === null || linkBusy) return false;
        rig.enter(orbitPose(), travelSeconds);
        return true;
    }
    function leave() {
        if (!driver || driver.diving || rig.sinking || linkBusy) return false;
        rig.leave(orbitPose(), travelSeconds);
        return true;
    }
    function toggle() { return inside ? leave() : enter(); }
    function dive(ms) { return rig.sink(ms); }    // false: it could not (the lock then dives the orbit view)

    function step(dt) {
        const d = driver;
        if (!d || !d.bodies || d.bodies.length < 4) return;
        // the bodies' offsets from the centre of mass, turned back from the orbit view's yaw into the simulation's frame
        const rc = Sim.resetCount();
        if (resets >= 0 && rc !== resets) { rig.reset(); restartDue = true; }
        resets = rc;
        if (linking) _linkStep(dt);
        if (!awake) return;
        const a = (d.rotY || 0) * Math.PI / 180, c = Math.cos(a), s = Math.sin(a), list = [];
        for (let i = 0; i < 4; i++) {
            const b = d.bodies[i];
            list.push({ x: b.sx * c - b.sz * s, y: b.sy, z: b.sx * s + b.sz * c });
        }
        rig.bodies = list;
        if (rig.travel !== 0 && rig.outer) rig.outer = orbitPose();     // the other end keeps up with the orbit view's camera
        clock += dt;
        rig.tick(dt, clock);
        lore = World.lore(d.hudShared, d.hudState ? d.hudState.cfg : null);
        worldTime = Sim.simTime() / 0.45;                               // 0.45 simulated units per second at normal speed
        if (restartDue) { restartDue = false; restarted(); }
    }
}
