// Cosmos.qml's time-dependent parts, as pure functions (the same inputs give the same outputs,
// so they are deterministic and testable headless):
//   * the book's flicker. In the novel the cosmic background radiation flickers, visibly, in a
//     countdown's rhythm. Here it is an easter egg: about once every 5 minutes of lock time (the
//     first after about 5) the whole background's brightness pulses for 6 to 10 s.
//   * step(): one tick of the sky's state (exposure adaptation, the flicker and its gate).
.pragma library

// 0..1 from an integer and a seed (a small integer hash, the same on every engine)
function hash(n, seed) {
    let h = (Math.imul(n | 0, 0x27d4eb2d) ^ Math.imul((seed * 1000) | 0, 0x165667b1)) >>> 0;
    h = Math.imul(h ^ (h >>> 15), 0x85ebca6b) >>> 0;
    h = Math.imul(h ^ (h >>> 13), 0xc2b2ae35) >>> 0;
    return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
}

// Event k (k = 0, 1, ...): { start, dur } in lock seconds. Event k starts at every * (k + 1),
// moved by up to a fifth of `every` either way, and lasts 6 to 10 s: so the gaps run from 0.6 to
// 1.4 times `every` and events never overlap.
function event(k, seed, every) {
    const e = every > 0 ? every : 300;
    return { start: e * (k + 1) + e * 0.4 * (hash(2 * k, seed) - 0.5), dur: 6 + 4 * hash(2 * k + 1, seed) };
}

// the event running at lock time t, { k, start, dur, tau }, or null; looks at three events at most
function current(t, seed, every) {
    const e = every > 0 ? every : 300;
    const k0 = Math.round(t / e) - 1;
    for (let k = Math.max(0, k0 - 1); k <= k0 + 1; k++) {
        const ev = event(k, seed, e);
        if (t >= ev.start && t < ev.start + ev.dur) return { k: k, start: ev.start, dur: ev.dur, tau: t - ev.start };
    }
    return null;
}

function smooth(a, b, x) { const s = Math.min(1, Math.max(0, (x - a) / (b - a))); return s * s * (3 - 2 * s); }

// The shape of one event, tau seconds into it (of dur), as { mult, glow }: the background's
// brightness multiplier and a faint glow of its own (0..1). amp: the swing at its peak. kind:
//   "countdown"  pulses that come closer and closer together, then stop (the default)
//   "swell"      slow, irregular breathing of the whole background
//   "glow"       the countdown's rhythm, but the background itself glows (the 3K radiation) more than it brightens
function shape(kind, tau, dur, k, seed, amp) {
    const a = amp === undefined ? 0.22 : amp;
    const env = smooth(0, 1.2, tau) * (1 - smooth(dur - 1.5, dur, tau));
    if (kind === "swell") {
        // three slow waves of random phase, rectified, so the rhythm never quite repeats
        const ph = [hash(9 * k + 1, seed), hash(9 * k + 2, seed), hash(9 * k + 4, seed)];
        const w = 0.5 * Math.sin(2 * Math.PI * (0.42 * tau + ph[0])) + 0.3 * Math.sin(2 * Math.PI * (0.71 * tau + ph[1]))
                + 0.2 * Math.sin(2 * Math.PI * (1.13 * tau + ph[2]));
        return { mult: 1 + a * env * (0.35 + 0.65 * Math.max(0, w)), glow: 0 };
    }
    // pulse times: gaps shrinking from about 1.5 s by 0.82 each, a fast rise and a slower fall
    let p = 0, t0 = 0.6, gap = 1.5 + 0.3 * hash(7 * k + 3, seed);
    for (let i = 0; i < 14 && t0 < dur - 1.0; i++) {
        const x = tau - t0;
        if (x > -0.12) p = Math.max(p, x < 0 ? 1 + x / 0.12 : Math.exp(-x / (0.25 + 0.2 * gap)));
        t0 += gap; gap = Math.max(0.28, gap * 0.82);
    }
    const v = env * p;
    return kind === "glow" ? { mult: 1 + 0.35 * a * v, glow: v } : { mult: 1 + a * v, glow: 0 };
}

// One tick of the sky's state, dt wall seconds long. s = { adapted, gate, panel, skip } (the state
// after the last tick); p = { exposure, adaptSeconds, quiet, panelUp, lockTime, on, kind, amp, seed, every }.
// Returns the new state plus { mult, glow }, the flicker now.
//   * adapted follows exposure, about all the way in adaptSeconds (an eye adapting)
//   * gate follows !quiet in about 0.3 s: a flicker caught by the login panel or the dive fades out
//   * an event that begins while it must be quiet is skipped, not put off
//   * panel follows panelUp in about 0.5 s (the login panel's own fade: the sky dims under it)
function step(s, p, dt) {
    const d = dt > 0 ? Math.min(dt, 1) : 0;
    const o = { adapted: s.adapted, gate: s.gate, panel: s.panel, skip: s.skip, mult: 1, glow: 0 };
    o.adapted += (p.exposure - o.adapted) * (1 - Math.exp(-3 * d / (p.adaptSeconds > 0 ? p.adaptSeconds : 1.5)));
    o.gate += ((p.quiet ? 0 : 1) - o.gate) * (1 - Math.exp(-d / 0.1));
    o.panel += ((p.panelUp ? 1 : 0) - o.panel) * (1 - Math.exp(-d / 0.17));
    // settle exactly once close, so a sky at rest stops changing (and stops asking for redraws)
    if (Math.abs(o.adapted - p.exposure) < 1e-4) o.adapted = p.exposure;
    if (Math.abs(o.gate - (p.quiet ? 0 : 1)) < 1e-4) o.gate = p.quiet ? 0 : 1;
    if (Math.abs(o.panel - (p.panelUp ? 1 : 0)) < 1e-4) o.panel = p.panelUp ? 1 : 0;
    const e = p.on ? current(p.lockTime, p.seed, p.every) : null;
    if (e && p.quiet && e.k !== o.skip && e.tau <= Math.max(d, 0.05) + 0.05) o.skip = e.k;
    if (e && e.k !== o.skip) {
        const f = shape(p.kind, e.tau, e.dur, e.k, p.seed, p.amp);
        o.mult = 1 + (f.mult - 1) * o.gate;
        o.glow = f.glow * o.gate;
    }
    return o;
}

// A quad facing the middle of the sky sphere at direction d (unit): its rotation, as a quaternion
// taking +z (the quad's normal) to -d.
function facing(d) {
    const tx = -d.x, ty = -d.y, tz = -d.z;
    const c = tz;                                   // dot((0,0,1), t)
    if (c < -0.9999) return Qt.quaternion(0, 0, 1, 0);
    const w = Math.sqrt((1 + c) / 2), s = 1 / (2 * w);
    return Qt.quaternion(w, -ty * s, tx * s, 0);
}
