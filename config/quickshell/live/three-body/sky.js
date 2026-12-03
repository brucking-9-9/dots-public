.pragma library
// sky.js -- the sky of the three-body scene as seen from its planet. Logic only: nothing in here
// draws, imports or keeps module state; everything lives in the object newState() returns.
//
//   import "sky.js" as Sky
//   property var sky: Sky.newState()                 // optionally Sky.newState({ capDeg: 15, ... })
//   Sky.setHorizon(sky, skyline)                     // optional: the skyline (see setHorizon)
//   once per drawn frame, after the simulation's ticks:
//       Sky.update(sky, {
//           step:  Sim.stepNow(),                    // the step the picture shows (with its fraction)
//           rel:   Sim.getRel(),                     // the bodies as drawn, unrotated, [{x, y, z}] x 4
//           epoch: Sim.resetCount(),                 // changes when the system is replaced
//           track: Sim.trackPump(),                  // the recorder / look-ahead, or null without it
//           rate:  Sim.rate(), stepsPerSecond: Sim.stepsPerSecond(),
//           shared: Sim.getShared(), hudCfg: hudState.cfg      // for the era inputs (optional)
//       })
//
// THE OBSERVER stands on the planet (body 3) and does not turn. The horizon is parallel to the
// orbit plane the scene draws its grid in: in the simulation's raw coordinates (getRel, getBodies().rx..)
//       up (zenith) = +y        north = -z        east = +x
// which is right-handed (east x north = up) and, in the orbit view at yaw 0, puts north away from
// the camera and east to the right. Azimuth is measured from north through east, 0..360 degrees;
// altitude from the mathematical horizon, -90..90. All angles in this file are degrees.
//
// TIME is the simulation's step count (Sim.stepNow(), fractional). One step is Sim.yearsPerStep()
// model years; at speed `rate` there are stepsPerSecond * rate of them per wall second, so anything
// "in N steps" is N / (stepsPerSecond * rate) seconds away: seconds(state, step) does that with
// the speed of the last update, and so follows the speed control (Infinity in a pause).
// The HUD's "Years" are 600 steps each (hudYears()).
//
// What update() leaves in the state:
//   state.suns[i]   { az, alt, dist, radius, rawRadius, point, clear, up, x, y, z, flux, giant, far, next }
//                   radius = the angular radius to draw (see angularRadius), clear = how far the sun
//                   (its upper limb, or its centre with cfg.edge = "centre") is above the skyline,
//                   up = clear > 0, (x, y, z) = unit vector to it in raw coordinates,
//                   next = its next crossing { type: "rise" | "set", sun, step, az, alt } or null if
//                   none is known inside the look-ahead (or before state.ending, when the system is about to end)
//   state.next      the soonest of those, or null
//   state.events    what happened since the last update: the crossings that came due, in order, and
//                   { type: "restart" } when the system was replaced. Emptied by the next update.
//   state.log       the last crossings, newest first (cfg.logSize)
//   state.paths[i]  where sun i has been and, with a look-ahead, where it is going: see pathPoint()
//   state.ending    { step } when the look-ahead sees a body leave the system (it is then restarted), else null
//   state.era       what the era effects need, see _era()
// ---------------------------------------------------------------------------------------------

var DEG = 180 / Math.PI;
var SOLAR_RADIUS = 6.957e-4;        // in simulation length units (1 unit = 1e12 m: r_sim / r_real in sim.js)

