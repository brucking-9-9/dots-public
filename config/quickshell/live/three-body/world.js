.pragma library
.import "hud.js" as Hud
// The living world's arithmetic (LivingWorld.qml draws it, world.frag shades it): what the
// planet's surface is like at a temperature, how fast it gets there, how bright the three
// suns are on it, and the noise its ground and clouds are made of. Pure functions.
// Shared, except the four version blocks in the climate section (see world/CONTRACT.md).

function clamp(x, a, b) { return x < a ? a : (x > b ? b : x); }
function mix(a, b, t) { return a + (b - a) * t; }
// 0 at a, 1 at b, smooth in between; a may be the larger one
function ramp(a, b, x) { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }

// ── what the HUD says ────────────────────────────────────────────────────
// The world never invents a threshold or a constant of its own where the HUD has one: they come
// from the HUD's config (hud.js defaultConfig(), the HUD state's cfg), the one source.
// anchors(cfg): the temperatures the HUD's era line, state line and log turn on, degrees C
//   lowDeath, highDeath    a civilization dies below / above these          (lowTempDestruction, highTempDestruction)
//   stableLow, stableHigh  the "Stable Era" range                           (stableLowTemp, stableHighTemp)
//   mid                    the middle of that range
//   flyingTemp             "Flying Star" eras only below this               (feixingTemp)
//   dryLow, dryHigh        "State : Rehydration" inside, "Dehydration" outside (hydrationLowTemp, hydrationHighTemp)
function anchors(cfg) {
    const d = Hud.defaultConfig(), c = cfg || {};
    const n = k => typeof c[k] === "number" ? c[k] : d[k];
    const a = {
        lowDeath: n("lowTempDestruction"), highDeath: n("highTempDestruction"),
        stableLow: n("stableLowTemp"), stableHigh: n("stableHighTemp"),
        flyingTemp: n("feixingTemp"), dryLow: n("hydrationLowTemp"), dryHigh: n("hydrationHighTemp")
    };
    a.mid = (a.stableLow + a.stableHigh) / 2;
    return a;
}
// The HUD's light model (hud.js temValueText, sky.js era.flux): each sun's luminosity (sL1..sL3) over its distance in
// AU squared, with 1 unit = 1e12 m / k_temp_dist; never nearer than 0.01 units. Solar constants.
function sunFlux(cfg, i, d) {
    const dc = Hud.defaultConfig(), c = cfg || {};
    const lum = c["sL" + (i + 1)], k = c.k_temp_dist;
    const au = Math.max(d, 0.01) * 1e12 / (typeof k === "number" ? k : dc.k_temp_dist) / 1.496e11;
    return (typeof lum === "number" ? lum : dc["sL" + (i + 1)]) / (au * au);
}
// lore(shared, cfg): what the HUD knows about the planet, for the world's inputs (LivingWorld.qml).
// shared = the simulation's shared object (SimDriver.hudShared), cfg = the HUD's config (SimDriver.hudState.cfg).
//   temperature   degrees C without the HUD's +-10 swing (shared.temSteady; the swung shared.tem if missing)
//   hydrated      "Rehydration" by the steady temperature (so it does not flicker)
//   hudHydrated   what the HUD's state line itself says (hud.js hydrationText(): the swung shared.tem, +-10 degrees
//                 over ~6 s): "Rehydration" true, "Dehydration" false. The city lights need both
//   civilized     a civilization lives (shared.civilizationAlive)
//   civCount      the number of the current (or next) civilization, 1, 2, ...
//   civAge        years the current one has lived (0 when none)
//   civCause      how the last one ended, as the log says it ("" before the first end)
//   civLastAge    years the last one lived
function lore(shared, cfg) {
    const sh = shared || {}, a = anchors(cfg);
    let T = typeof sh.temSteady === "number" ? sh.temSteady : parseFloat(sh.tem);
    if (!isFinite(T)) T = -20;
    const recs = sh.civilizationRecords || [], last = recs.length ? recs[recs.length - 1] : null;
    const alive = sh.civilizationAlive === true;
    const year = typeof sh.xntime === "number" ? Math.floor(sh.xntime) : 0;
    const hudTem = typeof sh.tem === "number" ? sh.tem : Number(sh.tem);      // a string on the HUD (relational compare: ToNumber)
    return {
        temperature: T,
        hydrated: T >= a.dryLow && T <= a.dryHigh,
        hudHydrated: hudTem <= a.dryHigh && hudTem >= a.dryLow,      // as hydrationText compares (NaN: "Dehydration")
        civilized: alive,
        civCount: typeof sh.civilizationCount === "number" ? sh.civilizationCount : 1,
        civAge: alive && typeof sh.civilizationStartTime === "number" ? Math.max(0, year - sh.civilizationStartTime) : 0,
        civCause: last && last.destructionEvent ? String(last.destructionEvent) : "",
        civLastAge: typeof sh.lastCivilizationLifespan === "number" ? sh.lastCivilizationLifespan : 0
    };
}

