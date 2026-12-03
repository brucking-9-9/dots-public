pragma ComponentBehavior: Bound
// The satellite view on its own: the satellite camera (SatelliteRig.qml, satellite.js), its 3D
// picture (SatelliteView.qml: sky, suns, the living world), the HUD and the sun markers
// (SatelliteMarkers.qml) on a running simulation, in an ordinary window. Nothing of the lock, no
// orbit view: this is for judging the look and the camera before they are wired into the scene.
//   QML_IMPORT_PATH=<qtquick3d qml dir> quickshell -p …/three-body/satellite-preview.qml
// Drag, scroll, pinch and wheel move the camera as they will in the scene (CameraInput.qml).
//
// PACING. The simulation and the camera step together, 30 times a second on a timer, as the lock's
// SimDriver steps (its own Timer): the picture changes once per step, so the 3D is drawn once per
// step. (TBS_TICK=vsync steps on every TBS_PACE-th display frame of a FrameAnimation instead.)
// The window itself swaps twice per step while the post pass is on: see THE POST PASS below.
//
// Env: TB_ASSETS, TB_SEED, TB_SCALE (3D render scale, 0.75), TB_POST=0 as in shell.qml;
//   TBS_SIZE   window size, WxH (1280x800)        TBS_HUD=0   no HUD (nor markers); TBS_MARKERS=0 no markers
//   TBS_TICK   timer (30 a second, default) | vsync (FrameAnimation, every TBS_PACE-th display frame, 2)
//   TBS_SIM    simulation steps per camera step (1; 0 = paused, 16 = 16x)
//   TBS_START  steps of 1/30 s to run before the first picture
//   TBS_POSE   JSON for SatelliteRig.force() once started, e.g. {"pitch": 65} (held until input)
//   TBS_DEMO=1 a scripted run: in from the orbit view, a steer, a climb, out and in again (the live check);
//              TBS_DEMO=track: tracking α, β, γ, with a drag and a click on a marker
//   TBS_TRACK  a sun to track from the start (0 α, 1 β, 2 γ); F2 cycles α, β, γ, off; a click on a sun toggles it
//   TBS_RATE   the simulation's speed (sim.js setRate: 1, 16, ...)
//   TBS_LOG=1  once a second: frames drawn, steps, the longest and shortest gap between frames, the camera
//   TBS_HZ=1   hz.sh's count: 4 s of warm-up, then 5 s of frames swapped and steps made, then quit
//   TBS_SECONDS quit after this many seconds
//   TBS_LIMB   the planet's air: A (the stylised band) | B (physical, default) | C (B nudged to the HUD's blue): SatelliteView.limb
// TBS_SHOTS = JSON, for tests: the simulation and the camera are stepped by hand and frames are saved.
//   { out: directory, warm: ms, settle: ms, seed, start (at least 165 with the HUD on: its black intro fade), hud, post, size: "WxH",
//     script: [ step, ... ] }, each step one of
//   { shot: "name" }                         save <out>/<NN>-<name>.png (and log the camera: "SAT {…}")
//   { wall: s, sim: true|false }             s seconds of wall time in steps of 1/30 s (the simulation steps too unless sim false)
//   { force: {…} }                           SatelliteRig.force(): over/heading or U/F, alt, pitch
//   { suns: [[elev, az, dist] x 3] }         the bodies placed by hand from then on, the planet at the origin: each sun as the
//                                            satellite sees it now (degrees above its level, degrees right of its heading,
//                                            simulation units), like world/tests/world-sat.qml; the simulation no longer moves them
//   { limb: "A" | "B" | "C" }                the planet's air from then on (SatelliteView.limb)
//   { world: { property: value } }           LivingWorld properties (seed, season, seasonHold, …); temp / time: the world's
//                                            temperature and clock from then on (the simulation's no longer)
//   { drag: [dx, dy], frames: n }            n frames of a drag by (dx, dy) px each; { release: true } lets go
//   { zoom: f }, { enter: {yaw, tilt, hfov, seconds} }, { leave: {…} }   (the orbit view's camera at that yaw and tilt)
//   { track: i }                             track sun i (0 α, 1 β, 2 γ; -1 stop)
//   { rate: r }                              the simulation's speed from then on (sim.js setRate: 1, 16)
//   { frames: n, sim: true|false }           n camera steps of 1/30 s (as wall, counted in frames)
import QtQuick
import Quickshell
import "sim.js" as Sim
import "world.js" as World
import "satellite.js" as Sat
import "hud.js" as Hud