function defaultConfig() {
    return {
        planet: 3,
        suns: [0, 1, 2],
        // physical radii in solar radii: the drawn radii of the orbit view (0.048 : 0.037 : 0.026), the
        // largest at 10. At the median distance (1.4 units) that is about the Sun seen from Earth.
        sunRadii: [10, 10 * 0.037 / 0.048, 10 * 0.026 / 0.048],
        // angular size: true up to kneeDeg, then levelling off towards capDeg (a sun passing at 0.01
        // units would otherwise cover the sky); never drawn smaller than floorDeg (a far sun stays a point of light)
        kneeDeg: 6,
        capDeg: 12,
        floorDeg: 0.05,
        // a sun rises when its upper limb comes over the skyline and has set when the limb is gone
        // ("limb"); "centre" judges its centre
        edge: "limb",
        // a crossing counts once the sun is this far past the skyline (it is still timed at the skyline
        // itself): a sun running along a ragged skyline does not rise and set at every notch
        hysteresisDeg: 0.1,
        // paths: a point whenever the sun has moved pathStepDeg or pathGapSteps steps have passed;
        // the past is kept for historySteps steps (2400 = 1.8 model years = 4 HUD years)
        historySteps: 2400,
        pathStepDeg: 0.5,
        pathGapSteps: 60,
        pathCapacity: 4096,         // points per sun (a power of two)
        logSize: 8,
        scanPerUpdate: 4000,        // track samples read per update at most (catching up after a long gap)
        hudYearSteps: 600,          // steps per HUD "Year" (kt = 10, ktime = 1)
        // fallbacks for the HUD's thresholds; update() reads the real ones from input.hudCfg
        luminosity: [1.5, 0.5, 0.1],
        lingkongDistance: 0.3, feixingDistance: 2, feixingTemp: -70,
        stableLowTemp: -55, stableHighTemp: 70, lowTempDestruction: -100, highTempDestruction: 200,
        k_temp_dist: 7
    };
}

function newState(overrides) {
    var cfg = defaultConfig(), k, i;
    if (overrides) { for (k in overrides) cfg[k] = overrides[k]; }
    var cap = 64;
    while (cap < cfg.pathCapacity) cap *= 2;
    var n = cfg.suns.length;
    var st = {
        cfg: cfg,
        horizon: null,              // see setHorizon
        step: 0, rate: 1, stepsPerSecond: 600,
        suns: [], paths: [],
        events: [], log: [], queue: [],
        next: null, ending: null,
        era: { name: "", temperature: null, giant: 0, giantCount: 0, flyingCount: 0, flying: 0, heat: 0, frost: 0, flux: 0, daylight: 0, nearest: -1, nearestDist: Infinity },
        restarts: 0,
        // the scanner: reads samples in step order and finds crossings and path points in them
        scan: {
            on: false, step: 0,
            v: new Float64Array(n * 3),     // planet-to-sun vector of the last sample
            f: new Float64Array(n),         // its clearance
            up: [],                         // above the skyline, with hysteresis
            candOn: [], candStep: new Float64Array(n), candAz: new Float64Array(n), candRise: [],
            u: new Float64Array(n * 3),     // unit vector of the last path point
            pathStep: new Float64Array(n)
        },
        epoch: undefined, usingTrack: false, trackEpoch: -1, trackSerial: -1, quietUntil: -Infinity,
        seq: 0,
        _tmp: new Float64Array(12)
    };
    for (i = 0; i < n; i++) {
        st.suns.push({ index: cfg.suns[i], az: 0, alt: 0, dist: 0, radius: 0, rawRadius: 0, point: 0, clear: 0, up: false, x: 0, y: 0, z: 0, flux: 0, giant: 0, far: 0, next: null });
        st.paths.push({ buf: new Float64Array(cap * 4), cap: cap, mask: cap - 1, start: 0, count: 0 });
        st.scan.up.push(false); st.scan.candOn.push(false); st.scan.candRise.push(false);
    }
    return st;
}

// ---------------------------------------------------------------------------------------------
// The frame
// ---------------------------------------------------------------------------------------------
// azimuth / altitude of the direction (dx, dy, dz), raw coordinates
function azimuth(dx, dz) {
    var a = Math.atan2(dx, -dz) * DEG;
    return a < 0 ? a + 360 : a;
}
function altitude(dx, dy, dz) {
    var d = Math.sqrt(dx * dx + dy * dy + dz * dz);
    if (!(d > 0)) return 0;
    var s = dy / d;
    return Math.asin(s > 1 ? 1 : (s < -1 ? -1 : s)) * DEG;
}
// the unit vector (raw coordinates) of a point of the sky: for placing things in a 3D scene
function direction(az, alt, out) {
    out = out || {};
    var a = az / DEG, h = alt / DEG, c = Math.cos(h);
    out.x = c * Math.sin(a);
    out.y = Math.sin(h);
    out.z = -c * Math.cos(a);
    return out;
}
// degrees between two points of the sky
function separation(az1, alt1, az2, alt2) {
    var a = direction(az1, alt1), b = direction(az2, alt2);
    var d = a.x * b.x + a.y * b.y + a.z * b.z;
    return Math.acos(d > 1 ? 1 : (d < -1 ? -1 : d)) * DEG;
}
var _winds = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"];
function compass(az) { return _winds[Math.round((((az % 360) + 360) % 360) / 22.5) % 16]; }

