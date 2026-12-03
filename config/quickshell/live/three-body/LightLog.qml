// The light on the planet over the last few minutes, one log for every screen of a simulation (SimDriver.qml lightLog,
// made by name when a picture asks (Picture.qml lightGraph: the lock, the previews, the wallpaper).
// For the HUD's LIGHT graph under the distance rows and the rows' LIGHT view (Hud.qml).
//
// The light is the HUD temperature's own model (hud.js temValueText, world.js sunFlux): each sun's luminosity over
// its distance squared, the distance in AU taken as 1e12 m / k_temp_dist per unit; 1 = the solar constant ("suns").
// Unlike the rows' AU (distance x 6.68) it is what actually warms the planet.
//
// Sampled on world time (the simulated clock, seconds at 1x: Sim.simTime() / 0.45, as SatelliteLink.worldTime), not
// the wall's: each slot holds the MEAN light over `every` world seconds (summed on every step by its world dt, so a
// close pass of a second or two is never skipped between samples), `size` slots in a ring. A pause or the dive steps
// no world time: the log holds. No timer and no animation: SimDriver.step() calls step() once per step.
// The DIST / LIGHT toggle lives here too (lightRows): one for every screen, for this lock only (a new lock is DIST).
import QtQml
import "sim.js" as Sim
import "world.js" as World

QtObject {
    id: log
    property var shared: null                      // the simulation's shared object (d14 d24 d34)
    property var cfg: null                          // the HUD's config (sL1..sL3, k_temp_dist)
    readonly property real every: 1                 // world seconds per slot
    readonly property int size: 180                 // slots: 3 world minutes at 1x
    readonly property real worldScale: 0.45         // simulated units per world second (SatelliteLink.qml)

    // the ring: flat [f0, f1, f2] per slot; head = the next slot written; count = slots filled (<= size)
    property var ring: []
    property int head: 0
    property int count: 0
    property int serial: 0                          // bumps with every new slot (the graph repaints on it)
    property int pushed: 0                          // slots written since the start (one per `every` world seconds)
    property real lastT: -1
    property var acc: [0, 0, 0]
    property real accT: 0

    property bool lightRows: false                  // the rows show LIGHT (each sun's share) instead of DIST (AU)
    function toggle() { lightRows = !lightRows; return true; }

    function _d(i) {
        const s = shared;
        const v = s ? (i === 0 ? s.d14 : (i === 1 ? s.d24 : s.d34)) : NaN;
        return typeof v === "number" && isFinite(v) ? v : NaN;
    }
    // sun i's light on the planet now, in suns (NaN: no distance yet): worked out once per step (step()), read by the
    // rows and the readout as often as they like (mutated in place: no change signal, they read on the HUD's frame)
    property var now: [NaN, NaN, NaN]
    function _flux(i) { const d = _d(i); return isFinite(d) ? World.sunFlux(cfg, i, d) : NaN; }
    function flux(i) { return now[i]; }
    function total() { return flux(0) + flux(1) + flux(2); }
    // sun i's share of the light now, 0..1
    function share(i) { const t = total(); return t > 0 ? flux(i) / t : 0; }
    // slot k, 0 = the oldest kept .. count - 1 = the newest: [f0, f1, f2]
    function at(k) {
        const j = ((head - count + k) % size + size) % size;
        return [ring[3 * j], ring[3 * j + 1], ring[3 * j + 2]];
    }
    function clear() { head = 0; count = 0; acc = [0, 0, 0]; accT = 0; serial++; }
    function _push(f) {
        if (ring.length !== 3 * size) { const r = []; for (let i = 0; i < 3 * size; i++) r.push(0); ring = r; }
        ring[3 * head] = f[0]; ring[3 * head + 1] = f[1]; ring[3 * head + 2] = f[2];
        head = (head + 1) % size;
        if (count < size) count++;
    }
    function step() {
        const f = now;
        for (let i = 0; i < 3; i++) f[i] = _flux(i);
        const t = Sim.simTime() / worldScale;
        if (lastT < 0 || t < lastT) { if (lastT >= 0) clear(); lastT = t; return; }
        const dt = t - lastT;
        if (dt <= 0) return;                        // paused: the log holds
        lastT = t;
        if (!(isFinite(f[0]) && isFinite(f[1]) && isFinite(f[2]))) return;
        const a = acc;
        for (let i = 0; i < 3; i++) a[i] += f[i] * dt;
        accT += dt;
        if (accT < every) return;
        // whole slots: n x `every` world seconds; what this step ran past them (rest, at this step's light) starts the next
        // one, so a slot is exactly `every` world seconds whatever the speed. (A long step, fast and slow: the same mean
        // in every slot it covered.)
        const n = Math.floor(accT / every), rest = accT - n * every, used = accT - rest;
        const m = [(a[0] - f[0] * rest) / used, (a[1] - f[1] * rest) / used, (a[2] - f[2] * rest) / used];
        for (let k = 0; k < Math.min(size, n); k++) _push(m);
        pushed += n;
        acc = [f[0] * rest, f[1] * rest, f[2] * rest]; accT = rest;
        serial++;
    }
}
