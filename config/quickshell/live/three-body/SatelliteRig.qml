// The planet view's camera: a satellite in low orbit (satellite.js), steered with the same mouse
// and trackpad gestures as the orbit view's CameraRig.qml.
//
// Left alone it circles the planet once a minute of wall time, low over the ground, looking ahead
// along its track with the horizon arc high in the frame; the day side, the terminator with suns
// rising and setting at the limb, and the night side pass in turn.
//   drag, two-finger scroll   across: turn the heading (the ground track bends); up/down: tilt the
//                             look, from the horizon high in the frame (the default) to steeply down (d)
//   pinch, mouse wheel        climb (out to the whole planet in view) and descend again
// After input it carries on from where it was left (position and heading stay as they are); after
// idleSeconds without input the tilt and the height ease back to their defaults.
//
// ONE STATE, ANY NUMBER OF SCREENS. This object is the shared state: the orbit, the input, the
// pose (position and orientation). The satellite's lens is VERTICAL, so it frames the same on
// screens of any shape; the lens itself is per screen: fovFor(aspect) (only differs on the way in
// or out, where it turns into the orbit view's horizontal lens), and each screen passes its own
// aspect to project() / outline() (SatelliteMarkers.qml does). Input from any screen goes to the
// same rig (CameraInput.qml hands it the screen's own width and height).
//
// No drawing and no input handling here. Whoever steps the simulation sets `bodies` and `radius`
// and calls tick(dt, t) once per drawn frame with WALL time, in the same frame as the simulation's
// step (two different moments make two redraws), then reads px..pz, qw..qz (or `pose`) and
// fovFor(its aspect) for the camera. Positions are in the simulation's frame (see satellite.js);
// SatelliteView.qml draws them centred on the planet.
import QtQml
import "satellite.js" as Sat