// ── the climate ──────────────────────────────────────────────────────────
// What the surface tends towards at T degrees Celsius, and how fast it gets there. Each of the
// four versions has its own block below (`==== NAME begin ====` .. `end`): the weights it owns,
// their pace, and anything else it keeps from frame to frame. The shared part composes them.
//
// A version's block has
//   NAMETargets(T, ctx)        its target weights at T (an object; see ctx below). Keys listed in
//                              its PACE are kept in the climate and followed; other keys are only
//                              ingredients of the shared composites (sea, cloud).
//   NAME_PACE                  { key: [seconds rising, seconds falling] }: how fast each key follows
//                              its target (on the time the world is given: simulated time). The picture
//                              must never contradict the HUD's number for more than about a second of
//                              wall time at 1x (world/h/pace.sh measures it on the simulation): keep
//                              both under 1 s. A slower memory of an event belongs in NAMEStep, and
//                              must not show what the HUD denies.
//   NAMEStep(c, T, ctx, dt)    after the keys followed their targets: anything else it keeps in c
//                              (prefix its own fields with its name), dt as in advance()
// ctx, the same for every version:
//   a           anchors(): the HUD's temperatures. Express every threshold through these, never as a bare number.
//   hydrated, hudHydrated, civilized, civCount, civAge, civCause, civLastAge    lore() (the HUD's state line and civilization log)
//   season      -1..1: how much warmer the north is than the south now (see seasonStep; the south has -season)
//   flux        the light of the three suns at the planet, solar constants (the HUD's model)
// Everything here runs on the time the world is given (simulated seconds), never the wall clock.

// ==== HABITABLE begin ====
//   life      green on the land: from the flying-star cold to just inside the stable range, and away again
//             from 15 over the middle of the stable range to 15 over the HUD's dry limit, where the seas start to
//             boil (BURNING's boil): the living look is gone by then
//   capMelt   the polar caps (and the snow on the heights) melting in the heat: 0 = caps as at the middle of the
//             stable range (where FROZEN's sheets take over going colder), 1 = gone (10 degrees over the stable range)
//   habTemp   how warm the climate is, for the land's belts, the snowline and the weather (world.frag): 0 at the
//             cold that ends a civilization, 1 at 15 over the HUD's dry limit (LivingWorld.qml maps it for the shader)
//   seaBase, cloudBase: the stable-era sea (full) and sky (half clouded), for the composites
function habitableHot(a) { return a.dryHigh + 15; }
function habitableTargets(T, ctx) {
    const a = ctx.a, hot = habitableHot(a);
    return {
        life: ramp(a.flyingTemp, a.stableLow + 20, T) * (1 - ramp(a.mid + 15, hot, T)),
        capMelt: clamp((T - a.mid) / (a.stableHigh + 10 - a.mid), 0, 1),
        habTemp: clamp((T - a.lowDeath) / (hot - a.lowDeath), 0, 1),
        seaBase: 1,
        cloudBase: 0.5
    };
}
var HABITABLE_PACE = { life: [0.7, 0.5], capMelt: [0.5, 0.7], habTemp: [0.5, 0.5] };
function habitableStep(c, T, ctx, dt) {}
// the temperature the (paced) habTemp weight h stands for, degrees C
function habitableTempOf(h, a) { return a.lowDeath + h * (habitableHot(a) - a.lowDeath); }
// habitableWarmth(habTemp, cfg): habTemp as world.frag's habTemp wants it: 0 at the middle of the stable range, 1 at 15
// over the dry limit (where the seas start to boil). Below the middle it counts in the cold's own span, from there down
// to the cold that ends a civilization, at the same rate as the HUD's default config does (so with the defaults it is
// one straight scale, -1.39 at that cold): every cold threshold of world.frag on this scale (the snowline, the land's
// cold belts) moves with lowDeath, the warm ones with the dry limit.
function habitableWarmth(h, cfg) {
    const a = anchors(cfg), T = habitableTempOf(h, a);
    if (T >= a.mid) return (T - a.mid) / (habitableHot(a) - a.mid);
    const d = anchors(null), k = (d.mid - d.lowDeath) / (habitableHot(d) - d.mid);
    return (T - a.mid) / (a.mid - a.lowDeath) * k;
}
// habitableCold(habTemp, cfg): what is left of the weather's order in the deep cold: 1 down to the flying-star cold,
// 0 at the cold that ends a civilization (the storms and the finest cloud octave fade out in between: a frozen world's
// thin sky)
function habitableCold(h, cfg) {
    const a = anchors(cfg);
    return ramp(a.lowDeath, a.flyingTemp, habitableTempOf(h, a));
}
// ==== HABITABLE end ====