// ---------------------------------------------------------------------------------------------
// The skyline
// ---------------------------------------------------------------------------------------------
// setHorizon(state, h): the altitude of the skyline at every azimuth, against which the suns rise
// and set. h = a number (flat, that many degrees up), a function (azimuthDeg) -> degrees, or an
// array of altitudes at equal steps of azimuth starting at north and going east (any length; it
// is read with linear interpolation and wraps around). null = the flat horizon at 0.
// Changing it voids the crossings found so far in the look-ahead; they are found again.
function setHorizon(state, h) {
    if (h === null || h === undefined) state.horizon = null;
    else if (typeof h === "number") state.horizon = h === 0 ? null : { flat: h };
    else if (typeof h === "function") state.horizon = { fn: h };
    else state.horizon = { table: h, n: h.length };
    state.horizonChanged = true;
}
function horizonAt(state, az) {
    var h = state.horizon;
    if (!h) return 0;
    if (h.table) {
        var n = h.n, p = (((az % 360) + 360) % 360) / 360 * n, i = Math.floor(p), t = p - i;
        if (i >= n) { i = 0; t = 0; }
        var a = h.table[i], b = h.table[i + 1 < n ? i + 1 : 0];
        return a + (b - a) * t;
    }
    if (h.fn) return h.fn(az);
    return h.flat;
}

// ---------------------------------------------------------------------------------------------
// Angular size
// ---------------------------------------------------------------------------------------------
// The radius to draw, degrees, of sun i (0..2) at distance `dist`: its true angular radius
// asin(R / dist) up to cfg.kneeDeg; beyond, it keeps growing but levels off towards cfg.capDeg
// (smoothly, slope 1 at the knee); and it is never below cfg.floorDeg.
function _radius(cfg, i, dist) {
    var R = cfg.sunRadii[i] * SOLAR_RADIUS;
    var raw = dist > R ? Math.asin(R / dist) * DEG : 90;
    var knee = cfg.kneeDeg;
    if (raw > knee) {
        var span = cfg.capDeg - knee;
        raw = span > 0 ? knee + span * (1 - Math.exp(-(raw - knee) / span)) : knee;
    }
    return raw < cfg.floorDeg ? cfg.floorDeg : raw;
}
// the same with the details: { radius, rawRadius (the true one), point (0 = a disc of true size ..
// 1 = so far away that only the floor is left: draw a point of light) }
function angularRadius(cfg, i, dist, out) {
    out = out || {};
    var R = cfg.sunRadii[i] * SOLAR_RADIUS;
    var raw = dist > R ? Math.asin(R / dist) * DEG : 90;
    out.rawRadius = raw;
    out.radius = _radius(cfg, i, dist);
    out.point = raw < cfg.floorDeg ? 1 - raw / cfg.floorDeg : 0;
    return out;
}

// how far sun i, seen along (dx, dy, dz), is above the skyline: > 0 = (partly) visible
function _clearance(state, i, dx, dy, dz) {
    var d = Math.sqrt(dx * dx + dy * dy + dz * dz);
    if (!(d > 0)) return 90;
    var s = dy / d;
    var alt = Math.asin(s > 1 ? 1 : (s < -1 ? -1 : s)) * DEG;
    if (state.cfg.edge === "limb") alt += _radius(state.cfg, i, d);
    return state.horizon ? alt - horizonAt(state, azimuth(dx, dz)) : alt;
}