QtObject {
    id: rig

    // ── what it is given ─────────────────────────────────────────────────
    property var bodies: []                         // four {x, y, z}: the suns 0..2, the planet 3 (simulation frame)
    property real radius: 0.01                      // the planet's drawn radius, scene units
    property var luminosity: [1.5, 0.5, 0.1]        // the suns' (HUD config sL1..sL3): for the brightness-weighted light direction
    property real vfov: Sat.VFOV                    // degrees, vertical

    // ── the orbit ────────────────────────────────────────────────────────
    property real period: 60                        // seconds of wall time per orbit
    property real precessPeriod: 420                // seconds for the orbit plane to turn once about the scene's up
    property real inclination: 55                   // degrees, of the first orbit to the scene's horizontal
    property real altDefault: Sat.ALT_LOW           // planet radii
    property real altMax: Sat.ALT_DISC              // the whole-disc view (e)

    // ── feel (names and meanings as in CameraRig.qml) ────────────────────
    property real orbitPerWidth: 120                // degrees of heading for a drag across the whole view
    property real tiltPerHeight: 50                 // degrees of tilt for a drag down the whole view
    property real idleSeconds: 5                    // without input for this long: start easing back
    property real idleSkySeconds: 15                // ... this long while the held look is above the horizon (searching the sky)
    property real returnSeconds: 4                  // the ease back of tilt and height takes this long
    property real glide: 0.25                       // time constant (seconds) of the drift after a drag is released
    property int yawSign: 1                         // flip if dragging right turns the wrong way
    property int tiltSign: 1                        // flip if dragging down tilts the wrong way

    // ── what the scene uses ──────────────────────────────────────────────
    property real px: 0
    property real py: 0
    property real pz: 0
    property real qw: 1
    property real qx: 0
    property real qy: 0
    property real qz: 0
    property real lensMix: 1                        // 1 = the satellite's lens, 0 = the lens of the pose given to enter() / leave()
    property var pose: null                         // satellite.js pose (a new object every tick); null before the first
    property real alt: altDefault                   // planet radii, now
    property real pitch: 0                          // radians below the local horizontal, now
    readonly property bool userActive: hold > 0.01
    // 0 = at the pose given to enter() / leave(), 1 = the satellite's own
    property real presence: 1
    readonly property bool present: presence >= 1
    property real enterSeconds: 2.5
    signal arrived()
    signal left()
    // THE SINK (the lock's way out from this view, sink(ms)): straight down from where the satellite is,
    // turning to look at the ground below it and descending towards it; the orbit stands still meanwhile.
    // sinkP runs 0..1 on the wall clock (nobody waits for it). The near plane follows the ground in
    // (nearScale, planet radii: SatelliteView.qml takes it), so the surface is never cut open.
    property bool sinking: false
    property real sinkP: 0
    property real nearScale: Sat.NEAR
    property var sinkFrom: null                     // { U, F, alt, pitch } where it started
    property real sinkT0: 0
    property real sinkMs: 1200
    property real sinkAlt: 0.012                    // planet radii above the ground at the end

    // ── TRACKING A SUN: THE LOCK ─────────────────────────────────────────
    // track(i) (0..2: α, β, γ; -1: off), toggleTrack(i). Tracking is a hard lock (satellite.js "the lock"):
    // once on the sun (`locked`) the sun's centre is at its slot, the middle column 30 % down, on every
    // frame. The look is worked out from this tick's bodies and camera position, never chased: no lag, no
    // easing, no speed limit, whatever the suns do. The orbit carries on all along.
    //   acquiring    track() (also from another sun) swings onto the sun in trackAcquire seconds, from the
    //                orientation the camera has at that moment; then rigid
    //   releasing    track(-1) eases from the orientation at that moment back to the satellite's own look
    //                (trackSeconds, or longer for a long turn): it looks ahead along its track again
    //   a drag       frees the look (see `freed`); idleSeconds after the last input the lock swings back on
    //   behind the planet   the limb at the sun's bearing is at the slot. For the last trackHiddenRigid
    //                degrees under the horizon the bearing is rigid, so the sun rises in its slot; deeper,
    //                where nothing in the picture is locked, it follows at trackTurnHidden degrees a second
    //                at most (0: rigid there too; the limb then spins as the sun passes underneath)
    //   the horizon  level, rigidly, while the sun is less than trackRollFrom degrees up (wherever the limb can
    //                be in frame); with the sun higher (level is undefined at the zenith) the turn ABOUT THE SUN
    //                that levels it is limited to trackRoll degrees a second (0: rigid; the sky then spins
    //                round the sun as it passes overhead). Neither limit moves the sun.
    //   the lens     widens for a sun on a close pass, eased; the slot's angle is taken from the lens in use
    // It stops by itself when the simulation restarts (reset()), when the sun is gone (TRACK_GONE away, or not
    // a number), on a fresh enter() and on sink(). One rig, any number of screens: the lens is vertical, so the
    // sun sits at the same height, in the middle, on all of them.
    property var sunRadii: [0.048, 0.037, 0.026]    // the suns' drawn radii (for the close-pass lens)
    property int tracking: -1
    property real trackMix: 0                       // acquiring: 0 -> 1 (on the sun); releasing: 1 -> 0 (the satellite's own look)
    readonly property bool locked: tracking >= 0 && trackMix >= 1 && !freed
    // a drag while tracking FREES the look: from where the camera looks, level, in the satellite's own frame (it no
    // longer follows the sun), any direction (lookYaw from the heading, lookPitch below the horizontal); idleSeconds
    // after the last input the lock swings back on (trackAcquire)
    property bool freed: false
    property real freeMix: 1
    // POSTPONING THE RETURN: every drag, scroll or zoom starts the wait again (lastInput); freeLeft is how much of it is
    // left (1 -> 0, for the FREE chip's ring: FreeChip.qml). holdFree() keeps the look free for as long as it is held
    // (freeHeld: no return at all) until holdFree() again or a click on a sun (toggleTrack: the held sun's own click
    // swings the lock back onto it; another sun's tracks that one). Anything that ends the tracking ends the hold.
    property bool freeHeld: false
    readonly property real freeLeft: !freed ? 0 : (freeHeld || dragging) ? 1 : clamp(1 - (now - lastInput) / Math.max(0.01, idleSeconds), 0, 1)
    function holdFree(on) {
        if (!freed || tracking < 0) { freeHeld = false; return false; }
        freeHeld = on === undefined ? !freeHeld : !!on;
        lastInput = now;                            // (let go: the whole wait from here)
        return true;
    }
    // the lock swings back on, from where the freed look is
    function relock() {
        freed = false; freeHeld = false; trackMix = 0; trackUp = null; trackH = null;
        fromQ = pose ? { w: pose.qw, x: pose.qx, y: pose.qy, z: pose.qz } : null; fromLens = lens;
    }
    property real trackAcquire: 0.3                 // seconds to swing onto the sun
    property real trackSeconds: 1.2                 // releasing takes at least this long ...
    property real trackRate: 80                     // ... and longer for a long turn: at most about this many degrees a second
    property real trackRamp: trackSeconds           // this release's length
    property real trackTurnHidden: 90               // (see above)
    property real trackHiddenRigid: 10
    property real trackRoll: 45
    property real trackRollFrom: 45
    property real lens: vfov                        // the satellite's VERTICAL lens now (wider on a close pass)
    property int trackLast: -1                      // the sun last tracked
    property var trackUp: null                      // the locked look last tick: its up (for the turn about the sun) ...
    property var trackH: null                       // ... and its bearing (for the sun behind the planet)
    property var fromQ: null                        // the orientation and lens the acquisition or the release started from
    property real fromLens: vfov
    property real trackFovNow: vfov                 // the lens the tracked sun has (eased; < 0: not set yet)
    property real lookYaw: 0                        // a drag while tracking: radians
    property real lookPitch: 0
    signal trackStopped(int index)                  // stopped by itself (restart, sun gone)

    // ── state ────────────────────────────────────────────────────────────
    property var orbit: null                        // { U, F } (satellite.js), made at the first tick
    property real altLogUser: 0                     // the user's height, log(alt / altDefault), applied by `hold`
    property real pitchUser: 0                      // the user's tilt offset from the default pitch, radians
    property real hold: 0                           // 1 = the user's tilt and height, easing to 0 = the defaults
    property real yawVel: 0                         // degrees per second, the drift after a drag
    property real tiltVel: 0
    property real now: 0
    property real lastInput: -1e9
    property bool dragging: false
    property var outer: null                        // the other end of enter() / leave(): { position, rotation, hfov | fov }
    property real travel: 0                         // +1 coming in, -1 going out, 0 at rest
    property real travelSeconds: 2.5

    function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
    // the brightness-weighted direction of the suns from the planet (unit) or null
    function light() {
        const b = bodies;
        if (!b || b.length < 4) return null;
        const P = b[3];
        let x = 0, y = 0, z = 0;
        for (let i = 0; i < 3; i++) {
            const dx = b[i].x - P.x, dy = b[i].y - P.y, dz = b[i].z - P.z, d2 = Math.max(dx * dx + dy * dy + dz * dz, 1e-4), d = Math.sqrt(d2);
            const w = (luminosity[i] || 0) / d2;
            x += dx / d * w; y += dy / d * w; z += dz / d * w;
        }
        const l = Math.sqrt(x * x + y * y + z * z);
        return l > 1e-12 ? { x: x / l, y: y / l, z: z / l } : null;
    }
    function planet() { return bodies && bodies.length > 3 ? bodies[3] : { x: 0, y: 0, z: 0 }; }

    // ── input (CameraInput.qml calls these) ──────────────────────────────
    // the idle time now: longer while the look the user holds has its centre above the horizon (taken from the
    // held look, not the easing one: the ease back cannot change its own start)
    function idleNow() {
        const a = altDefault * Math.exp(altLogUser), p = Sat.defaultPitch(a, vfov) + pitchUser;
        return idleSeconds + (idleSkySeconds - idleSeconds) * Sat.smooth((Sat.dip(a) - p) / (10 * Sat.DEG));
    }
    // a drag while tracking: the look is freed from the sun, starting from where the camera looks now
    function freeLook() {
        if (!pose || !orbit) return;
        const lk = Sat.lookOf(pose.f, pose.u, orbit.U, orbit.F);
        lookYaw = lk.yaw; lookPitch = lk.pitch;
        // what the camera has that a level look in that direction has not (a turn about the view axis, after a sun
        // went overhead): kept at first and let go over trackAcquire, so the drag itself is followed at once
        const lv = Sat.frameAt(orbit.U, Sat.norm(Sat.turn(orbit.F, orbit.U, lookYaw)), alt, lookPitch, planet(), radius, lens);
        fromQ = Sat.qmul({ w: pose.qw, x: pose.qx, y: pose.qy, z: pose.qz }, { w: lv.qw, x: -lv.qx, y: -lv.qy, z: -lv.qz });
        fromLens = lens; freeMix = 0;
        freed = true;
    }
    function grab() {
        if (hold < 1) {             // take over from exactly where the camera is
            altLogUser = Math.log(alt / altDefault);
            pitchUser = pitch - Sat.defaultPitch(alt, vfov);
            hold = 1;
        }
        lastInput = now;
    }
    function applyTilt(d) {
        const r = Sat.pitchRange(alt, vfov), p = clamp(Sat.defaultPitch(alt, vfov) + pitchUser + d, r.lo, r.hi);
        pitchUser = p - Sat.defaultPitch(alt, vfov);
    }
    // dx, dy: pixels moved since the last call; w, h: that screen's size; dt: seconds since the last call
    function drag(dx, dy, w, h, dt) {
        grab();
        dragging = true;
        const dyaw = yawSign * dx / Math.max(1, w) * orbitPerWidth;
        const dtilt = tiltSign * dy / Math.max(1, h) * tiltPerHeight;
        if (tracking >= 0) {        // tracking: the look is freed for a while (any direction), the orbit stays as it is
            if (!freed) freeLook();
            lookYaw += dyaw * Sat.DEG;
            lookPitch = clamp(lookPitch - dtilt * Sat.DEG, -90 * Sat.DEG, 90 * Sat.DEG);
            yawVel = 0; tiltVel = 0;
            return;
        }
        if (orbit) Sat.steer(orbit, -dyaw * Sat.DEG);       // dragging right pulls the view right: the heading turns left
        applyTilt(-dtilt * Sat.DEG);                         // dragging down pulls the ground down: the look tilts up
        if (dt > 0.001) {
            yawVel = yawVel + (dyaw / dt - yawVel) * 0.5;
            tiltVel = tiltVel + (dtilt / dt - tiltVel) * 0.5;
        }
    }
    function release(still) {
        dragging = false; lastInput = now;
        if (still) { yawVel = 0; tiltVel = 0; }
    }
    function scroll(dx, dy, w, h) {
        grab();
        if (tracking >= 0) {
            if (!freed) freeLook();
            lookYaw += yawSign * dx / Math.max(1, w) * orbitPerWidth * Sat.DEG;
            lookPitch = clamp(lookPitch - tiltSign * dy / Math.max(1, h) * tiltPerHeight * Sat.DEG, -90 * Sat.DEG, 90 * Sat.DEG);
            return;
        }
        if (orbit) Sat.steer(orbit, -yawSign * dx / Math.max(1, w) * orbitPerWidth * Sat.DEG);
        applyTilt(-tiltSign * dy / Math.max(1, h) * tiltPerHeight * Sat.DEG);
        yawVel = 0; tiltVel = 0;
    }
    // factor > 1 zooms in: the satellite descends
    function zoomBy(factor) {
        grab();
        const lo = 0, hi = Math.log(altMax / altDefault);
        altLogUser = clamp(altLogUser - Math.log(Math.max(1e-3, factor)) * 1.6, lo, hi);
        applyTilt(0);
    }
    function pointer(nx, ny) {}                     // (the orbit view's lean; the satellite has none)

    // ── coming and going ─────────────────────────────────────────────────
    // from / to: { position: {x, y, z}, rotation: {scalar | w, x, y, z}, hfov | fov } in the simulation's
    // frame: hfov a HORIZONTAL lens (the orbit view's: each screen gets its own vertical one), or fov a
    // vertical one (satellite.js orbitViewPose() turns the orbit view's camera into one). Enter: from
    // that pose to the whole disc (the first 40 %), then down into low orbit; leave: the reverse.
    // Without a pose the change is immediate. `outer` may be assigned again while under way.
    // Called while under way, they turn round where the camera is (presence carries on from where it
    // is, the user's tilt and height are kept); called again in the same direction they carry on. Only at
    // rest does enter() start afresh from `from` (presence 0, the user's tilt and height cleared): call it
    // when coming from the orbit view. leave() when already gone does nothing. arrived() and left() fire
    // once per arrival / departure.
    function enter(from, seconds) {
        outer = from || null;
        travelSeconds = Math.max(0.01, seconds || enterSeconds);
        if (!outer) {
            const was = travel !== 0 || presence < 1;
            presence = 1; travel = 0;
            if (was) arrived();
            return;
        }
        if (travel > 0) return;                     // already coming in
        if (travel < 0) { travel = 1; return; }     // going out: turn round
        hold = 0; yawVel = 0; tiltVel = 0; altLogUser = 0; pitchUser = 0;
        stopTracking(false);                        // (a fresh entry looks ahead, as always)
        presence = 0; travel = 1;
    }
    function leave(to, seconds) {
        if (to) outer = to;
        travelSeconds = Math.max(0.01, seconds || enterSeconds);
        if (travel === 0 && presence <= 0) return;  // gone already
        if (!to) {
            presence = 0; travel = 0; outer = null;
            left();
            return;
        }
        travel = -1;                                 // from rest, or turning round on the way in
    }
    // a fresh orbit over the day side (the first tick does it; call it to start over)
    function reset() { if (!sinking) orbit = null; if (tracking >= 0) { const i = tracking; stopTracking(false); trackStopped(i); } }
    // ── tracking (see TRACKING A SUN) ────────────────────────────────────
    function trackOk(i) {
        const b = bodies;
        if (!(i >= 0 && i < 3) || !b || b.length < 4 || !b[i] || !b[3]) return false;
        const d = Math.hypot(b[i].x - b[3].x, b[i].y - b[3].y, b[i].z - b[3].z);
        return isFinite(d) && d < Sat.TRACK_GONE;
    }
    function track(i) {
        if (sinking) return false;
        if (!(i >= 0 && i < 3)) { if (tracking >= 0) stopTracking(true); return false; }
        if (!trackOk(i)) return false;             // a sun that is gone: the current lock stays
        if (i === tracking) return true;
        // the swing onto the sun starts from the orientation and lens the camera has now
        fromQ = pose ? { w: pose.qw, x: pose.qx, y: pose.qy, z: pose.qz } : null;
        fromLens = lens;
        trackMix = 0; trackUp = null; trackH = null; trackFovNow = -1; freed = false; freeHeld = false;
        tracking = i; trackLast = i;
        return true;
    }
    // a click on sun i: track it, or stop if it is the one tracked. true: something changed
    // (the look held free: a click on the tracked sun brings the lock back onto it instead)
    function toggleTrack(i) {
        if (tracking === i && i >= 0 && freed && freeHeld && !sinking) { relock(); return true; }
        if (tracking === i && i >= 0) { track(-1); return true; }
        return track(i);
    }
    // smoothstep's steepest is 1.5 times the average: a turn of `ang` radians at most trackRate a second
    function rampFor(ang) { trackRamp = clamp(1.5 * ang / Sat.DEG / Math.max(1, trackRate), trackSeconds, 4 * trackSeconds); }
    // at once (eased: false) or easing out from where the camera looks now
    function stopTracking(eased) {
        if (eased && tracking >= 0 && pose && orbit) {
            const free = Sat.frameAt(orbit.U, orbit.F, alt, pitch, planet(), radius, vfov);
            rampFor(Math.acos(clamp(Sat.dot(pose.f, free.f), -1, 1)));
            fromQ = { w: pose.qw, x: pose.qx, y: pose.qy, z: pose.qz }; fromLens = lens;
            trackMix = 1;
        }
        tracking = -1; freed = false; freeHeld = false; trackUp = null; trackH = null;
        if (!eased) { trackMix = 0; fromQ = null; trackFovNow = vfov; }
    }
    function sink(ms) {             // true: it sinks (false: no orbit to sink from yet)
        if (sinking) return true;
        if (!orbit) return false;
        // (from early on the way in or late on the way out the camera is still part the other end's, `outer`,
        // and so is the lens: both are let go over the first 30 % of the dive, so it starts where the camera is)
        sinkFrom = { U: orbit.U, F: orbit.F, alt: alt, pitch: pitch, lens: outer ? lensMix : 1 };
        // from a tracked look: down from where the camera looks now (its heading and tilt; not straight up or down),
        // starting from exactly its orientation and lens (rolled, after a sun went overhead; or wider), let go over
        // the first 30 % of the sink
        if ((tracking >= 0 || trackMix > 0) && pose) {
            const lk = Sat.lookOf(pose.f, pose.u, orbit.U, orbit.F);         // (straight up or down too: the bearing is read off the camera's up)
            sinkFrom.F = Sat.norm(Sat.turn(orbit.F, orbit.U, lk.yaw)); sinkFrom.pitch = lk.pitch;
            sinkFrom.q = { w: pose.qw, x: pose.qx, y: pose.qy, z: pose.qz };
            sinkFrom.lensNow = lens;
        }
        stopTracking(false);
        sinkMs = Math.max(1, ms || 1200); sinkT0 = Date.now(); sinkP = 0;
        travel = 0; dragging = false; yawVel = 0; tiltVel = 0;
        if (sinkFrom.lens >= 1) { lensMix = 1; outer = null; }
        sinking = true;
        return true;
    }
    // Tests and sheets: put the satellite exactly here and keep it (no ease back) until the next input.
    // s = { U, F } (satellite.js frame; or over: [x, y, z] and heading: degrees, the world rig's names;
    // or neither: where it is now),
    // alt (planet radii), pitch (degrees below the local horizontal; default: the default at that height)
    function force(s) {
        const fr = s.over ? Sat.frameOfRig(s.over, s.heading || 0) : (s.U ? { U: s.U, F: s.F } : orbit);
        if (!fr) return;                            // (no orbit yet: tick once first, or give one)
        orbit = { U: fr.U, F: fr.F };
        const a = s.alt !== undefined ? s.alt : altDefault;
        altLogUser = Math.log(a / altDefault);
        pitchUser = (s.pitch !== undefined ? s.pitch * Sat.DEG : Sat.defaultPitch(a, vfov)) - Sat.defaultPitch(a, vfov);
        hold = 1; lastInput = 1e12; yawVel = 0; tiltVel = 0; presence = 1; travel = 0; outer = null;
    }

    // ── once per drawn frame ─────────────────────────────────────────────
    // dt: seconds of WALL time since the last call; t: seconds on any steady clock
    function tick(dt, t) {
        now = t;
        const b = bodies;
        if (!b || b.length < 4) return;
        for (let i = 0; i < 4; i++) if (!b[i] || !isFinite(b[i].x) || !isFinite(b[i].y) || !isFinite(b[i].z)) return;
        if (sinking) {
            if (sinkP >= 1) return;                 // (down: nothing moves any more)
            sinkP = Math.min(1, (Date.now() - sinkT0) / sinkMs);
            const f = sinkFrom, e = Sat.smooth(sinkP / 0.85);
            const sa = Math.exp(Math.log(f.alt) + (Math.log(sinkAlt) - Math.log(f.alt)) * e);
            const sp = f.pitch + (90 * Sat.DEG - f.pitch) * Sat.smooth(sinkP / 0.5);
            const P = planet();
            let sps = Sat.frameAt(f.U, f.F, sa, sp, P, radius, vfov), lm = 1;
            if (f.lens < 1 && outer && outer.position && outer.rotation) {
                const o = Sat.poseOf(outer.position, outer.rotation, vfov);
                lm = f.lens + (1 - f.lens) * Sat.smoother(Math.min(1, sinkP / 0.3));
                if (Sat.poseOk(o)) sps = Sat.blend(o, sps, lm, P);
            }
            if (f.q) {                  // (from a tracked look)
                const w0 = Sat.smoother(Math.min(1, sinkP / 0.3));
                const q = Sat.qslerp(f.q, { w: sps.qw, x: sps.qx, y: sps.qy, z: sps.qz }, w0);
                lens = f.lensNow + (vfov - f.lensNow) * w0;
                sps = Sat.makePose(Sat.v3(sps.x, sps.y, sps.z), q, lens);
            }
            if (!Sat.poseOk(sps)) return;
            alt = sa; pitch = sp; lensMix = lm; nearScale = Math.min(Sat.NEAR, 0.4 * sa);
            px = sps.x; py = sps.y; pz = sps.z; qw = sps.qw; qx = sps.qx; qy = sps.qy; qz = sps.qz;
            pose = sps;
            return;
        }
        const l = light();
        if (!orbit) orbit = Sat.newOrbit(l, inclination);
        const cfg = Sat.defaults();
        cfg.period = period; cfg.precessPeriod = precessPeriod;
        Sat.advance(orbit, dt, hold > 0 ? null : l, cfg);       // (the guard waits while the user has it)
        // the drift after a drag, then the ease back of tilt and height once idle
        if (!dragging) {
            if (yawVel !== 0 || tiltVel !== 0) {
                const k = Math.exp(-dt / Math.max(0.01, glide));
                Sat.steer(orbit, -yawVel * dt * Sat.DEG);
                applyTilt(-tiltVel * dt * Sat.DEG);
                yawVel *= k; tiltVel *= k;
                if (Math.abs(yawVel) < 0.5) yawVel = 0;
                if (Math.abs(tiltVel) < 0.5) tiltVel = 0;
            }
            if (hold > 0) {
                const u = clamp((now - lastInput - idleNow()) / Math.max(0.01, returnSeconds), 0, 1);
                hold = u >= 1 ? 0 : 1 - u * u * (3 - 2 * u);
                if (hold === 0) { altLogUser = 0; pitchUser = 0; }
            }
        }
        // the height and tilt now: the user's, faded towards the defaults by `hold`
        let a = altDefault * Math.exp(altLogUser * hold);
        // on the way in or out the height follows the descent instead
        if (travel !== 0) {
            presence = clamp(presence + travel * dt / travelSeconds, 0, 1);
            if (presence >= 1 && travel > 0) { travel = 0; arrived(); }
            else if (presence <= 0 && travel < 0) { travel = 0; left(); }
        }
        if (presence < 1 && outer) {
            const d = Sat.smoother(clamp((presence - 0.4) / 0.6, 0, 1));
            a = Math.exp(Math.log(altMax) + (Math.log(a) - Math.log(altMax)) * d);
        }
        const pr = Sat.pitchRange(a, vfov);
        const p = clamp(Sat.defaultPitch(a, vfov) + pitchUser * hold, pr.lo, pr.hi);
        const P = planet();
        let ps = Sat.frameAt(orbit.U, orbit.F, a, p, P, radius, vfov);
        ps = tracked(ps, dt, a);
        let lm = 1;
        if (presence < 0.4 && outer && outer.position && outer.rotation) {
            const o = Sat.poseOf(outer.position, outer.rotation, vfov);       // (the lens is per screen: fovFor())
            if (Sat.poseOk(o)) { lm = Sat.smoother(presence / 0.4); ps = Sat.blend(o, ps, lm, P); }
        }
        if (!Sat.poseOk(ps)) return;
        alt = a; pitch = p; lensMix = lm;
        px = ps.x; py = ps.y; pz = ps.z; qw = ps.qw; qx = ps.qx; qy = ps.qy; qz = ps.qz;
        pose = ps;
    }
    // The satellite's own pose ps with the lock: the exact locked look, the swing onto it, or the ease back
    // from it (see TRACKING A SUN: THE LOCK); sets `lens`. a: the height now, planet radii.
    function tracked(ps, dt, a) {
        if (tracking >= 0 && !trackOk(tracking)) { const i = tracking; stopTracking(true); trackStopped(i); }
        const C = Sat.v3(ps.x, ps.y, ps.z), pq = { w: ps.qw, x: ps.qx, y: ps.qy, z: ps.qz };
        if (tracking < 0) {
            // releasing: from the orientation it had to the satellite's own look
            trackMix = fromQ ? clamp(trackMix - dt / Math.max(0.01, trackRamp), 0, 1) : 0;
            if (trackMix <= 0) { fromQ = null; trackFovNow = vfov; lens = vfov; ps.fov = vfov; return ps; }
            const w = Sat.smooth(trackMix);
            lens = vfov + (fromLens - vfov) * w;
            return Sat.makePose(C, Sat.qslerp(pq, fromQ, w), lens);
        }
        const U = orbit.U;
        if (freed) {
            if (!dragging && !freeHeld && now - lastInput >= idleSeconds) {
                // the lock comes back: the swing onto the sun from where the freed look is
                freed = false; trackMix = 0; trackUp = null; trackH = null;
                fromQ = pose ? { w: pose.qw, x: pose.qx, y: pose.qy, z: pose.qz } : pq; fromLens = lens;
            } else {
                const fl = Sat.frameAt(U, Sat.norm(Sat.turn(orbit.F, U, lookYaw)), a, lookPitch, planet(), radius, lens);
                freeMix = clamp(freeMix + dt / Math.max(0.01, trackAcquire), 0, 1);
                if (freeMix >= 1 || !fromQ) return fl;
                return Sat.makePose(C, Sat.qmul(Sat.qslerp(fromQ, { w: 1, x: 0, y: 0, z: 0 }, Sat.smooth(freeMix)), { w: fl.qw, x: fl.qx, y: fl.qy, z: fl.qz }), lens);
            }
        }
        const T = Sat.trackTarget(C, U, bodies[tracking], sunRadii[tracking] || 0.03, a, vfov, trackH);
        if (!T) return ps;
        // the lens: what the sun's size asks for, eased: widening quickly (a sun coming close needs the room),
        // narrowing slowly (the slot's angle below is this lens's: the sun stays put while it moves)
        trackFovNow = trackFovNow < 0 ? T.fov : trackFovNow + (T.fov - trackFovNow) * (1 - Math.exp(-dt / (T.fov > trackFovNow ? 0.2 : 0.8)));
        // the bearing, for a sun behind the planet: the sun's own, rigidly, near the horizon; deep under it
        // (nothing in the picture is locked there) following at trackTurnHidden at most
        let h = T.h;
        if (T.hidden && trackH && trackTurnHidden > 0) {
            const rigid = 1 - Sat.smooth((T.depth / Sat.DEG - trackHiddenRigid) / 15);
            const hp = Sat.sub(trackH, Sat.mul(U, Sat.dot(trackH, U)));
            if (rigid < 1 && Sat.len(hp) > 1e-6) {
                const h0 = Sat.norm(hp);
                h = Sat.norm(Sat.turn(h0, U, Sat.takeUp(Sat.angleAbout(h0, T.h, U), rigid, trackTurnHidden * Sat.DEG * dt)));
            }
        }
        trackH = h;
        // what sits at the slot: the sun, or the limb it will rise over
        const aim = T.hidden ? Sat.limbAt(h, U, T.dipA) : T.dir;
        // the turn about the aim: the horizon level, rigidly, except with the sun high overhead
        let up = trackUp;
        const lv = Sat.sub(U, Sat.mul(aim, Sat.dot(U, aim)));
        if (Sat.len(lv) > 1e-6) {
            const level = Sat.norm(lv);
            const rigid = trackRoll > 0 ? 1 - Sat.smooth((T.e / Sat.DEG - trackRollFrom) / 15) : 1;
            const was = up ? Sat.sub(up, Sat.mul(aim, Sat.dot(up, aim))) : null;
            if (rigid >= 1 || !was || Sat.len(was) < 1e-6) up = level;
            else {
                const u0 = Sat.norm(was);
                up = Sat.norm(Sat.turn(u0, aim, Sat.takeUp(Sat.angleAbout(u0, level, aim), rigid, trackRoll * Sat.DEG * dt)));
            }
        } else if (!up) up = orbit.F;
        trackUp = up;
        // THE LOCK: the look that has the aim exactly at the slot
        const L = Sat.lockLook(aim, up, Sat.slotAngle(trackFovNow));
        const look = Sat.lookPose(C, L.f, L.u, trackFovNow);
        if (trackMix < 1) trackMix = clamp(trackMix + dt / Math.max(0.01, trackAcquire), 0, 1);
        if (trackMix >= 1) { fromQ = null; lens = trackFovNow; return look; }
        // acquiring: swinging onto the sun from the orientation it had
        const w = Sat.smooth(trackMix);
        lens = fromLens + (trackFovNow - fromLens) * w;
        return Sat.makePose(C, Sat.qslerp(fromQ || pq, { w: look.qw, x: look.qx, y: look.qy, z: look.qz }, w), lens);
    }

    // ── per screen: pass that screen's aspect (width / height) ───────────
    // the VERTICAL lens, degrees: the satellite's, or on the way in or out a blend with the other end's
    // (a horizontal lens gives each screen its own vertical one)
    function fovFor(aspect) {
        if (lensMix >= 1 || !outer) return lens;
        const o = outer.hfov !== undefined ? Sat.vfovOf(outer.hfov, aspect) : (outer.fov || vfov);
        return o + (lens - o) * lensMix;
    }
    function poseFor(aspect) {
        if (!pose || lensMix >= 1) return pose;
        const p = Object.assign({}, pose); p.fov = fovFor(aspect); return p;
    }
    function project(p, aspect, inset) { const q = poseFor(aspect); return q ? Sat.project(q, p, aspect, inset) : null; }
    function outline(centre, r, aspect) { const q = poseFor(aspect); return q ? Sat.outline(q, centre, r, aspect) : null; }
    // how much of sun i the planet hides: 0 clear .. 1 behind the limb
    function hidden(i, sunRadius) {
        if (!pose || !bodies || bodies.length < 4) return 0;
        return Sat.limbCover(pose, bodies[i], sunRadius, bodies[3], radius);
    }
}