// ==== BURNING begin ====
// The stages of a close pass (with the HUD's defaults): hot 70..120 C, boiling 120..240, scorched 240..400,
// molten from about 300 up (the first rifts glow), whole plains of it by 1000.
//   burnHot   the hot stage: the land bleached pale, from the HUD's dry limit to 50 over it (70 .. 120 C)
//   burnSteam the look of the steam off the boiling seas (world.frag draws it over the seas and in the air): from
//             the dry limit, gone again past the deadly heat, after the seas (70 .. 260 C)
//   burnt     the land scorched dark: from 60 under to 120 over the heat that ends a civilization (140 .. 320 C)
//   lava      glowing rifts, then cracks, then whole plains: from 60 over that heat to 780 over it (260 .. 980 C)
//   boil      how much of the sea has boiled away: from 15 over the HUD's dry limit to 30 under its deadly heat
//             (85 .. 170 C), for the sea composite. BURNING owns the drying of the seas.
//   steam, cloudSteam, cloudTorn: for the cloud composite: a little more weather while the seas boil (the steam
//             itself is burnSteam's), the cloud torn thin when scorched
// Memories, kept in burningStep (not PACE keys: an aftermath, never what the HUD denies; a new system has none):
//   burnRefill what is still gone of the sea after a pass; it follows boil up at once and lets go over several
//             seconds, so the basins refill slowly (half in ~2.5 s, 90 % in ~6.6 s). The sea composite takes the
//             larger of the two.
//   burnScar  the scorch: follows burnt (or lava, the larger) up at once and fades back over a few seconds after a pass
//   burnFlow  where lava flowed: follows lava up at once and lets go slowly, so the flows stay as black crust
//             for a while once they stop glowing (the glow is lava's alone)
function burningTargets(T, ctx) {
    const a = ctx.a;
    const steam = ramp(a.dryHigh, a.dryHigh + 40, T) * (1 - ramp(a.highDeath - 20, a.highDeath + 60, T));
    return {
        burnHot: ramp(a.dryHigh, a.dryHigh + 50, T),
        burnSteam: steam,
        burnt: ramp(a.highDeath - 60, a.highDeath + 120, T),
        lava: ramp(a.highDeath + 60, a.highDeath + 780, T),
        boil: ramp(a.dryHigh + 15, a.highDeath - 30, T),
        steam: steam,
        cloudSteam: 0.62,
        cloudTorn: 0.85 * ramp(a.highDeath + 20, a.highDeath + 160, T)
    };
}
var BURNING_PACE = { burnHot: [0.3, 0.5], burnSteam: [0.3, 0.4], burnt: [0.2, 0.7], lava: [0.2, 0.6] };
var BURN_REFILL = [0.15, 2.5];           // seconds: the memory catching up with boil, and letting go (about 8 s to refill)
var BURN_SCAR = 2.0;                     // seconds: the scorch fading back after a pass (90 % in ~4.6 s)
var BURN_FLOW = 1.5;                     // seconds: the black crust of the flows fading back (90 % in ~3.5 s)
// up with the weight at once (it already follows the HUD at its PACE), down over tau seconds; a trace is let go
// entirely (world.frag branches on these: a state with none of it pays nothing)
function burnKeep(mem, x, dt, tau) {
    const m = x >= mem ? x : x + (mem - x) * Math.exp(-dt / tau);
    return m < 0.002 ? 0 : m;
}
function burningStep(c, T, ctx, dt) {
    const boil = burningTargets(T, ctx).boil, scorch = Math.max(c.burnt, c.lava);       // lava scorches too
    if (dt < 0 || typeof c.burnRefill !== "number") { c.burnRefill = boil; c.burnScar = scorch; c.burnFlow = c.lava; return; }
    if (dt > 0) {
        c.burnRefill += (boil - c.burnRefill) * (1 - Math.exp(-dt / (boil > c.burnRefill ? BURN_REFILL[0] : BURN_REFILL[1])));
        c.burnScar = burnKeep(c.burnScar, scorch, dt, BURN_SCAR);
        c.burnFlow = burnKeep(c.burnFlow, c.lava, dt, BURN_FLOW);
    }
}
// ==== BURNING end ====