// ---------------------------------------------------------------------------------------------
// Paths
// ---------------------------------------------------------------------------------------------
// state.paths[i] holds points { step, az, alt, dist } in step order: the past as far back as
// cfg.historySteps and, with a look-ahead, the future as far as it has been computed. Read them with
//     var n = Sky.pathCount(state, i);
//     for (var k = Sky.pathIndex(state, i, fromStep); k < n; k++) { Sky.pathPoint(state, i, k, p); ... }
// pathIndex(state, i, step) = the first point later than `step` (so k < pathIndex(.., state.step) is
// where the sun has been, the rest where it is heading). Or without the calls: point k is at
// j = ((path.start + k) & path.mask) * 4 in path.buf: step, az, alt, dist.
function pathCount(state, i) { return state.paths[i].count; }
function pathPoint(state, i, k, out) {
    var p = state.paths[i], j = ((p.start + k) & p.mask) * 4;
    out = out || {};
    out.step = p.buf[j]; out.az = p.buf[j + 1]; out.alt = p.buf[j + 2]; out.dist = p.buf[j + 3];
    return out;
}
function pathIndex(state, i, step) {
    var p = state.paths[i], lo = 0, hi = p.count;
    while (lo < hi) {
        var mid = (lo + hi) >> 1;
        if (p.buf[((p.start + mid) & p.mask) * 4] <= step) lo = mid + 1; else hi = mid;
    }
    return lo;
}
function _pathPush(p, step, az, alt, dist) {
    if (p.count === p.cap) { p.start = (p.start + 1) & p.mask; p.count--; }
    var j = ((p.start + p.count) & p.mask) * 4;
    p.buf[j] = step; p.buf[j + 1] = az; p.buf[j + 2] = alt; p.buf[j + 3] = dist;
    p.count++;
}
function _pathCutAfter(p, step) {      // drops the points later than `step`
    while (p.count > 0 && p.buf[((p.start + p.count - 1) & p.mask) * 4] > step) p.count--;
}
function _pathCutBefore(p, step) {     // drops the points earlier than `step`
    while (p.count > 0 && p.buf[p.start * 4] < step) { p.start = (p.start + 1) & p.mask; p.count--; }
}

// seedHistory(state, trails, info): fills the past of the paths from the orbit view's trails, so
// the arcs are there on arrival instead of growing from nothing. trails = Sim.getTrails(true)
// (unrotated; every body has one whenever trails are on), info = Sim.trailSteps(). Call it once,
// right after newState() and before the first update(); it does nothing if a path has points.
function seedHistory(state, trails, info) {
    var cfg = state.cfg, n = cfg.suns.length, i, j;
    if (!trails || !info || !trails[cfg.planet]) return 0;
    for (i = 0; i < n; i++) if (state.paths[i].count > 0) return 0;
    var pp = trails[cfg.planet].points, made = 0;
    for (i = 0; i < n; i++) {
        var sp = trails[cfg.suns[i]] ? trails[cfg.suns[i]].points : null;
        if (!sp) continue;
        var len = Math.min(sp.length, pp.length), path = state.paths[i];
        for (j = 0; j < len; j++) {
            // both trails end at the same step; point j of `len` is (len - 1 - j) strides before it
            var step = info.head - info.stride * (len - 1 - j);
            if (step < info.epoch) { if (j > 0) continue; step = info.epoch; }
            var a = sp[sp.length - len + j], b = pp[pp.length - len + j];
            var dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z;
            var d = Math.sqrt(dx * dx + dy * dy + dz * dz);
            if (!(d > 0)) continue;
            _pathPush(path, step, azimuth(dx, dz), altitude(dx, dy, dz), d);
            made++;
        }
    }
    return made;
}