ShellRoot {
    id: root
    settings.watchFiles: false
    readonly property string assets: "file://" + (Quickshell.env("TB_ASSETS") || (Quickshell.env("HOME") + "/.local/share/wallpaper-live/three-body"))
    readonly property real renderScale: parseFloat(Quickshell.env("TB_SCALE") || "0.75")
    readonly property var shots: Quickshell.env("TBS_SHOTS") ? JSON.parse(Quickshell.env("TBS_SHOTS")) : null
    readonly property bool showHud: Quickshell.env("TBS_HUD") !== "0" && !(shots && shots.hud === false)
    readonly property bool post: Quickshell.env("TB_POST") !== "0" && !(shots && shots.post === false)
    readonly property int pace: Math.max(1, parseInt(Quickshell.env("TBS_PACE") || "2"))
    readonly property bool vsync: Quickshell.env("TBS_TICK") === "vsync"
    readonly property string postMode: Quickshell.env("TBS_POSTMODE") || "layer"
    readonly property int simSteps: Math.max(0, parseInt(Quickshell.env("TBS_SIM") || "1"))
    readonly property var size: (Quickshell.env("TBS_SIZE") || (shots && shots.size) || "1280x800").split("x").map(Number)
    property string limb: Quickshell.env("TBS_LIMB") || "B"

    // the simulation, with the orbit view's camera held still: bodies[i].sx/sy/sz are then the
    // bodies' offsets from the centre of mass in the simulation's own frame
    SimDriver {
        id: driver
        running: false
        camera: ({ yaw: 0, tilt: 0, zoom: 1 })
        fps: 30
        seed: root.shots && root.shots.seed !== undefined ? root.shots.seed : (Quickshell.env("TB_SEED") ? parseInt(Quickshell.env("TB_SEED")) : undefined)
        depth: ""
    }
    SatelliteRig {
        id: sat
        radius: driver.radii[3]
        luminosity: driver.hudState && driver.hudState.cfg ? [driver.hudState.cfg.sL1 ?? 1.5, driver.hudState.cfg.sL2 ?? 0.5, driver.hudState.cfg.sL3 ?? 0.1] : [1.5, 0.5, 0.1]
        sunRadii: driver.radii.slice(0, 3)
        onTrackingChanged: console.log("SAT tracking " + (tracking >= 0 ? "αβγ"[tracking] : "off"))
        onTrackStopped: (i) => console.log("SAT tracking of " + "αβγ"[i] + " stopped by itself")
    }
    // tracking a sun (SatelliteRig.track): a click on a sun, its marker or its label toggles it (as on the lock);
    // F2 cycles α, β, γ, off (the lock has no such key: keys typed there go into the password)
    // a click at (x, y) px of the picture: on a sun, its marker, label or edge arrow it toggles tracking that sun
    function tapAt(x, y) { const i = markers.sunAt(x, y); if (i >= 0) sat.toggleTrack(i); return i; }
    // a click on sun i's marker where it is now (the disc, or its edge arrow): what sunAt found there
    function clickSun(i) { const m = markers.layout[i]; return m ? tapAt(m.inside ? m.cx : m.ax, m.inside ? m.cy : m.ay) : -1; }
    function cycleTrack() { sat.track(sat.tracking >= 2 ? -1 : sat.tracking + 1); }
    // where the locked sun is on this screen, px (for the log: the slot is the middle column, 30 % down)
    function lockText() {
        const p = sat.tracking >= 0 ? sat.project(sat.bodies[sat.tracking], picture.width / Math.max(1, picture.height)) : null;
        return p ? " at " + (p.x * picture.width).toFixed(1) + "," + (p.y * picture.height).toFixed(1) + (sat.hidden(sat.tracking, driver.radii[sat.tracking]) > 0.5 ? " (behind the planet)" : "") : "";
    }
    property var fixed: null            // shots: the bodies placed by hand (the planet at the origin)
    property var worldSet: null         // shots: { temp, time } the world takes instead of the simulation's
    property real worldTime: 0          // simulated time, in seconds at normal speed
    property var lore: ({})             // World.lore(): what the HUD knows about the planet
    property int resets: 0
    property real clock: 0              // wall time handed to the rig
    property int steps: 0               // simulation steps made (for the counts)
    property int ticks: 0               // camera steps made (for the counts)

    // one camera step: dt seconds of wall time; the simulation makes `n` steps of dt (0: it stands still)
    function advance(dt, n) {
        const k = n === undefined ? simSteps : n;
        if (!fixed) for (let i = 0; i < k; i++) { driver.step(dt); steps++; }
        clock += dt;
        if (dt > 0) ticks++;
        let list = fixed;
        if (!list) {
            const b = driver.bodies;
            list = [];
            for (let i = 0; i < 4; i++) list.push({ x: b[i].sx, y: b[i].sy, z: b[i].sz });
        }
        const restarted = Sim.resetCount() !== resets;
        if (restarted) { resets = Sim.resetCount(); sat.reset(); }
        sat.bodies = list;
        sat.tick(dt, clock);
        const w = view.world;
        if (worldSet && worldSet.time !== undefined) { worldSet.time += dt; w.time = worldSet.time; }
        else { worldTime = Sim.simTime() / 0.45; w.time = worldTime; }          // 0.45 simulated units per second at normal speed
        lore = World.lore(driver.hudShared, driver.hudState.cfg);
        if (worldSet && worldSet.temp !== undefined) w.temperature = worldSet.temp;
        else if (!worldSet) {
            w.hudConfig = driver.hudState ? driver.hudState.cfg : w.hudConfig;
            w.temperature = lore.temperature;
            w.civilized = lore.civilized;
            w.hydrated = lore.hydrated !== false;
            w.hudHydrated = lore.hudHydrated !== false;
            w.civCount = lore.civCount || 1;
            w.civAge = lore.civAge || 0;
            w.civCause = lore.civCause || "";
            w.civLastAge = lore.civLastAge || 0;
        }
        if (restarted) w.reset();
        postSource.scheduleUpdate();
    }
    // the orbit view's camera (Scene.qml) at this yaw and tilt, as enter() / leave() take it
    function orbitView(o) {
        const hfov = o.hfov || driver.fov;
        const p = Sat.orbitViewPose(o.yaw || 0, o.tilt === undefined ? 20 : o.tilt, driver.gjz, hfov, picture.width / Math.max(1, picture.height));
        return { position: { x: p.x, y: p.y, z: p.z }, rotation: { scalar: p.qw, x: p.qx, y: p.qy, z: p.qz }, hfov: hfov };
    }

    // ── running on its own ───────────────────────────────────────────────
    property bool started: false
    function start() {
        // (the simulation steps through the start-up even when it is paused afterwards: TBS_SIM=0)
        for (let i = 0, m = parseInt(Quickshell.env("TBS_START") || "0"); i < m; i++) advance(1 / 30, 1);
        advance(1 / 30, 1);
        if (Quickshell.env("TBS_POSE")) sat.force(JSON.parse(Quickshell.env("TBS_POSE")));
        if (Quickshell.env("TBS_DEMO") === "1" || Quickshell.env("TBS_DEMO") === "track" || Quickshell.env("TBS_DEMO") === "sky") demo.start();
        if (Quickshell.env("TBS_TRACK")) sat.track(parseInt(Quickshell.env("TBS_TRACK")));
        if (Quickshell.env("TBS_RATE")) Sim.setRate(parseFloat(Quickshell.env("TBS_RATE")));
        started = true; t0 = Date.now();
    }
    Timer {     // the default: 30 steps a second, each with the wall time since the last
        property real last: 0
        interval: 33; repeat: true
        running: root.shots === null && !root.vsync
        onTriggered: {
            if (!root.started) { root.start(); last = Date.now(); return; }
            const now = Date.now();
            root.advance(Math.min(0.1, Math.max(0.001, (now - last) / 1000)));
            last = now;
        }
    }
    FrameAnimation {
        property int n: 0
        property real acc: 0
        running: root.shots === null && root.vsync
        onTriggered: {
            if (!root.started) { root.start(); return; }
            acc += frameTime;
            if (++n % root.pace) return;
            root.advance(Math.min(0.1, acc));
            acc = 0;
        }
    }
    // the scripted run (TBS_DEMO=1): in from the orbit view, a steer, a climb, out and in again
    Timer {
        id: demo
        property int i: 0
        // TBS_DEMO=1: in, a steer, a climb, out and in again; TBS_DEMO=track: in, then tracking α, a drag
        // that overrides it (and its ease back), β, γ, a click on γ's marker to stop
        // TBS_DEMO=sky: in, the look dragged up to the sky, a sun clicked there (its marker or edge arrow), a drag
        // while locked (the look freed), the lock back, a click to stop
        readonly property var plan: Quickshell.env("TBS_DEMO") === "sky"
            ? [[0, "enter"], [3, "up"], [10, "clickany"], [14, "drag"], [22, "clickany"], [25, "up"]]
            : Quickshell.env("TBS_DEMO") === "track"
            ? [[0, "enter"], [3, "track0"], [9, "drag"], [19, "track1"], [25, "track2"], [31, "click2"]]
            : [[0, "enter"], [6, "drag"], [10, "zoom"], [16, "leave"], [19.5, "enter"]]
        interval: 100; repeat: true
        property real t0: 0
        property int dragFrames: 0
        property int upFrames: 0
        onRunningChanged: if (running) t0 = Date.now()
        onTriggered: {
            const t = (Date.now() - t0) / 1000;
            if (dragFrames > 0) { sat.drag(14, -5, picture.width, picture.height, 0.1); if (--dragFrames === 0) sat.release(true); }
            if (upFrames > 0) { sat.drag(4, picture.height / 20, picture.width, picture.height, 0.1); if (--upFrames === 0) sat.release(true); }
            if (i >= plan.length || t < plan[i][0]) return;
            const what = plan[i][1]; i++;
            console.log("SAT demo " + what + " at " + t.toFixed(1) + " s");
            if (what === "enter") sat.enter(root.orbitView({ yaw: 30, tilt: 20 }), 2.5);
            else if (what === "leave") sat.leave(root.orbitView({ yaw: 30, tilt: 20 }), 2.5);
            else if (what === "drag") dragFrames = 10;
            else if (what === "zoom") { for (let k = 0; k < 8; k++) sat.zoomBy(0.8); }
            else if (what.indexOf("track") === 0) sat.track(parseInt(what.slice(5)));
            else if (what === "up") upFrames = 50;
            else if (what === "clickany") {
                let hit = -1;
                for (let j = 0; j < 3 && hit < 0; j++) { const m = markers.layout[j]; if (m && m.show > 0.5) hit = root.clickSun(j); }
                console.log("SAT demo click on a marker: sunAt says " + hit + ", pitch " + (sat.pitch / Sat.DEG).toFixed(0));
            }
            else if (what.indexOf("click") === 0) {         // a click where the sun's marker is (the label or the disc)
                const m = markers.layout[parseInt(what.slice(5))];
                const hit = m ? markers.sunAt(m.inside ? m.cx : m.ax, m.inside ? m.cy : m.ay) : -1;
                console.log("SAT demo click on marker " + what.slice(5) + ": sunAt says " + hit);
                // the other probes: every marker's label and edge arrow, and an empty place (-1)
                for (let j = 0; j < 3; j++) {
                    const mj = markers.layout[j];
                    if (!mj) continue;
                    console.log("SAT demo probe sun " + j + (mj.inside ? " (in the frame)" : " (edge arrow)") + ": label -> " + markers.sunAt(mj.lx + mj.w / 2, mj.ly + mj.h / 2)
                                + (mj.inside ? "" : ", arrow -> " + markers.sunAt(mj.ax, mj.ay)));
                }
                console.log("SAT demo probe an empty place (the bottom middle): " + markers.sunAt(markers.width / 2, markers.height * 0.9));
                if (hit >= 0) sat.toggleTrack(hit);
            }
        }
    }
    // counts: frames swapped and steps made; the gaps between frames
    property real t0: 0
    property int swaps: 0
    property var gaps: []
    property real lastSwap: 0
    property bool counting: Quickshell.env("TBS_LOG") === "1"
    function swapped() {
        const now = Date.now();
        if (root.counting) { swaps++; if (lastSwap) gaps.push(now - lastSwap); }
        lastSwap = now;
    }
    function gapText() {
        const g = gaps.slice().sort((a, b) => a - b);
        if (!g.length) return "no gaps";
        const q = f => g[Math.min(g.length - 1, Math.floor(f * g.length))];
        const b = [0, 0, 0, 0];
        for (const x of g) b[x <= 22 ? 0 : x <= 42 ? 1 : x <= 58 ? 2 : 3]++;
        return "gaps ms min " + g[0] + " p50 " + q(0.5) + " p95 " + q(0.95) + " max " + g[g.length - 1]
             + " (<=22: " + b[0] + ", 23-42: " + b[1] + ", 43-58: " + b[2] + ", >58: " + b[3] + ")";
    }
    Timer {
        interval: 1000; repeat: true
        running: Quickshell.env("TBS_LOG") === "1" && root.shots === null
        property int lastSteps: 0
        property int lastTicks: 0
        onTriggered: {
            console.log("SAT fps " + root.swaps + " steps " + (root.steps - lastSteps) + " ticks " + (root.ticks - lastTicks) + " tem " + view.world.temperature.toFixed(1) + " 3d " + view.view3d.renderStats.fps
                        + " track " + sat.tracking + "/" + sat.trackMix.toFixed(2) + (sat.locked ? " locked" + root.lockText() : "") + " lens " + sat.lens.toFixed(1) + " " + root.gapText()
                        + " alt " + sat.alt.toFixed(3) + " pitch " + (sat.pitch / Sat.DEG).toFixed(1) + " hold " + sat.hold.toFixed(2) + " presence " + sat.presence.toFixed(2));
            root.swaps = 0; root.gaps = []; lastSteps = root.steps; lastTicks = root.ticks;
        }
    }
    Timer {
        interval: 4000; running: Quickshell.env("TBS_HZ") === "1"
        onTriggered: { root.swaps = 0; root.gaps = []; root.steps = 0; root.hzT0 = Date.now(); root.counting = true; hzDone.start(); }
    }
    property real hzT0: 0
    Timer {
        id: hzDone; interval: 5000
        onTriggered: {
            const s = (Date.now() - root.hzT0) / 1000;
            console.log("HZ redraws " + (root.swaps / s).toFixed(1) + " per second, simulation steps " + (root.steps / s).toFixed(1) + " per second ("
                        + root.swaps + " swaps, " + root.steps + " steps in " + s.toFixed(2) + " s); View3D renders " + view.view3d.renderStats.fps + " per second; " + root.gapText());
            Qt.quit();
        }
    }
    Timer {
        interval: parseFloat(Quickshell.env("TBS_SECONDS") || "0") * 1000
        running: interval > 0
        onTriggered: { console.log("SAT done"); Qt.quit(); }
    }

    // ── tests: stepping by hand, saving frames ───────────────────────────
    property int stepIdx: 0
    property int shotIdx: 0
    Timer { interval: 50; running: root.shots !== null; onTriggered: root.prepare() }
    Timer { id: settle; onTriggered: root.grab() }
    function prepare() {
        const c = shots;
        resets = Sim.resetCount();
        // with the HUD on, the simulation runs past the HUD's black intro fade first (hud.js element 449:
        // opaque for the first 2 s of simulated time, gone at 5 s), or every shot is black but the markers
        const start = Math.max(c.start || 0, showHud ? 165 : 0);
        for (let i = 0; i < start; i++) advance(1 / 30, 1);
        advance(1 / 30);
        stepIdx = 0;
        settle.interval = c.warm !== undefined ? c.warm : 2000;
        run();
    }
    // the bodies as the satellite sees them now: [elev, az, dist] each, the planet at the origin
    function place(suns) {
        const o = sat.orbit, U = o.U, F = o.F, R = Sat.cross(F, U), list = [];
        for (let i = 0; i < 3; i++) {
            const s = suns[i];
            if (!s) { list.push({ x: 0, y: 0, z: -60 - 5 * i }); continue; }
            const el = s[0] * Sat.DEG, az = s[1] * Sat.DEG;
            const d = Sat.norm(Sat.add(Sat.mul(Sat.add(Sat.mul(F, Math.cos(az)), Sat.mul(R, Math.sin(az))), Math.cos(el)), Sat.mul(U, Math.sin(el))));
            list.push(Sat.mul(d, s[2] === undefined ? 1.4 : s[2]));
        }
        list.push({ x: 0, y: 0, z: 0 });
        fixed = list;
    }
    // runs the script up to the next shot (or the end)
    function run() {
        const sc = shots.script || [];
        while (stepIdx < sc.length) {
            const s = sc[stepIdx++];
            if (s.shot !== undefined) { pending = s.shot; settle.restart(); return; }
            if (s.force) { sat.force(s.force); advance(0, 0); }
            if (s.limb) limb = s.limb;
            if (s.suns) { place(s.suns); advance(0, 0); }
            if (s.world) {
                if (!worldSet) {        // the world as the world rig has it: the HUD's default config, no civilization
                    worldSet = {};
                    const w = view.world;
                    w.hudConfig = Hud.defaultConfig(); w.civilized = false; w.hydrated = true; w.civCount = 1; w.civAge = 0; w.civCause = ""; w.civLastAge = 0;
                }
                for (const k in s.world) {
                    if (k === "temp" || k === "time") worldSet[k] = s.world[k];
                    else view.world[k] = s.world[k];
                }
                advance(0, 0);
                view.world.reset();
            }
            if (s.release) sat.release(true);
            if (s.zoom) sat.zoomBy(s.zoom);
            if (s.track !== undefined) { sat.track(s.track); advance(0, 0); }
            if (s.rate !== undefined) Sim.setRate(s.rate);
            if (s.clickSun !== undefined) { console.log("SAT click on sun " + s.clickSun + ": sunAt says " + clickSun(s.clickSun)); advance(0, 0); }
            if (s.enter) { sat.enter(orbitView(s.enter), s.enter.seconds || 2.5); advance(0, 0); }
            if (s.leave) { sat.leave(orbitView(s.leave), s.leave.seconds || 2.5); advance(0, 0); }
            if (s.drag) for (let i = 0; i < (s.frames || 1); i++) { sat.drag(s.drag[0], s.drag[1], picture.width, picture.height, 1 / 30); advance(1 / 30, s.sim === false ? 0 : undefined); }
            if (s.wall) for (let i = 0, m = Math.round(s.wall * 30); i < m; i++) advance(1 / 30, s.sim === false ? 0 : undefined);
            if (s.frames && !s.drag) for (let i = 0; i < s.frames; i++) advance(1 / 30, s.sim === false ? 0 : undefined);
        }
        console.log("SAT done");
        Qt.quit();
    }
    property string pending: ""
    function describe() {
        const p = sat.pose, P = sat.bodies[3], asp = picture.width / Math.max(1, picture.height), suns = [];
        for (let i = 0; i < 3; i++) {
            const q = sat.project(sat.bodies[i], asp), m = markers.report(i);
            suns.push({ x: +q.x.toFixed(4), y: +q.y.toFixed(4), vis: q.visible, hidden: +sat.hidden(i, driver.radii[i]).toFixed(3), glare: +view.glare(i).toFixed(3),
                        mark: m ? { show: +m.show.toFixed(3), limb: +m.behindLimb.toFixed(3), hud: +m.overHud.toFixed(3) } : null,
                        el: +(Math.asin(Sat.dot(Sat.norm(Sat.sub(sat.bodies[i], p)), Sat.norm(Sat.sub(p, P)))) / Sat.DEG).toFixed(2) });
        }
        const U = Sat.norm(Sat.sub(p, P)), l = sat.light();
        return JSON.stringify({ shot: pending, clock: +clock.toFixed(3), alt: +sat.alt.toFixed(4), pitch: +(sat.pitch / Sat.DEG).toFixed(3), hold: +sat.hold.toFixed(3),
                                presence: +sat.presence.toFixed(3), lens: +sat.fovFor(asp).toFixed(3), tracking: sat.tracking, trackMix: +sat.trackMix.toFixed(3), locked: sat.locked, rate: Sim.rate(), sunUp: l ? +(Math.asin(Sat.dot(U, l)) / Sat.DEG).toFixed(1) : null,
                                U: [U.x, U.y, U.z].map(v => +v.toFixed(5)), dist: +Math.hypot(p.x - P.x, p.y - P.y, p.z - P.z).toFixed(6),
                                tem: +view.world.temperature.toFixed(1), suns: suns });
    }
    function grab() {
        const name = shots.out + "/" + ("0" + shotIdx).slice(-2) + "-" + pending + ".png";
        console.log("SAT " + describe());
        const ok = picture.grabToImage(r => { r.saveToFile(name); root.grabbed(); });
        if (!ok) { console.log("SAT grab failed"); root.grabbed(); }
    }
    function grabbed() {
        shotIdx++;
        settle.interval = shots.settle !== undefined ? shots.settle : 300;
        run();
    }

    FloatingWindow {
        title: "three-body: satellite view (preview)"
        implicitWidth: root.size[0]; implicitHeight: root.size[1]
        color: "black"
        onClosed: Qt.quit()

        Item {
            id: picture
            anchors.fill: parent
            focus: true
            Keys.onPressed: (event) => { if (event.key === Qt.Key_F2) { root.cycleTrack(); event.accepted = true; } }
            Component.onCompleted: forceActiveFocus()
            TapHandler {
                onTapped: (eventPoint) => root.tapAt(eventPoint.position.x, eventPoint.position.y)
            }
            Connections {
                target: picture.Window.window
                function onFrameSwapped() { root.swapped(); }
            }

            // THE POST PASS (post.frag over the 3D picture and the HUD together), as the lock's Picture.qml does it:
            // `layer.enabled` on the content. With it on, the window swaps twice per step (61 a second at 30 steps;
            // without it 30.8: sat/h/hz.sh); the repeat swap costs about one more full-screen post pass, not another
            // 3D render (GPU time). Presumably the shader effect learns that its source texture changed only after
            // the frame that used it, and asks for one more (not verified in Qt's source). TBS_POSTMODE=step feeds it
            // from a ShaderEffectSource that is not live and is updated once per step: the same 61 swaps, the same cost.
            Item {
                id: content
                anchors.fill: parent
                layer.enabled: root.post && root.postMode === "layer"
                layer.effect: ShaderEffect {
                    fragmentShader: Qt.resolvedUrl("post.frag.qsb")
                    property real time: driver.runtime
                    property real aspect: picture.width / Math.max(1, picture.height)
                    property real aberration: 0.0016
                    property real vignette: 0.7
                    property real grain: 0.045
                    property real contrast: 0.18
                }

                SatelliteView {
                    id: view
                    anchors.fill: parent
                    rig: sat
                    radii: driver.radii
                    assets: root.assets
                    renderScale: root.renderScale
                    runtime: driver.runtime
                    hudShown: root.showHud
                    limb: root.limb
                    hudZones: hudLoader.item ? hudLoader.item.textZones : zones
                    skyFlicker: Quickshell.env("TBS_FLICKER") === "1"
                }
                // the HUD and the markers, with a soft dark halo round every glyph (SatelliteShade.qml; TBS_SHADE=0: none)
                SatelliteShade {
                    anchors.fill: parent
                    strength: Quickshell.env("TBS_SHADE") === "0" ? 0 : 0.9
                    Loader {
                        id: hudLoader
                        anchors.fill: parent
                        active: root.showHud
                        sourceComponent: Hud {
                            assets: root.assets
                            out: driver.hudOut
                            bodies: []                      // no body markers: they are the orbit view's
                            shared: driver.hudShared
                            spatial: true
                            radii: driver.radii
                            frame: driver.frame
                            hideLogin: true
                        }
                    }
                    SatelliteMarkers {
                        id: markers
                        anchors.fill: parent
                        zones: hudLoader.item ? hudLoader.item.textZones : Sat.hudZones(width / Math.max(1, height))
                        visible: root.showHud && Quickshell.env("TBS_MARKERS") !== "0"
                        rig: sat
                        bodies: sat.bodies
                        radii: driver.radii
                        assets: root.assets
                    }
                }
            }
            ShaderEffectSource {
                id: postSource
                anchors.fill: parent
                visible: false
                sourceItem: root.post && root.postMode === "step" ? content : null
                hideSource: true
                live: false
                onWidthChanged: scheduleUpdate()
                onHeightChanged: scheduleUpdate()
            }
            ShaderEffect {
                anchors.fill: parent
                visible: root.post && root.postMode === "step"
                property var source: postSource
                fragmentShader: Qt.resolvedUrl("post.frag.qsb")
                property real time: driver.runtime
                property real aspect: picture.width / Math.max(1, picture.height)
                property real aberration: 0.0016
                property real vignette: 0.7
                property real grain: 0.045
                property real contrast: 0.18
            }
            CameraInput {
                anchors.fill: parent
                rig: sat
            }
        }
    }
}