// ==== FROZEN begin ====
//   frost     how far the ice reaches, 0 = no more than the polar caps .. 1 = frozen over, land and sea; the ice
//             line moves with it in proportion (LivingWorld.qml sheetLine). Barely from the middle of the stable
//             range to the HUD's dry limit (the caps grown a little, light snow on high ground: the HUD still says
//             Rehydration), then from that limit fast down to the cold that ends a civilization, fastest at first (the
//             land half white at once, sea ice spreading from the poles and coasts: at -62 C a third of the way, the
//             ice down to about 22 degrees of latitude): frozen over there.
//   frozenDeep  the deep freeze below the deadly cold: 0 there .. 1 half way down to absolute zero (a hard,
//             dim world, the sea ice thick and white, almost no cloud)
//   cold, cloudCold: how cold for the cloud composite, and the sparse sky of a frozen world (all but gone in the deep
//             freeze); world.frag thins what is left to a veil
var FROZEN_ABS_ZERO = -273.15;           // degrees C: physics, not a HUD threshold (the HUD's floor is just above it)
function frozenTargets(T, ctx) {
    const a = ctx.a, cold = ramp(a.mid, a.lowDeath, T);
    const deep = ramp(a.lowDeath, (a.lowDeath + FROZEN_ABS_ZERO) / 2, T);
    return {
        frost: 0.04 * ramp(a.mid, a.dryLow, T) + 0.96 * Math.pow(ramp(a.dryLow, a.lowDeath, T), 0.6),
        frozenDeep: deep,
        cold: cold,
        cloudCold: 0.24 * (1 - 0.85 * deep)
    };
}
var FROZEN_PACE = { frost: [0.7, 0.5], frozenDeep: [0.7, 0.7] };
//   frozenMelt (kept in frozenStep, not a PACE key): the thaw just after a warming, 0..1: it rises while the ice
//             is behind its target on the way out (frost above what the temperature says), only once it is milder
//             than the flying-star cold (none at all there, full from the HUD's dry limit up), and lets go over a
//             few seconds (at once below the flying-star cold). The sea ice that is left thins, the snow greys and
//             melt ponds open; it never adds ice.
var FROZEN_MELT = [0.15, 2.0, 0.2];     // seconds: catching up with a warming, letting go, letting go in the deep cold
function frozenStep(c, T, ctx, dt) {
    const a = ctx.a, mild = ramp(a.flyingTemp, a.dryLow, T);
    const warming = clamp((c.frost - frozenTargets(T, ctx).frost) * 6, 0, 1) * mild;
    if (dt < 0 || typeof c.frozenMelt !== "number") { c.frozenMelt = 0; return; }
    if (dt > 0) {
        const tau = warming > c.frozenMelt ? FROZEN_MELT[0] : (mild > 0 ? FROZEN_MELT[1] : FROZEN_MELT[2]);
        c.frozenMelt += (warming - c.frozenMelt) * (1 - Math.exp(-dt / tau));
    }
}
// ==== FROZEN end ====