// ---------------------------------------------------------------------------------------------
// The scanner
// ---------------------------------------------------------------------------------------------
// One sample = the bodies' offsets from the centre of mass at one step: src[o + body * 3 + (0|1|2)].
// Samples are fed in step order. Between two of them the bodies are taken to move in a straight
// line -- which is how the picture interpolates between steps, so with a sample per step (the
// track) a crossing is found where the drawn sun crosses the drawn skyline.
function _feed(state, step, src, o) {
    var cfg = state.cfg, sc = state.scan, n = cfg.suns.length, p3 = o + cfg.planet * 3;
    var px = src[p3], py = src[p3 + 1], pz = src[p3 + 2];
    var hyst = cfg.hysteresisDeg, cosStep = Math.cos(cfg.pathStepDeg / DEG);
    for (var i = 0; i < n; i++) {
        var s3 = o + cfg.suns[i] * 3, i3 = i * 3;
        var dx = src[s3] - px, dy = src[s3 + 1] - py, dz = src[s3 + 2] - pz;
        var f = _clearance(state, i, dx, dy, dz);
        if (!sc.on) {
            sc.up[i] = f > 0;
            sc.candOn[i] = false;
        } else {
            var f0 = sc.f[i];
            if ((f0 > 0) !== (f > 0)) {
                // the skyline was crossed between the last sample and this one: where?
                var x0 = sc.v[i3], y0 = sc.v[i3 + 1], z0 = sc.v[i3 + 2];
                var lo = 0, hi = 1, rising = f > 0;
                for (var it = 0; it < 20; it++) {
                    var mid = 0.5 * (lo + hi);
                    var fm = _clearance(state, i, x0 + mid * (dx - x0), y0 + mid * (dy - y0), z0 + mid * (dz - z0));
                    if ((fm > 0) === rising) hi = mid; else lo = mid;
                }
                sc.candOn[i] = true;
                sc.candRise[i] = rising;
                sc.candStep[i] = sc.step + hi * (step - sc.step);
                sc.candAz[i] = azimuth(x0 + hi * (dx - x0), z0 + hi * (dz - z0));
            }
            if (!sc.up[i] && f > hyst) {
                sc.up[i] = true;
                _emit(state, "rise", i, sc.candOn[i] && sc.candRise[i] ? sc.candStep[i] : step, sc.candOn[i] && sc.candRise[i] ? sc.candAz[i] : azimuth(dx, dz));
                sc.candOn[i] = false;
            } else if (sc.up[i] && f < -hyst) {
                sc.up[i] = false;
                _emit(state, "set", i, sc.candOn[i] && !sc.candRise[i] ? sc.candStep[i] : step, sc.candOn[i] && !sc.candRise[i] ? sc.candAz[i] : azimuth(dx, dz));
                sc.candOn[i] = false;
            }
        }
        sc.v[i3] = dx; sc.v[i3 + 1] = dy; sc.v[i3 + 2] = dz;
        sc.f[i] = f;
        // path point: when the sun has moved far enough across the sky, or long enough has passed
        var d = Math.sqrt(dx * dx + dy * dy + dz * dz);
        if (d > 0) {
            var ux = dx / d, uy = dy / d, uz = dz / d, path = state.paths[i];
            if (!sc.on || path.count === 0 || step - sc.pathStep[i] >= cfg.pathGapSteps
                || ux * sc.u[i3] + uy * sc.u[i3 + 1] + uz * sc.u[i3 + 2] < cosStep) {
                if (path.count === 0 || step > path.buf[((path.start + path.count - 1) & path.mask) * 4]) {
                    _pathPush(path, step, azimuth(dx, dz), Math.asin(uy > 1 ? 1 : (uy < -1 ? -1 : uy)) * DEG, d);
                    sc.u[i3] = ux; sc.u[i3 + 1] = uy; sc.u[i3 + 2] = uz;
                    sc.pathStep[i] = step;
                }
            }
        }
    }
    sc.on = true;
    sc.step = step;
}

function _emit(state, type, i, step, az) {
    var ev = { id: ++state.seq, type: type, sun: i, step: step, az: az, alt: horizonAt(state, az) };
    var q = state.queue, k = q.length;
    while (k > 0 && q[k - 1].step > step) k--;
    q.splice(k, 0, ev);
}

// forget what was derived from samples later than `step`
function _dropFuture(state, step) {
    var q = state.queue, i;
    for (i = q.length - 1; i >= 0; i--) if (q[i].step > step) q.splice(i, 1);
    for (i = 0; i < state.paths.length; i++) _pathCutAfter(state.paths[i], step);
    state.scan.on = false;
}

