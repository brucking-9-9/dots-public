// The simulation and its per-frame step, once for every screen that shows the picture
// (sim.js is a singleton). Picture.qml draws from this; shell.qml (the preview runner)
// and the lock screen (LockScreen.qml, through a Loader) each make one.
// The defaults are the chosen look: the orbit grid hologram with the planet's trail, the
// tilted moving camera, everything 1.2x larger, a different start every time. shell.qml
// maps the TB_* environment switches onto these properties. The camera (yaw, tilt, zoom)
// can be taken over from outside: see `camera`; `rig` is the mouse and trackpad control.
// dive() is the lock screen's way out: the camera leaves its place and flies at the planet.
import QtQuick
import "sim.js" as Sim
import "props.js" as Props
import "hud.js" as Hud

Item {
    id: sim
    visible: false

    // depth aids, any of "ribbon dots grid" (see Scene.qml); "" = none
    property string depth: "grid ribbon"
    property var seed: undefined       // a number gives a reproducible start
    property bool menuOpen: true       // the HUD menu starts open (a wallpaper rarely gets the click)
    // spatial: the tilted, moving camera and the HUD layout that goes with it (Hud.qml)
    property bool spatial: true
    // The automatic camera moves on two axes: the simulation turns the view around the
    // vertical axis (3 deg/s), and here it rises and sinks around tiltBase, so the orbit
    // plane is seen from steeper and shallower angles in turn.
    property real tiltBase: spatial ? 21 : 0       // degrees the camera looks down on the system
    property real tiltSwing: spatial ? 11 : 0      // how far it rises and sinks around that
    readonly property real tiltPeriod: 40          // seconds for one rise and fall
    // zoom: a narrower lens than the creator's 50 degrees, so the whole scene (bodies,
    // trails, orbit plane) is drawn larger with the same perspective
    property real zoom: 1.2

    // ── camera ───────────────────────────────────────────────────────────
    // The picture is drawn from three numbers, read from `camera` once per step:
    //   yaw    degrees around the vertical axis (what the simulation calls rotY)
    //   tilt   degrees the camera looks down on the system
    //   zoom   how much larger than the creator's framing everything is drawn (the lens)
    // `camera` is any object with those properties. By default it is `auto`, the automatic
    // motion described above. Something else takes over by being assigned (camera = rig, or
    // { yaw, tilt, zoom }); one of the three that is not a finite number stays automatic.
    // `auto` is kept up to date either way, to blend back to. What was drawn is in rotY,
    // viewTilt and viewZoom (fov), which Picture.qml hands to the scene and the HUD.
    //
    // The yaw is this driver's, not the simulation's: the creator's script runs with
    // lenc_mode 2 ("leave the rotation alone") and is handed the yaw before every tick,
    // because in its own modes it overwrites the rotation in the middle of a tick, before it
    // turns the bodies by it. The automatic yaw is the same as its mode 1 with the pointer
    // at rest: `spin` degrees per second of run time.
    readonly property QtObject auto: QtObject {
        id: autoCam
        property real yaw: 0
        property real tilt: sim.tiltBase
        property real zoom: sim.zoom
    }
    property var camera: auto
    // Mouse and trackpad control on top of the automatic motion (CameraRig.qml). It does
    // nothing until it is the camera (camera = rig; Picture.qml does that where the pointer
    // can reach the picture, and feeds it from CameraInput.qml).
    readonly property CameraRig rig: CameraRig {
        autoYaw: autoCam.yaw; autoTilt: autoCam.tilt; autoZoom: autoCam.zoom
    }
    property real spin: 0              // degrees per second the automatic camera circles (the creator's zizhuanY)
    function _cam(key) {
        const c = camera;
        const v = c ? c[key] : undefined;
        return typeof v === "number" && isFinite(v) ? v : auto[key];
    }
    property int fps: 30
    property bool trailsAll: false     // the stars get trails too (default: only the planet has one)
    property bool running: true

    // ── the dive ─────────────────────────────────────────────────────────
    // The one time the scene's camera leaves (0, 0, 6): dive(ms) flies it at the planet,
    // which ends up filling the view. Used by the lock screen after an unlock (Picture.qml);
    // nothing else calls it, and there is no way back: whoever dives is about to go.
    //   * The world stands still for it: no simulation tick, no camera input, the yaw, tilt,
    //     zoom and fly-in distance stay as last drawn. So the planet cannot move or restart
    //     under the camera, and the pose below is a function of diveP alone.
    //   * diveP runs 0..1 on the wall clock, not on counted frames: a slow frame skips
    //     ahead instead of making the dive longer (whoever asked does not wait for it).
    //   * The path is the straight line from where the camera stands to the planet. The
    //     view turns onto it first (diveLook), then the distance shrinks by a factor per unit
    //     of time that grows (diveGo), so the planet grows ever faster; it stops diveStop
    //     planet radii from the centre, where the planet covers any screen shape. A star the
    //     camera comes close to on the way is let go (Scene.qml diveNear).
    //   * A planet the camera cannot sensibly fly at (behind it or far off to the side, as
    //     in the first seconds of the creator's fly-in) is not flown at: diveAimed stays
    //     false, the camera keeps its place and only the light comes (Picture.qml).
    // Scene.qml takes camPos, camYaw, camPitch and camNear; Picture.qml reads diveP,
    // diveDist (how far the camera is from the planet's centre; 0 = not flying at it) and
    // diveSeen (false while a star stands between the camera and the planet).
    property bool diving: false
    property bool diveAimed: false
    property real diveP: 0
    property int diveMs: 1200
    property real diveT0: 0
    readonly property int diveBody: 3                  // the planet
    readonly property real diveStop: 1.3               // final distance from its centre, in its radii
    readonly property real diveMaxTurn: 55             // degrees off the view axis the camera will turn at most
    readonly property vector3d camHome: Qt.vector3d(0, 0, 6)
    property vector3d camPos: camHome
    property real camYaw: 0                            // degrees, as Qt Quick 3D turns a node: Ry(yaw) * Rx(pitch)
    property real camPitch: 0
    property real camNear: 0.01
    property real diveDist: 0
    property bool diveSeen: true
    property bool satDive: false                       // the dive is the satellite view's (see dive())

    // ── the satellite view (the lock's planet view) ──────────────────────
    // Made only when a lock picture asks for it (Picture.qml), behind Qt.createComponent: if anything of it
    // is missing, satLink stays null and nothing here changes. It is stepped at the end of every step below.
    property var satLink: null
    property bool satFailed: false
    function wantSatellite() {
        if (satLink !== null || satFailed) return;
        const c = Qt.createComponent("SatelliteLink.qml");
        if (c.status === Component.Ready) satLink = c.createObject(sim, { driver: sim });
        if (satLink === null) { satFailed = true; console.log("three-body: no satellite view (" + c.errorString().trim() + ")"); }
    }
    function smooth(a, b, x) { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); }
    // the camera turns to the planet gently (smootherstep: no jolt at the start) over the first 40 %, and
    // goes in with an ease-in (log distance: q^2 (2 - q)), so it gathers speed and arrives at full pace
    // (no braking before the planet's light takes over)
    function smoother(a, b, x) { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * t * (t * (t * 6 - 15) + 10); }
    function diveLook(p) { return smoother(0, 0.4, p); }
    function diveGo(p) { const q = Math.min(1, Math.max(0, (p - 0.04) / 0.86)); return q * q * (2 - q); }
    // where the camera would have to look and go: null when there is nothing to fly at
    function _diveLine() {
        const b = bodies.length > diveBody ? bodies[diveBody] : null;
        if (!b || !isFinite(b.x) || !isFinite(b.y) || !isFinite(b.z)) return null;
        const dx = b.x - camHome.x, dy = b.y - camHome.y, dz = b.z - camHome.z;
        const dist = Math.hypot(dx, dy, dz);
        if (!(dist > 4 * radii[diveBody])) return null;
        return { x: b.x, y: b.y, z: b.z, ux: dx / dist, uy: dy / dist, uz: dz / dist, dist: dist };
    }
    function dive(ms) {
        if (diving) return;
        // from the satellite view (SatelliteLink.qml) the dive is its own: straight down from where its camera is.
        // The world stands still as for the orbit view's, and diveP runs the same, but the orbit view's
        // camera stays where it is (its view is not on screen)
        if (satLink) satLink.cancelLink();          // (a grant during its link: the orbit view's dive, the veil lifting)
        // (Picture.qml: more than half its crossfade; and it can sink, else the orbit view dives)
        satDive = satLink !== null && satLink.presence >= 0.06 && satLink.dive(Math.max(1, ms || 1200));
        if (satDive) {
            diveAimed = false;
            diveMs = Math.max(1, ms || 1200); diveT0 = Date.now(); diveP = 0;
            diving = true;
            return;
        }
        const l = _diveLine();
        // the angle between the view axis (0, 0, -1) and the line to the planet
        diveAimed = l !== null && Math.acos(Math.max(-1, Math.min(1, -l.uz))) * 180 / Math.PI <= diveMaxTurn;
        diveMs = Math.max(1, ms || 1200);
        diveT0 = Date.now();
        diveP = 0;
        diving = true;
    }
    function _divePose() {
        const l = diving && diveAimed ? _diveLine() : null;
        if (!l) { camPos = camHome; camYaw = 0; camPitch = 0; camNear = 0.01; diveDist = 0; diveSeen = true; return; }
        const r = radii[diveBody];
        const d = l.dist * Math.pow(diveStop * r / l.dist, diveGo(diveP));
        diveDist = d;
        const s = diveLook(diveP);
        const cx = l.x - l.ux * d, cy = l.y - l.uy * d, cz = l.z - l.uz * d;
        camPos = Qt.vector3d(cx, cy, cz);
        // a star across the line from the camera to the planet's near side hides it
        // (not one the camera is inside of: from in there it is not drawn)
        let seen = true;
        for (let j = 0; j < bodies.length && seen; j++) {
            if (j === diveBody) continue;
            const b = bodies[j];
            if (Math.hypot(b.x - cx, b.y - cy, b.z - cz) < radii[j]) continue;
            const t = Math.max(0, Math.min(d - r, (b.x - cx) * l.ux + (b.y - cy) * l.uy + (b.z - cz) * l.uz));
            seen = Math.hypot(cx + l.ux * t - b.x, cy + l.uy * t - b.y, cz + l.uz * t - b.z) >= radii[j];
        }
        diveSeen = seen;
        camYaw = s * Math.atan2(-l.ux, -l.uz) * 180 / Math.PI;
        camPitch = s * Math.asin(Math.max(-1, Math.min(1, l.uy))) * 180 / Math.PI;
        // the near plane only comes in when the surface does
        camNear = Math.max(0.0006, Math.min(0.01, 0.3 * (d - r)));
    }
    onDivePChanged: _divePose()
    onDivingChanged: _divePose()

    property int frame: 0          // bumps once per tick: bindings re-read the sim through it
    property real runtime: 0       // seconds since start
    property var bodies: []
    property real rotX: 0
    property real rotY: 0
    property real gjz: 50          // intro dolly, 50 -> 0 over 8 s (object 383)
    property var hudState: null
    property var hudOut: ({})
    property var hudShared: ({})
    // the grid draws ground tracks from the trails too
    readonly property bool wantTrails: depth.indexOf("ribbon") >= 0 || depth.indexOf("dots") >= 0 || depth.indexOf("grid") >= 0
    property real viewTilt: tiltBase
    property real viewZoom: zoom
    property var rawBodies: []
    readonly property real fov: 2 * Math.atan(Math.tan(25 * Math.PI / 180) / Math.max(0.05, viewZoom)) * 180 / Math.PI
    // drawn radii, world units: the stars 1.6x the creator's (0.03 / 0.023 / 0.016) so their
    // shading shows; the planet keeps its size (its marker says where it is)
    readonly property var radii: [0.048, 0.037, 0.026, 0.01]
    readonly property var trailFor: trailsAll ? [true, true, true, true] : [false, false, false, true]
    property var trails: []

    // ── time control ─────────────────────────────────────────────────────
    // How fast simulated time runs is sim.js's (setRate and friends: a ladder of powers of two, 1/64 .. 16,
    // and a pause), and sim.js is one for every screen; these two mirror it for bindings (the time strip,
    // TimeStrip.qml, on every screen's picture), read back at every step, so they are right whoever set it.
    // timeAction(name) is the strip's four buttons: "pause" (and on again), "slower", "faster" (one notch),
    // "normal" (1x, and running). Every lock starts at 1x and running: its own SimDriver, whose Sim.init()
    // puts both back. Only simulated time follows the rate: this driver's clock (the camera, the HUD's own
    // animations, the lock-in, the dive) is the wall's at any rate, and during the dive nothing is ticked at all.
    property real rateSetting: 1       // what a pause comes back to
    property bool paused: false
    function _syncRate() {
        const r = Sim.rateSetting(), p = Sim.paused();
        if (r !== rateSetting) rateSetting = r;
        if (p !== paused) paused = p;
    }
    function timeAction(name) {
        if (diving) return false;
        if (name === "faster") Sim.rateStep(1);
        else if (name === "slower") Sim.rateStep(-1);
        else if (name === "normal") Sim.setRate(1);
        else if (name === "pause") Sim.setPaused(!Sim.paused());
        else return false;
        _syncRate();
        return true;
    }

    // ── how much of the HUD shows (full, quiet, hidden; the HUD lock; the buttons' toggle) ──
    // One for every screen this driver feeds (HudMode.qml, on this driver's clock), made when the first picture with
    // the buttons asks for it (Picture.qml hudControls: the lock, the previews), so the wallpaper never has one. By
    // name: a missing or broken file is a HUD that is always full, nothing else.
    property QtObject hudMode: null
    property bool hudModeFailed: false
    property real hudIdle: 0                        // seconds before the HUD goes quiet; 0: HudMode.qml's own (HUD_IDLE)
    onHudIdleChanged: if (hudMode && hudIdle > 0) hudMode.idleSeconds = hudIdle
    function wantHudMode() {
        if (hudMode || hudModeFailed) return hudMode;
        const c = Qt.createComponent("HudMode.qml");
        const m = c.status === Component.Ready ? c.createObject(sim) : null;
        if (!m) { hudModeFailed = true; console.log("three-body: no quiet HUD (HudMode.qml did not load)"); return null; }
        m.clock = Qt.binding(() => sim.runtime);
        if (hudIdle > 0) m.idleSeconds = hudIdle;
        hudMode = m;
        return m;
    }

    // ── the light on the planet over the last minutes (the HUD's LIGHT graph, the rows' DIST / LIGHT toggle) ──
    // One for every screen (LightLog.qml), made on request like hudMode (Picture.qml lightGraph: every picture, the
    // wallpaper too). By name: a missing or broken file is a HUD as before (no graph, no toggle).
    property var lightLog: null
    property bool lightLogFailed: false
    function wantLightLog() {
        if (lightLog || lightLogFailed) return lightLog;
        const c = Qt.createComponent("LightLog.qml");
        const l = c.status === Component.Ready ? c.createObject(sim) : null;
        if (!l) { lightLogFailed = true; console.log("three-body: no light graph (LightLog.qml did not load)"); return null; }
        // (bound, not copied: a picture may ask before this driver's own start, whose Sim.init() makes a new shared)
        l.shared = Qt.binding(() => sim.hudShared);
        l.cfg = Qt.binding(() => sim.hudState ? sim.hudState.cfg : null);
        lightLog = l;
        return l;
    }

    function easeOutQuart(t) { t = Math.min(1, Math.max(0, t)); return 1 - Math.pow(1 - t, 4); }

    // The clock put forward to t seconds (never back), and the world redrawn for it at once.
    // For whoever has its own way of bringing the picture on (the lock screen, Picture.qml)
    // and so has no use for the start of the creator's opening: for its first 3 s the
    // picture is black and the system still behind the camera. Only what is keyed on the
    // run time moves (the fly-in distance, the opening's black, the HUD's delays); the
    // simulation itself is not advanced.
    function skipTo(t) {
        if (diving || !(t > runtime)) return;
        runtime = t;
        step(0);
    }

    Component.onCompleted: {
        const props = Object.assign({}, Props.props);
        if (wantTrails) props.trailen = true;      // off in the creator's defaults
        spin = props.lenR_en ? props.zizhuanY : 0;
        props.lenc_mode = 2;                       // the yaw comes from here (see `camera`)
        Sim.init(props, typeof seed === "number" && !isNaN(seed) ? seed : undefined);
        // the HUD scripts share MAIN's `shared`
        hudState = Hud.newState({
            menuinit: menuOpen,
            // log lines fade out faster down the list than the creator's .30 .24 .16 .10 .07 .04 0
            logAlpha: [0.3, 0.2, 0.1, 0.045, 0.015, 0, 0]
        });
        Hud.init(Sim.getShared(), hudState);
        hudShared = Sim.getShared();
        _syncRate();
        step(0);
    }

    function step(dt) {
        runtime += dt;
        _syncRate();
        if (diving) {                      // the world stands still (see dive()); shader time runs on
            diveP = Math.min(1, (Date.now() - diveT0) / diveMs);
            if (satLink) satLink.step(dt);
            return;
        }
        gjz = 50 * (1 - easeOutQuart(runtime / 8));
        const sh = Sim.getShared();
        sh.gjz = gjz;
        // the automatic camera for this frame, then whoever is in charge of it
        autoCam.yaw = spin * runtime;
        autoCam.tilt = tiltBase + tiltSwing * Math.sin(2 * Math.PI * runtime / tiltPeriod);
        if (camera === rig) rig.tick(dt, runtime);
        const yaw = _cam("yaw");
        viewTilt = _cam("tilt");
        viewZoom = _cam("zoom");
        // the HUD scripts count frames and assume 60 Hz: two logic frames per drawn frame at 30 fps
        const n = Math.max(1, Math.round(dt * 60));
        for (let i = 0; i < n; i++) {
            const engine = { frametime: dt / n, runtime: runtime - dt + (i + 1) * dt / n };
            Hud.stepPre(sh, engine, hudState);
            Sim.setRotation(0, yaw);         // the tick turns the bodies by it
            Sim.tick(dt / n);
            hudOut = Hud.stepPost(sh, engine, hudState);
        }
        // view tilt: Rx(viewTilt) about the centre of mass (0, 0, gjz), after the
        // simulation's own view rotation
        const raw = Sim.getBodies();
        const tl = viewTilt * Math.PI / 180, ct = Math.cos(tl), st = Math.sin(tl);
        // the orbit plane's normal before the view tilt (Scene.qml gridN), for each body's height over it
        const ga = -(sh.rotX || 0) * Math.PI / 180, gb = (sh.rotY || 0) * Math.PI / 180;
        const gnx = Math.sin(ga) * Math.sin(gb), gny = Math.cos(ga), gnz = Math.sin(ga) * Math.cos(gb);
        const rb = [], tb = [];
        for (let i = 0; i < raw.length; i++) {
            const b = raw[i], dz = b.z - gjz;
            rb.push({ x: b.x, y: b.y, z: b.z });
            tb.push({ x: b.x, y: b.y * ct - dz * st, z: gjz + b.y * st + dz * ct, d: b.y * st + dz * ct, h: b.x * gnx + b.y * gny + dz * gnz, sx: b.x, sy: b.y, sz: dz });
        }
        rawBodies = rb;
        bodies = tb;
        if (wantTrails) {
            const tr = Sim.getTrails();      // records are rewritten on every call: tilt them in place
            if (viewTilt !== 0) {
                for (let i = 0; i < tr.length; i++) {
                    const pts = tr[i].points;
                    for (let j = 0; j < pts.length; j++) {
                        const p = pts[j], y = p.y, dz = p.z - gjz;
                        p.y = y * ct - dz * st;
                        p.z = gjz + y * st + dz * ct;
                    }
                }
            }
            trails = tr;
        }
        rotX = sh.rotX || 0;
        rotY = sh.rotY || 0;
        // the light log, on world time (LightLog.qml): before the frame bump, so what reads it on this frame (the rows'
        // shares, the total) has this step's light
        if (lightLog) { try { lightLog.step(); } catch (e) {} }
        frame++;
        if (satLink) satLink.step(dt);     // the satellite camera in the same step (SatelliteLink.qml)
    }

    Timer {
        property real last: 0
        interval: Math.round(1000 / (sim.diving ? Math.max(60, sim.fps) : sim.fps)); repeat: true
        running: sim.running
        onRunningChanged: last = 0
        onTriggered: {
            const now = Date.now();
            const dt = last ? Math.min(0.1, (now - last) / 1000) : interval / 1000;
            last = now;
            sim.step(dt);
        }
    }
}