// ==== CIVILIZATION begin ====
//   lights    the gate: towns on the night side while the HUD reports a civilization and "Rehydration", by the steady
//             temperature AND on the HUD's own state line (lore().hudHydrated: the swung number). It falls within a
//             second of "Dehydration" or of the civilization's end (the rule: CONTRACT.md 5), and as it falls the shader
//             puts the cities out in a wave (each place at its own moment, 0.2 .. 0.65 s into the fall)
//   civCold   how cold it is for them: 0 from the middle of the stable range up, 1 at the HUD's dehydration cold (where the
//             lights are out anyway). People keep away from the poles and the ice, further as it cools (never on ice)
// Memories kept in civilizationStep (not PACE keys; the city lights are all multiplied by `lights`, so none can show a
// light the HUD denies):
//   civGrow   how far the settlements have spread with the civilization's age: 0.12 at its birth (a few lights) .. ~1
//             after a long life (half way at 90 years; the HUD counts a year a second at 1x). It only grows while the
//             civilization lives, and starts again in the dark
//   civRelit  0..1 how far the cities are lit again since the lights came back (after a dehydration, or at a birth):
//             a few cores at 0, all of them at 1, ~6 s to 90 %. Back to 0 once the lights are out
//   civShown  the number of the civilization whose cities are drawn (each founds its own): it follows the HUD's count
//             only in the dark and after its death's flare, so a dying civilization never turns into the next one's
//             pattern on screen
//   civMode   how the city lights went out last (latched when the gate closes): 0 dehydration (region by region), 1 heat
//             (bands across the brightest sun), 2 cold (from the poles), 3 a tear or a collision (bands across that
//             star), 4 an escape (cluster by cluster).  civStar: the star of mode 3 (0..2), else -1.  civOn: the gate's target
//   civBoom   the death itself, its own weight (not city light): seconds since the HUD's log recorded the civilization's
//             end, -1 when none (after CIV_BOOM_END). Whether the lights were on or long out by then (a dehydration
//             always comes first at the deadly heat and cold), a flare front sweeps over the land where its cities
//             were, in the cause's order: civBoomMode, civBoomStar (as civMode, civStar), latched at the death
function civilizationTargets(T, ctx) {
    return { lights: ctx.civilized && ctx.hydrated && ctx.hudHydrated ? 1 : 0, civCold: ramp(ctx.a.mid, ctx.a.dryLow, T) };
}
var CIVILIZATION_PACE = { lights: [0.8, 0.15], civCold: [0.5, 0.4] };
var CIV_RELIT = 2.5;                    // seconds: the cities coming back after the lights do (90 % in ~6 s)
var CIV_GROW = 1.0;                     // seconds: the spread following the age (smooths the whole years)
// below this the lights are all out: the shader's wave ends 0.65 s into the gate's fall, at lights = exp(-0.65 / fall)
// (world.frag: every place has p <= 1 there)
var CIV_DARK = Math.exp(-0.65 / CIVILIZATION_PACE.lights[1]);
var CIV_BOOM_END = 0.9;                 // seconds: the death's flare front (0.2 .. 0.65 s, each place's flash ~0.25 s)
function civGrowth(age) { const y = Math.max(0, age || 0); return 0.12 + 0.88 * y / (y + 90); }
// how the last one ended, from the log's words (English or Chinese, hud.js): { mode, star }
function civEnding(ctx) {
    if (ctx.civilized) return { mode: 0, star: -1 };
    const s = String(ctx.civCause || ""), n = /(?:Star|恒星)\s*([123])/.exec(s), star = n ? Number(n[1]) - 1 : -1;
    if (/Tear|撕裂|collided|相撞/.test(s)) return { mode: 3, star: star };
    if (/High Temp|高温|Overhead|凌空/.test(s)) return { mode: 1, star: -1 };
    if (/Low Temp|低温|Flying|飞星/.test(s)) return { mode: 2, star: -1 };
    if (/Escape|逃逸/.test(s)) return { mode: 4, star: -1 };
    return { mode: 0, star: -1 };
}
function civilizationStep(c, T, ctx, dt) {
    const on = civilizationTargets(T, ctx).lights, grow = civGrowth(ctx.civilized ? ctx.civAge : 0);
    if (dt < 0 || typeof c.civGrow !== "number") {     // a new system: settled at once
        const e = civEnding(ctx);
        c.civGrow = grow; c.civRelit = on; c.civShown = ctx.civCount; c.civOn = on; c.civMode = e.mode; c.civStar = e.star;
        c.civAlive = ctx.civilized ? 1 : 0; c.civBoom = -1; c.civBoomMode = 0; c.civBoomStar = -1;
        return;
    }
    if (dt === 0) return;
    if (on !== c.civOn) {
        if (!on) { const e = civEnding(ctx); c.civMode = e.mode; c.civStar = e.star; }
        c.civOn = on;
    }
    // the death: the flare starts now (the HUD's log has just recorded it), whatever the lights are doing
    if (c.civAlive && !ctx.civilized) { const e = civEnding(ctx); c.civBoom = 0; c.civBoomMode = e.mode; c.civBoomStar = e.star; }
    else if (c.civBoom >= 0) { c.civBoom += dt; if (c.civBoom > CIV_BOOM_END) c.civBoom = -1; }
    c.civAlive = ctx.civilized ? 1 : 0;
    if (c.lights < CIV_DARK && c.civBoom < 0) {         // dark: the next civilization may take over; a new start is from the cores
        c.civShown = ctx.civCount;
        if (!on) { c.civRelit = 0; c.civGrow = grow; }
    }
    if (on) {
        c.civRelit += (1 - c.civRelit) * (1 - Math.exp(-dt / CIV_RELIT));
        if (ctx.civilized && grow > c.civGrow) c.civGrow += (grow - c.civGrow) * (1 - Math.exp(-dt / CIV_GROW));   // a living one only grows
    }
}
// ==== CIVILIZATION end ====