// ---------------------------------------------------------------------------------------------
// The per-frame update
// ---------------------------------------------------------------------------------------------
function update(state, input) {
    var cfg = state.cfg, sc = state.scan, n = cfg.suns.length, i, s;
    var step = input.step, t = input.track || null, rel = input.rel;
    state.events.length = 0;
    state.rate = input.rate === undefined ? 1 : +input.rate;
    if (input.stepsPerSecond) state.stepsPerSecond = +input.stepsPerSecond;

    // a new system: nothing of the old sky is left
    if (state.epoch !== input.epoch) {
        if (state.epoch !== undefined) {
            state.queue.length = 0;
            for (i = 0; i < n; i++) { state.paths[i].start = 0; state.paths[i].count = 0; }
            sc.on = false;
            state.restarts++;
            state.events.push({ id: ++state.seq, type: "restart", sun: -1, step: step, az: 0, alt: 0 });
            state.quietUntil = -Infinity;
        }
        state.epoch = input.epoch;
        state.trackEpoch = t ? t.epoch : -1;
        state.trackSerial = t ? t.serial : -1;
        state.usingTrack = false;       // (re)attach below
    }
    if (state.horizonChanged) {         // crossings in the look-ahead were judged against the old skyline
        state.horizonChanged = false;
        _dropFuture(state, step);
        if (t) state.usingTrack = false;
    }

    if (t) {
        var from;
        if (!state.usingTrack || t.epoch !== state.trackEpoch || sc.step < t.first - 1 || sc.step > t.last) {
            // attach: read the ring from where our own samples end, or from its start
            _dropFuture(state, step);
            from = Math.max(t.first, Math.min(Math.floor(step), t.last));
            // what lies before `step` in the ring is history, not news
            state.quietUntil = Math.max(state.quietUntil, step);
            sc.on = false;
            _feed(state, from, t.data, (from & t.mask) * 12);
            state.usingTrack = true;
            state.trackEpoch = t.epoch;
            state.trackSerial = t.serial;
        } else if (t.serial !== state.trackSerial) {
            // the look-ahead was withdrawn (a property change, a desync): what we took from it goes too
            state.trackSerial = t.serial;
            from = Math.max(t.first, Math.min(Math.floor(step), t.last));
            _dropFuture(state, from);
            _feed(state, from, t.data, (from & t.mask) * 12);
        }
        var end = Math.min(t.last, sc.step + cfg.scanPerUpdate), data = t.data, mask = t.mask;
        for (s = sc.step + 1; s <= end; s++) _feed(state, s, data, (s & mask) * 12);
        state.ending = (t.escapeStep >= 0 && t.escapeStep > step) ? { step: t.escapeStep } : null;
    } else {
        if (state.usingTrack) { state.usingTrack = false; _dropFuture(state, step); }
        state.ending = null;
        if (rel && (!sc.on || step > sc.step)) {
            var tmp = state._tmp;
            for (i = 0; i < 4 && i < rel.length; i++) { tmp[i * 3] = rel[i].x; tmp[i * 3 + 1] = rel[i].y; tmp[i * 3 + 2] = rel[i].z; }
            _feed(state, step, tmp, 0);
        }
    }
    state.step = step;

    // crossings that have come due
    var q = state.queue;
    while (q.length > 0 && q[0].step <= step) {
        var ev = q.shift();
        if (ev.step > state.quietUntil) state.events.push(ev);
        state.log.unshift(ev);
    }
    if (state.log.length > cfg.logSize) state.log.length = cfg.logSize;

    // the suns now. A crossing later than the system's end is not announced: the restart that
    // follows a body's escape (a second later on the wall clock) will most likely come first.
    // It stays queued, and is delivered like any other if the system lives to see it.
    var lastStep = state.ending ? state.ending.step : Infinity;
    for (i = 0; i < n; i++) state.suns[i].next = null;
    state.next = null;
    for (i = 0; i < q.length && q[i].step <= lastStep; i++) {
        var sun = state.suns[q[i].sun];
        if (!sun.next) sun.next = q[i];
        if (!state.next) state.next = q[i];
    }
    if (rel && rel.length > cfg.planet) {
        var pl = rel[cfg.planet];
        for (i = 0; i < n; i++) {
            var b = rel[cfg.suns[i]], o = state.suns[i];
            var dx = b.x - pl.x, dy = b.y - pl.y, dz = b.z - pl.z;
            var d = Math.sqrt(dx * dx + dy * dy + dz * dz);
            o.dist = d;
            if (d > 0) { o.x = dx / d; o.y = dy / d; o.z = dz / d; }
            o.az = azimuth(dx, dz);
            o.alt = altitude(dx, dy, dz);
            angularRadius(cfg, i, d, o);
            o.clear = _clearance(state, i, dx, dy, dz);
            o.up = o.clear > 0;
        }
    }
    // the past fades out
    for (i = 0; i < n; i++) _pathCutBefore(state.paths[i], step - cfg.historySteps);

    _era(state, input);
    return state;
}

// seconds(state, step): wall-clock seconds until `step` at the speed of the last update
// (negative = that long ago; Infinity while paused). For the countdowns: seconds(state, sun.next.step).
function seconds(state, step) {
    var per = state.stepsPerSecond * state.rate;
    if (!(per > 0)) return step > state.step ? Infinity : (step < state.step ? -Infinity : 0);
    return (step - state.step) / per;
}
// the same distance in the HUD's "Years" (which do not depend on the speed)
function hudYears(state, step) { return (step - state.step) / state.cfg.hudYearSteps; }
// age(state, step): 0 (now) .. 1 (as old as the paths go back), for fading the arc
function age(state, step) {
    var a = (state.step - step) / state.cfg.historySteps;
    return a < 0 ? 0 : (a > 1 ? 1 : a);
}