// The shared composites, and the climate as a whole:
//   sea     1 = full oceans, 0 = boiled away: the stable world's sea, less what boiled off or is still
//           gone after a pass (BURNING's boil, or its burnRefill memory, the larger)
//   cloud   how much of the sky is covered: the stable world's, thinned by the cold, thickened
//           by steam, torn off by the heat
var SHARED_PACE = { sea: [0.7, 0.3], cloud: [0.5, 0.5] };
var PACE = Object.assign({}, SHARED_PACE, HABITABLE_PACE, BURNING_PACE, FROZEN_PACE, CIVILIZATION_PACE);
// targets(T, ctx[, c]): with the climate c, the composites take the versions' memories into account (burnRefill)
function targets(T, ctx, c) {
    const hab = habitableTargets(T, ctx), bur = burningTargets(T, ctx), fro = frozenTargets(T, ctx), civ = civilizationTargets(T, ctx);
    const t = Object.assign({}, hab, bur, fro, civ);
    const gone = c && typeof c.burnRefill === "number" ? Math.max(bur.boil, c.burnRefill) : bur.boil;
    t.sea = hab.seaBase * (1 - gone);
    t.cloud = mix(mix(hab.cloudBase, fro.cloudCold, fro.cold), bur.cloudSteam, bur.steam) * (1 - bur.cloudTorn);
    return t;
}
function newClimate() {
    const c = { fresh: true };
    for (const k in PACE) c[k] = 0;
    return c;
}
// Moves the climate c towards targets(T, ctx) over dt seconds. The first call (or dt < 0: time
// ran backwards, a new system) puts it there at once; dt = 0 (a pause) changes nothing. Exact
// for any dt. Then each version's own step.
function context(cfg, inputs) {
    const i = inputs || {};
    return {
        a: anchors(cfg),
        hydrated: i.hydrated !== false, hudHydrated: i.hudHydrated !== false, civilized: !!i.civilized, civCount: i.civCount || 1, civAge: i.civAge || 0,
        civCause: i.civCause || "", civLastAge: i.civLastAge || 0, season: i.season || 0, flux: i.flux || 0
    };
}
function advance(c, T, ctx, dt) {
    if (typeof ctx !== "object" || ctx === null) ctx = context(null, { civilized: !!ctx });      // advance(c, T, civilized, dt)
    else if (!ctx.a) ctx = context(null, ctx);
    T = isFinite(T) ? T : -20;
    const g = targets(T, ctx, c.fresh || dt < 0 ? null : c);
    if (c.fresh || dt < 0) {
        for (const k in PACE) c[k] = g[k];
        c.fresh = false;
        dt = -1;
    } else if (dt > 0) {
        for (const k in PACE) {
            const tau = g[k] > c[k] ? PACE[k][0] : PACE[k][1];
            c[k] += (g[k] - c[k]) * (1 - Math.exp(-dt / tau));
        }
    }
    habitableStep(c, T, ctx, dt); burningStep(c, T, ctx, dt); frozenStep(c, T, ctx, dt); civilizationStep(c, T, ctx, dt);
    return c;
}

// ── the light ────────────────────────────────────────────────────────────
// The three suns as the planet has them: unit directions, how strong each is, and how wide
// its disc is in the sky. planet, suns[i]: {x, y, z} in one frame (simulation units); cfg: the HUD's
// config (luminosities, distance scale: see sunFlux); radii[i]: the suns' drawn radii, same unit.
// Strength starts from the HUD's flux and is then set the way an eye or a camera would see it,
// not the way a light meter would:
//   * the brightest sun's light is `exposure`, which grows only slowly with the real total
//     (far suns leave a dim but readable world, a close pass a glaring one);
//   * the other suns are weaker by the square root of the real ratio, so a sun a hundredth
//     as bright still gives a tenth of the light: a second and third day side in their own
//     colours instead of blackness;
//   * suns of similar strength are each turned down a little, so that ground lit by several
//     at once does not burn out.
//   dir[i]      {x, y, z} unit vector from the planet to the sun
//   gain[i]     that sun's light on a surface facing it (about 1 = fully lit at the usual distance)
//   width[i]    sine of the sun's angular radius: how soft its day/night line is
//   fluxes[i]   its flux, solar constants (the HUD's temperature model; sky.js era.flux sums the same)
//   flux        the sum: the real light, before any of this
//   exposure    the brightest sun's gain before the turning down: 0.6 .. 1.8
function light(planet, suns, cfg, radii) {
    const dir = [], gain = [], width = [], fluxes = [];
    let sum = 0;
    for (let i = 0; i < 3; i++) {
        const s = suns[i] || planet, dx = s.x - planet.x, dy = s.y - planet.y, dz = s.z - planet.z;
        const d = Math.max(1e-6, Math.sqrt(dx * dx + dy * dy + dz * dz));
        const ok = isFinite(d);
        dir.push(ok ? { x: dx / d, y: dy / d, z: dz / d } : { x: 0, y: 1, z: 0 });
        fluxes.push(ok ? sunFlux(cfg, i, d) : 0);
        width.push(ok ? Math.min(0.95, (radii[i] || 0) / Math.max(d, 0.03)) : 0);
        sum += fluxes[i];
    }
    const exposure = clamp(Math.pow(Math.max(sum, 1e-6), 0.17), 0.6, 1.8);
    const top = Math.max(fluxes[0], fluxes[1], fluxes[2]);
    let shares = 0;
    for (let i = 0; i < 3; i++) shares += top > 0 ? Math.sqrt(fluxes[i] / top) : 0;
    for (let i = 0; i < 3; i++) gain.push(top > 0 ? exposure * Math.sqrt(fluxes[i] / top) / (1 + 0.35 * (shares - 1)) : 0);
    return { dir: dir, gain: gain, width: width, fluxes: fluxes, flux: sum, exposure: exposure };
}