// ---------------------------------------------------------------------------------------------
// Era inputs
// ---------------------------------------------------------------------------------------------
function _smooth(t) { t = t < 0 ? 0 : (t > 1 ? 1 : t); return t * t * (3 - 2 * t); }
// What the sky and the ground can react to, from the distances and the HUD's own state
// (input.shared = Sim.getShared(), where the HUD keeps the temperature; input.hudCfg = the HUD
// state's cfg, where its thresholds are -- the same numbers its era line and its log use):
//   per sun:  giant 0..1  (0 beyond twice the "sun overhead" distance, 1 inside half of it)
//             far   0..1  (1 beyond the "flying star" distance, 0 inside three quarters of it)
//             flux        light received from it, in solar constants (the HUD's temperature model)
//   era.name          "giant" | "flying" | "stable" | "chaotic": the HUD's era line, by its rules
//   era.giantCount    suns inside the "sun overhead" distance (1 = Giant, 2 = Dual-, 3 = Tri-Solar Day)
//   era.flyingCount   suns beyond the "flying star" distance while it is cold enough (the HUD's rule)
//   era.giant         the largest `giant` of the three
//   era.flying        0..1: how far all three suns are (the smallest `far`), times how cold it is
//   era.temperature   degrees C as the HUD shows it (null before its first frame)
//   era.heat          0 at the top of the stable range .. 1 at the temperature that ends a civilization
//   era.frost         0 at the bottom of the stable range .. 1 at the cold that ends one
//   era.flux          light from all three suns; era.daylight: from those above the skyline
//   era.nearest       index of the nearest sun, era.nearestDist its distance
function _era(state, input) {
    var cfg = state.cfg, e = state.era, hc = input.hudCfg || cfg, sh = input.shared || null, n = cfg.suns.length, i;
    function num(key) { var v = hc[key]; return typeof v === "number" ? v : cfg[key]; }
    var near = num("lingkongDistance"), far = num("feixingDistance"), farTemp = num("feixingTemp");
    var lo = num("stableLowTemp"), hi = num("stableHighTemp"), killLo = num("lowTempDestruction"), killHi = num("highTempDestruction");
    var lum = [typeof hc.sL1 === "number" ? hc.sL1 : cfg.luminosity[0], typeof hc.sL2 === "number" ? hc.sL2 : cfg.luminosity[1], typeof hc.sL3 === "number" ? hc.sL3 : cfg.luminosity[2]];
    var auPerUnit = 1e12 / num("k_temp_dist") / 1.496e11;
    var tem = sh ? parseFloat(sh.tem) : NaN;          // the HUD writes it as a string
    e.temperature = tem === tem ? tem : null;
    var cold = e.temperature !== null && tem < farTemp;
    e.giant = 0; e.giantCount = 0; e.flyingCount = 0; e.flux = 0; e.daylight = 0; e.nearest = -1; e.nearestDist = Infinity;
    var allFar = 1;
    for (i = 0; i < n; i++) {
        var s = state.suns[i], d = s.dist;
        s.giant = _smooth((2 * near - d) / (1.5 * near));
        s.far = _smooth((d - 0.75 * far) / (0.25 * far));
        var dAU = Math.max(d, 0.01) * auPerUnit;
        s.flux = (lum[i] !== undefined ? lum[i] : 1) / (dAU * dAU);
        if (s.giant > e.giant) e.giant = s.giant;
        if (s.far < allFar) allFar = s.far;
        if (d < near) e.giantCount++;
        if (cold && d > far) e.flyingCount++;
        e.flux += s.flux;
        if (s.up) e.daylight += s.flux;
        if (d < e.nearestDist) { e.nearestDist = d; e.nearest = i; }
    }
    e.heat = e.temperature === null ? 0 : _smooth((tem - hi) / (killHi - hi));
    e.frost = e.temperature === null ? 0 : _smooth((lo - tem) / (lo - killLo));
    e.flying = allFar * (e.temperature === null ? 0 : _smooth((lo - tem) / (lo - farTemp)));
    e.name = e.giantCount > 0 ? "giant" : (e.flyingCount > 0 ? "flying" : (e.temperature !== null && tem >= lo && tem <= hi ? "stable" : "chaotic"));
    return e;
}