// ── the seasons ──────────────────────────────────────────────────────────
// The planet's axis stays fixed in space (it leans `lean` degrees from the simulation's +y towards
// +x), so the suns light one hemisphere more than the other, and which one changes as they move.
// Spinning fast, a hemisphere with the pole A gets, from a sun in the direction l, the fraction
// (1 + l.A) / 2 of what the whole planet gets from it (the hemisphere's lit area seen from the sun).
// So the north's share over the south's, from all three suns weighted by their flux:
//       instant = sum(flux_i * l_i.A) / sum(flux_i)          -1 (all light on the south) .. 1
// and `season` follows it with the lag of a hemisphere warming and cooling (seasonSeconds, on the
// world's own time: it stands still in a pause): > 0 is northern summer, < 0 southern. The south
// always has -season. A point at sine-latitude s.y has s.y * season (world.frag: WGeo.season).
function axisOf(leanDeg) { const l = leanDeg * Math.PI / 180; return { x: Math.sin(l), y: Math.cos(l), z: 0 }; }
// a direction in the space the planet is drawn in, back to the simulation's frame: the inverse of
// Rx(tilt) * Ry(yaw) (Scene.qml's view turn; both 0 where bodies are drawn unrotated), degrees
function toSim(v, yawDeg, tiltDeg) {
    const t = -tiltDeg * Math.PI / 180, y = -yawDeg * Math.PI / 180;
    const y1 = v.y * Math.cos(t) - v.z * Math.sin(t), z1 = v.y * Math.sin(t) + v.z * Math.cos(t);
    return { x: v.x * Math.cos(y) + z1 * Math.sin(y), y: y1, z: -v.x * Math.sin(y) + z1 * Math.cos(y) };
}
function seasonInstant(dirs, fluxes, axis) {
    let num = 0, den = 0;
    for (let i = 0; i < dirs.length; i++) {
        const f = fluxes[i] || 0, d = dirs[i];
        num += f * (d.x * axis.x + d.y * axis.y + d.z * axis.z);
        den += f;
    }
    return den > 0 ? clamp(num / den, -1, 1) : 0;
}
// st = { season, fresh }: one step of dt seconds (exact for any dt; dt <= 0 or fresh: dt < 0 sets it at once)
function seasonStep(st, instant, dt, seconds) {
    if (st.fresh || dt < 0) { st.season = instant; st.fresh = false; }
    else if (dt > 0) st.season += (instant - st.season) * (1 - Math.exp(-dt / Math.max(0.01, seconds)));
    return st;
}

// ── the surface's frame ──────────────────────────────────────────────────
// The rotation (3x3, rows) that takes a direction in the space the planet is drawn in to the
// planet's own turning surface:
//   yaw, tilt   radians: how that space is turned against the simulation's frame
//               (Scene.qml: rotY and viewTilt; both 0 where bodies are drawn unrotated)
//   lean        radians the planet's axis leans from the simulation's +y (towards +x)
//   turn        radians it has turned about that axis
// = Ry(-turn) * Rz(lean) * Ry(-yaw) * Rx(-tilt)
function surfaceFrame(yaw, tilt, lean, turn) {
    const ct = Math.cos(-tilt), st = Math.sin(-tilt), cy = Math.cos(-yaw), sy = Math.sin(-yaw);
    const cl = Math.cos(lean), sl = Math.sin(lean), cs = Math.cos(-turn), ss = Math.sin(-turn);
    const rx = [[1, 0, 0], [0, ct, -st], [0, st, ct]], ry = [[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]];
    const rz = [[cl, -sl, 0], [sl, cl, 0], [0, 0, 1]], rs = [[cs, 0, ss], [0, 1, 0], [-ss, 0, cs]];
    return mul3(rs, mul3(rz, mul3(ry, rx)));
}
function mul3(a, b) {
    const m = [[0, 0, 0], [0, 0, 0], [0, 0, 0]];
    for (let i = 0; i < 3; i++) for (let j = 0; j < 3; j++) m[i][j] = a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j];
    return m;
}

// ── the noise ────────────────────────────────────────────────────────────
// An n x n RGBA8 texture of random bytes for world.frag's value noise: the green channel is
// the red one shifted by (37, 17) texels, so one bilinear fetch gives two neighbouring
// layers of a 3D lattice (the shader mixes them). Returns an ArrayBuffer; n a power of two.
function noiseBytes(n, seed) {
    const px = new Uint32Array(n * n), r = new Uint8Array(n * n), m = n - 1;
    let s = (seed | 0) || 1;
    for (let i = 0; i < n * n; i++) { s = (Math.imul(s, 1664525) + 1013904223) | 0; r[i] = s >>> 24; }
    for (let y = 0; y < n; y++) {
        const row = y * n, row2 = ((y + 17) & m) * n;
        for (let x = 0; x < n; x++) px[row + x] = 0xff000000 | (r[row2 + ((x + 37) & m)] << 8) | r[row + x];
    }
    return px.buffer;
}
