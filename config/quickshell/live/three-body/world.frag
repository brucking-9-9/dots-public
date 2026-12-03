// The living world: the planet as a place. Oceans, land and ice under drifting cloud, lit
// by the three suns with a day and a night side; frozen over when the suns are far,
// boiled dry, scorched and glowing after a close pass, lit by towns while a civilization
// lives (LivingWorld.qml turns the scene's state into the amounts used here).
//
// How it is drawn. The fragment's view ray is intersected with the sphere exactly, so the
// outline is round and soft-edged at any size, whatever the mesh. The ground is value
// noise from a small texture (one fetch per octave), looked up in the planet's own turning
// frame (`surf`), with four more octaves that fade in only where they are wider than a
// couple of pixels (the satellite's near ground, the dive's last frames). Light per sun:
// its colour times its strength (`k`), a day/night line as soft as the sun is wide (`soft`),
// redder light near that line, a glint on water and ice. The air is the horizon: a thin
// band of the HUD's blue along the limb, on the lit side, brightest towards a sun. The
// result is premultiplied (blend: one, one-minus-source-alpha); values above 1 feed the
// scene's glow.
//
// FOUR VERSIONS, ONE PLANET. The surface is made by four functions, each owned by one
// version and kept between its marker comments (`==== NAME begin ====` .. `end`); the rest
// of this file is shared. MAIN calls them in this order, each changing what it owns in one
// WSurface:
//   habitableSurface    the stable-era world: seas, land, green, polar caps, weather
//   burningSurface      close passes: dried sea floors, scorched land, ash, lava
//   (MAIN mixes sea and ground by the coast line: sf.albedo)
//   frozenSurface       ice sheets and frozen seas over everything, and how all ice looks
//   civilizationSurface towns on the night side
// then lights the result (sunlight, starlight, glint) and adds sf.emission unlit.
// Each version reads the shared WGeo (where the point is, the terrain there) and WLight
// (how much sun it gets) and its own uniforms (LivingWorld.qml, the version's marked
// block). See world/CONTRACT.md for the rules.
VARYING vec3 vWorld;
VARYING vec3 vCentre;
VARYING float vRad;

// turns the lattice between octaves, so their grids never line up
const mat3 rot = mat3(0.00, 0.80, 0.60, -0.80, 0.36, -0.48, -0.60, -0.48, 0.64);

// value noise, 0..1: the texture's green channel is its red one shifted by (37, 17), so one
// bilinear fetch returns two neighbouring lattice layers
float n3(vec3 x)
{
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    vec2 t = textureLod(noiseTex, (i.xy + vec2(37.0, 17.0) * i.z + f.xy + 0.5) / 128.0, 0.0).rg;
    return mix(t.r, t.g, f.z);
}
// The same noise with the interpolation done here in full precision (two gathers instead of one fetch).
// The texture unit interpolates with 8-bit weights, so n3() is a staircase on a scale of 1/256 of a
// lattice cell: invisible in a colour, but it shows as stripes in anything differentiated (the relief) or
// in a warp that moves finer noise (the coasts' bend). Use n3p() only there: it costs a fetch more.
float n3p(vec3 x)
{
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    vec2 uv = (i.xy + vec2(37.0, 17.0) * i.z + 1.0) / 128.0;         // the corner shared by the cell's four texels
    vec4 a = textureGather(noiseTex, uv, 0);                        // (i0 j1, i1 j1, i1 j0, i0 j0), this z layer
    vec4 c = textureGather(noiseTex, uv, 1);                        // the same four, the next z layer
    vec4 t = mix(a, c, f.z);
    return mix(mix(t.w, t.z, f.x), mix(t.x, t.y, f.x), f.y);
}
// max(x, 0) with a soft knee of width e (e2 = e * e): how much of a sun's disc is over the horizon
float soft0(float x, float e2)
{
    return 0.5 * (x + sqrt(x * x + e2));
}
// Detail that holds up close: `octaves` more octaves of value noise at q, q * 2.03, q * 2.03^2 ..., each faded
// in as its lattice cell grows from 1.5 to 3 pixels wide (cell = the size of one lattice step of q in
// pixels; pass the cell size of q itself, e.g. 1.0 / (length(fwidth(q)) + 1e-6)). Returns 0..1, 0.5 where
// nothing is resolved (from far away it costs nothing past the first test). One fetch per octave drawn.
float detail(vec3 q, float cell, int octaves)
{
    float sum = 0.0;
    float wsum = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 8; i++) {
        if (i >= octaves || cell < 1.5) break;
        float w = smoothstep(1.5, 3.0, cell) * amp;
        sum += (n3(q) - 0.5) * w;
        wsum += amp;
        q = rot * q * 2.03;
        cell *= 1.0 / 2.03;
        amp *= 0.5;
    }
    return 0.5 + (wsum > 0.0 ? sum / wsum : 0.0);
}

// Where a point is, and the terrain there (shared: every version sees the same planet)
struct WGeo {
    vec3 n;         // surface normal, in the space the planet is drawn in (the suns' l0..l2 are in it too)
    vec3 rd;        // the view ray's direction, same space
    vec3 s;         // the point in the planet's own turning frame: s.y = sine of the latitude (+ north)
    vec3 p;         // the bent noise point after the last octave: more detail with n3(rot * p * k)
    float bend;     // the field that bends the coasts, -0.5..0.5 (the clouds are bent by it too)
    float h;        // height 0..1, the octaves summed; the old shore (a full sea) is at 0.5
    float h3;       // single octaves 0..1: coarse ..
    float h4;       //                      .. fine ..
    float h5;       //                      .. finest
    float land;     // 0..1: above today's sea level (soft coast)
    float alt;      // 0 up to the old shore, 1 on the heights
    float depth;    // 0 at the coast .. 1 in the deep sea
    float basin;    // 1 where the sea is or was (below the old shore)
    float lat;      // |s.y|
    float polar;    // where ice forms first: the latitude, raised on heights and lowered over open sea
    float mu;       // cosine of the angle between the normal and the way back to the camera
    float season;   // this point's season: > 0 summer (warmer than the planet's mean), < 0 winter; s.y * season
    float fine;     // the terrain's own close-range detail, 0..1 (0.5 where it is not resolved): see detail()
    float lean;     // the relief's shading: how much more (> 1) or less (< 1) sun the slope gets than flat ground,
                    // each sun's share by its light there; 1 on the open sea, at the limb, from far away
    float slope;    // the sine of the terrain's slope there, 0 flat .. ~0.6 steep (land and sea floor alike)
    float px;       // the size of one pixel on the ground, in planet radii: ~0.0002 on the satellite's near ground,
                    // ~0.005 for the whole disc 0.35 screen heights tall, ~0.2 in the orbit view (a few pixels wide)
};
// The sunlight at the point (shared)
struct WLight {
    vec3 E;         // the light of the three suns on the ground there (on the relief: Ef * g.lean): colours, strengths, day/night lines, dusk
    vec3 Ef;        // the same on the smooth sphere (g.n): for what floats over the relief (cloud, haze)
    vec3 d;         // how much of each sun's disc is over the horizon there (0 at night .. ~1 overhead)
    float day;      // how much daylight in all: 0 on the night side
};
// What the versions make (each changes only what it owns; the order is fixed, see above)
struct WSurface {
    vec3 sea;       // colour of open water             HABITABLE sets it; BURNING may change it
    vec3 ground;    // colour of the land               HABITABLE sets it; BURNING may change it
    vec3 albedo;    // the two mixed by the coast line  MAIN sets it after BURNING; FROZEN and CIVILIZATION see it
    float ice;      // 0..1 ice cover                   HABITABLE: polar caps; FROZEN: sheets, sea ice and the look of all ice
    float cloud;    // 0..1 cloud cover                 HABITABLE (weather); others may thin or thicken it
    vec3 cloudCol;  // colour of the cloud tops         HABITABLE white; BURNING ash
    vec3 emission;  // its own light, HDR, unlit        BURNING lava, CIVILIZATION towns
    float waterGloss; // glint on open water (1)        HABITABLE
    float iceGloss;   // glint on ice (0.25)            FROZEN
};

// ==== HABITABLE begin ====
// The stable-era world: seas (dark in the deep, turquoise over the shelves along the coasts), land by its climate
// (northern, temperate and rain forest, grass and savanna, steppe and desert, tundra, in a patchwork with edges about
// a pixel sharp; bare rock outcrops on steep ground, snow on the heights and in winter), polar caps that grow in winter
// and shrink in summer (near the poles only while it is mild), and the weather: a broken belt of thunderstorms along the equator, clear skies over the subtropical
// deserts, storms wound into spirals in the mid-latitudes, and the clouds' shadows on the ground and the sea.
// Uniforms (LivingWorld.qml, HABITABLE block): life (how green), capLine (how far down the caps reach), habTemp (how
// warm: 0 at the middle of the stable range, 1 where the seas start to boil, below 0 colder), habBiomes (the land's
// colours by warmth and wetness), habShallow (the shelves' water), habSpin (the weather's turn about the axis: cos,
// sin), drift (how far it has drifted on), habCloud (the cloud octaves' weights and offset), habWx (how ordered the
// weather is: 1, breaking up into haze in the heat), habEdge (how soft the clouds' edges are), habStorms (how strong
// the storms are); shared: level, cloudAt, seed, season, lMainS.

// The storms: one in each quarter of the longitudes of each hemisphere (by the signs of x and z) round 48 degrees, each
// with its own place and size. The weather's point is turned round the eye, the more the nearer (the noise looked
// up there winds into a spiral; in the plane across the axis, which is close enough at these latitudes). k: how strong the storms are (0..1). Returns how much of a storm is here, 0..1; arm: which side of the
// eye the point is once turned (-1..1), for the storm's one wound-up arm of cloud and the clear slot across from it.
float habStorm(inout vec3 c, float k, out float arm)
{
    vec3 sq = sign(c);
    vec3 r = fract(vec3(0.618, 0.414, 0.732) * dot(sq, vec3(1.0, 2.0, 4.0)) + 0.5);
    vec3 eye = sq * vec3(0.32 + 0.30 * r.x, 0.74, 0.62 - 0.30 * r.x);
    float t = max(1.0 - length(c - eye) * (3.6 + 1.2 * r.y), 0.0);
    float storm = t * t * k * (0.5 + 0.5 * r.z);
    float a = sq.y * 5.0 * storm;
    vec2 v = c.xz - eye.xz;
    float ca = cos(a), sa = sin(a);
    v = vec2(v.x * ca - v.y * sa, v.x * sa + v.y * ca);
    c.xz = eye.xz + v;
    arm = v.x * inversesqrt(dot(v, v) + 1e-6);
    return storm;
}

// Close-up cloud: `octaves` octaves of billowy noise (|2n - 1|: rounded heaps with sharp creases between them), each
// faded in as its lattice cell grows from 1.5 to 3 pixels, as detail() does (cell: of the first octave, in pixels).
// About -0.3..0.7, 0 on average and where nothing is resolved.
float habBillow(vec3 q, float cell, int octaves)
{
    float sum = 0.0;
    float wsum = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 4; i++) {
        if (i >= octaves || cell < 1.5) break;
        sum += (abs(2.0 * n3(q) - 1.0) - 0.28) * smoothstep(1.5, 3.0, cell) * amp;
        wsum += amp;
        q = rot * q * 2.03;
        cell *= 1.0 / 2.03;
        amp *= 0.5;
    }
    return wsum > 0.0 ? sum / wsum : 0.0;
}

void habitableSurface(in WGeo g, in WLight L, inout WSurface sf)
{
    // (in this order, clouds first, the land's colour last: fewer values held at once)
    float y = g.s.y;
    float dk = clamp(L.day * 20.0 - 0.06, 0.0, 1.0);                // 1 by day, 0 on the night side past the dusk (where the
                                                                    // suns' soft day lines leave L.day at ~0.001, not 0)
    float yi = abs(y - 0.12 * season);                              // the latitude from the belts' middle, which follows the sun
    float belt = cos(7.4 * yi);                                     // 1 in the rain belts (the equator, round 50 degrees), -1 round 25
    // the land's patchwork, ragged at every scale the terrain resolves, and how much it changes over a pixel there (for
    // edges about a pixel sharp; the derivative taken here, outside every branch)
    float field = 0.6 * (g.fine - 0.5) + 0.4 * (g.h5 - 0.5);
    float fw = fwidth(field) + 0.004;
    // ── the weather, in its own frame (turned about the axis against the ground: habSpin): three octaves, wider
    // than tall (the winds blow along the latitudes); the belts (thunderstorms along the equator, clear round 25
    // degrees, the storm belts round 50); the storms; and close up the finest detail ──
    vec3 c = vec3(g.s.x * habSpin.x - g.s.z * habSpin.y, y, g.s.x * habSpin.y + g.s.z * habSpin.x);
    // (the storms only where they show: by day, while the weather is ordered (habStorms); they fade out across the
    // dusk, so the night side, where the starlit cloud hardly shows them, does without)
    float arm = 0.0, storm = 0.0;
    float sk = habStorms * dk;
    if (sk > 0.0)
        storm = habStorm(c, sk, arm);
    vec3 q = c * vec3(3.0, 4.3, 3.0) - seed;
    // the coarse octave: the big systems, the finer ones wound round them (gone in the heat's haze: habWx = 0). In full
    // precision (n3p): it moves the finer octaves, and n3()'s 8-bit steps would show in them as stripes
    float A = 0.5;
    if (habWx > 0.0)
        A = n3p(q + vec3(0.0, drift * 0.3, 0.0));
    vec3 qb = rot * q * 2.6 + (A - 0.5) * (0.5 * habWx) + vec3(drift * 0.7, 0.0, 0.0);
    float B = n3(qb);
    // the fine octave: by day (it fades out across the dusk), not in the frozen world's thin sky (habCloud.z = 0), and
    // faded out as its lattice cell (about 24 per planet radius) shrinks to a pixel or two (the limb, from far away)
    float wc = habCloud.z * dk * clamp(1.0 / (36.0 * g.px + 1e-6) - 1.0, 0.0, 1.0);
    vec3 qc = qb.zxy * 2.7 + 11.3;
    float C = 0.5;
    if (wc > 0.0)
        C = n3(qc);
    // close up (the satellite, the dive): four more octaves, billowy (heaps and creases), drifting with the rest, each
    // only where it is wider than a couple of pixels (from far away they cost nothing); about 62 lattice steps per
    // planet radius for the first, down to ~10 pixels at the bottom of the low-orbit view. Not in a storm's core (its
    // overcast is smooth; wound up tight they would show as ribs)
    float cellD = 1.0 / (62.0 * g.px + 1e-6);
    float D = habBillow(rot * qc * 2.6, cellD, 4);
    // (how close: the billows and the firm edge in full only once the first of them is some 40 pixels across; from
    // further away they would break the cloud into confetti)
    float near = smoothstep(6.0, 40.0, cellD);
    float dens = A * habCloud.x + B * habCloud.y + (C - 0.5) * wc + habCloud.w + 0.30 * D * (1.0 - storm) * (0.35 + 0.65 * near)
               + habWx * (0.09 * belt + 0.05 * max(1.0 - 7.0 * yi, 0.0) + storm * (0.20 + 0.24 * arm));
    // a firm edge close up (the billows make it ragged), softer further away, and the full haze in the heat
    float cl = smoothstep(cloudAt, cloudAt + habEdge * mix(1.0, mix(0.6, 0.32, near), habWx), dens);
    sf.cloud = cl * (0.55 + 0.45 * cl);
    // the tops: bright heaps, greyer creases and thin edges (less light scattered back up through thin cloud)
    sf.cloudCol = vec3(0.95, 0.96, 0.98) * (0.94 + (0.55 * D - 0.08) * near) * (0.88 + 0.12 * cl);
    sf.waterGloss = 0.6 + 0.8 * B;                                  // the sea's glint, rougher and calmer with the wind
    // the clouds' shadows: the cloud that stands between this point and the suns (their brightness-weighted direction,
    // lMainS), the weather's height over the ground (0.006 planet radii, more than real so that it shows) further along
    // towards them. The middle and fine octaves looked up there again; the coarse one and the storms hardly change over
    // so short a way. By day only.
    float shade = 0.0;
    if (dk > 0.0) {
        float sl = dot(g.s, lMainS);
        vec3 o = (lMainS - g.s * sl) * (0.006 / max(sl, 0.12));
        vec3 ob = rot * (vec3(o.x * habSpin.x - o.z * habSpin.y, o.y, o.x * habSpin.y + o.z * habSpin.x) * vec3(3.0, 4.3, 3.0)) * 2.6;
        float Bs = n3(qb + ob);
        float Cs = wc > 0.0 ? n3(qc + ob.zxy * 2.7) : 0.5;
        float ds = dens + (Bs - B) * habCloud.y + (Cs - C) * wc;
        shade = smoothstep(cloudAt - 0.04, cloudAt + habEdge, ds) * dk * smoothstep(0.0, 0.25, sl);   // (fading where that
        // direction sets: another sun may still light the ground there)
        // and the clouds' own relief: where they thicken towards the suns this side faces away from them (darker, the
        // more so the lower the suns), where they thin it faces them (brighter)
        sf.cloudCol *= 1.0 + clamp((dens - ds) * 3.0, -0.35, 0.15) * dk * (1.4 - sl);
    }
    // ── the local climate: how warm (the planet's warmth, less towards the poles and on the heights, more in the
    // summer) and how wet (the rain belts; wetter on the lowlands than on the high plateaus) ──
    float warm = habTemp + 0.16 - 0.72 * y * y + 0.25 * g.season - 0.5 * g.alt * g.alt;
    // ── ice (FROZEN draws how it looks): polar caps, further in the winter; and snow where it is cold enough, on the
    // heights and in the winter, not on steep faces. None once the heat has melted it all (capLine 1.54) ──
    sf.ice = 0.0;
    if (capLine < 1.53) {
        float melt = clamp((capLine - 0.86) * 1.4706, 0.0, 1.0);  // capMelt^0.8 (LivingWorld.qml)
        // how mild: 0 at the middle of the stable range and colder, 1 from about 5 degrees warmer (capMelt 0.074). At 0
        // the caps are where FROZEN's sheets start (g.polar against 0.86, the same edge): down the mountains first, the
        // open sea last, far in the winter. Mild, they keep to the poles (above about 70 degrees): no reach down the
        // mountains, less of the ragged edge, the open sea held back less, a smaller swing with the seasons
        float mild = clamp(melt * 8.0, 0.0, 1.0);
        float pc = g.polar - mild * (0.25 * g.alt * g.land - 0.06 * (1.0 - g.land) + 0.132 * (g.h4 - 0.5));
        float swing = mix(0.08 + 0.12 * g.land, 0.015 + 0.03 * g.land, mild);
        float cap = clamp((pc - capLine - g.season * swing * (1.0 - melt)) * 12.5 + 0.375, 0.0, 1.0);
        // (snow too: mild, only from about 63 degrees on, all of it from 68; at the middle of the stable range and colder
        // wherever it is cold enough)
        float snow = clamp(-5.5 - 8.3 * (warm + 0.14 * (g.h4 - 0.5)), 0.0, 1.0) * clamp(1.6 - 7.0 * g.slope, 0.25, 1.0) * g.land * (1.0 - melt)
                   * mix(1.0, clamp((g.lat - 0.89) * 25.0, 0.0, 1.0), mild);
        sf.ice = max(cap, snow);
    }
    // ── the sea: dark in the deep, turquoise over the shallow shelves (greener in the heat) ──
    sf.sea = mix(vec3(0.012, 0.050, 0.115), habShallow, clamp(1.4 - 12.0 * (g.depth + 0.06 * (g.fine - 0.5) + 0.05 * (g.h4 - 0.5)), 0.0, 1.0));
    // ── the land: its colour by warmth and wetness, a patchwork of forest and open ground with edges about a pixel
    // sharp, bare rock outcrops on the steep slopes. Only where it shows: the warmest any point can be is habTemp + 0.19
    // (the equator's side in high summer, at sea level), so below -0.94 every point is past the table's cold edge
    // (warm -0.75: its one colour there); and on the night side the starlight hardly shows it (it fades to that
    // colour across the dusk) ──
    sf.ground = vec3(0.4588, 0.4510, 0.4196);                       // habitable-biomes.png's coldest column
    if (habTemp + 0.19 > -0.75 && dk > 0.0) {
        float wet = 0.55 + 0.25 * belt + 0.6 * g.bend + 0.5 * (g.h3 - 0.5) + 0.3 * (g.h4 - 0.5) - 0.25 * g.alt;
        vec3 ground = textureLod(habBiomes, vec2(warm * 0.5882 + 0.4412, life * (wet + 0.2 * (g.h5 - 0.5) + 0.15 * (g.fine - 0.5))), 0.0).rgb;
        // the patchwork: where it is green, forest (darker, bluer green) and open ground (lighter, yellower); where it is
        // bare, redder and paler ground
        float green = clamp((ground.g - ground.r) * 6.0, 0.0, 1.0);
        float open = smoothstep(-fw, fw, field + 0.04);                // 1: open ground, 0: forest
        ground *= mix(mix(vec3(1.08, 0.96, 0.88), vec3(0.92, 1.0, 1.08), open), mix(vec3(0.72, 0.84, 0.80), vec3(1.22, 1.14, 0.82), open), green);
        // bare rock where it is steep on high ground, its edge sharp and ragged
        float rock = smoothstep(0.09, 0.11, g.slope + 0.05 * field) * smoothstep(0.2, 0.5, g.alt);
        ground = mix(ground, vec3(0.42, 0.40, 0.37) * (0.85 + 0.6 * field), 0.8 * rock);
        sf.ground = mix(sf.ground, ground * (1.0 + 0.4 * (g.h5 - 0.5) + 0.8 * (g.fine - 0.5)), dk);
    }
    // (the shadows on what is not ice: FROZEN draws the ice's own colour over the albedo)
    sf.ground *= 1.0 - 0.6 * shade;
    sf.sea *= 1.0 - 0.5 * shade;
    sf.waterGloss *= 1.0 - shade;
}
// ==== HABITABLE end ====

// ==== BURNING begin ====
// Close passes, in stages by the HUD's temperature (world.js, burningTargets):
//   hot       (burnHot)   the land bleached pale; steam (burnSteam) off the seas: a white shroud with a hazy edge
//   boiling               the seas shrink into their basins (the shared `level`): silt on the shelves, salt where
//                         the last water dried, dark mud by the water
//   scorched  (burnt)     patches of dark basalt and pale ash, rust on the heights, dark rifts opening; ash in the cloud
//   molten    (lava)      the rifts glow first, then finer cracks, then the low ground fills with lava under plates of
//                         crust, and the rock round the rifts glows; on the night side the lava is the light
// After a pass the flows crust over black (burnFlow, a memory kept in world.js) and the scorch fades back slowly
// (burnScar); the glow is lava's alone, so it never outlasts the HUD's heat.
// The cracks are contour lines of the octaves MAIN already has (h3 rifts, h4 and h5 cracks, the close-range
// detail's crackle), drawn by the size of their lattice cells in pixels, about a pixel sharp at any distance and
// roughened by the close-range detail. The rifts' noise is h3 again in full precision (n3p: n3's 8-bit steps would
// show in their bright cores), their width and heat vary along them; the finer cracks are broken into segments by
// other octaves, so none reads as a closed loop (a map's contour).
// Each stage is a branch on the uniforms, so a state pays only for what shows in it; ramps are linear (cheap).
// Uniforms: burnHot, burnSteam, burnScar, burnFlow, burnDry, burnVein and the molten stage's per-frame numbers burnMolten,
// burnMolten2 (LivingWorld.qml, BURNING block: worked out there from lava and burnFlow once a frame, not on every
// pixel); shared: level, seed, worldTime, l0..l2, lMainS.

// A line along the 0.5-contour of the noise value v: 1 on it, 0 away from it (a tent). cell = v's lattice cell in
// pixels, w = the half-width in cells (for the noise's typical slope). Never thinner than about a pixel: a line
// that would be thinner is drawn that wide and fainter (but never below a third: the network still reads from far).
float burnLine(float v, float cell, float w)
{
    return clamp(1.0 - abs(v - 0.5) * min(1.0 / w, 1.25 * cell), 0.0, 1.0) * min(1.0, 0.35 + 1.25 * w * cell);
}
// The light of hot rock at heat t: 0 cold, 0.3 dull red, 0.6 orange, 1 yellow-white (HDR: over 1 it glows)
vec3 burnGlow(float t)
{
    float t2 = t * t;
    return vec3(1.0, 0.10 + 0.78 * t2, 0.015 + 0.42 * t2 * t2) * (2.4 * t2 + 0.15 * t);
}

void burningSurface(in WGeo g, in WLight L, inout WSurface sf)
{
    float dry = burnDry;                                        // how much of the sea is gone (1 - the shared sea)
    if (dry + burnHot + burnSteam + burnScar + burnFlow <= 0.003)
        return;
    // the lattice cells of the octaves, in pixels: h3 (c3), h4, h5 and the first of the close-range detail (g.fine)
    float c3 = 0.1435 / max(g.px, 1e-7);
    float fr = g.fine - 0.5;                                    // 0 where the detail is not resolved
    // the rifts' noise: h3 in full precision, at its own point (MAIN's chain run back from g.p: p = rot * p * 2.0x), so
    // it moves with the ground; roughened close up
    float v3 = n3p(((g.p * rot) * (1.0 / 2.04)) * rot * (1.0 / 2.01)) + fr * 0.06;

    // ── the hot and boiling stages (gone under full scorch) ──
    if (burnScar < 0.997) {
        // the land bleached pale
        sf.ground = mix(sf.ground, vec3(0.56, 0.51, 0.43) * (0.8 + 0.4 * g.h5), burnHot * (1.0 - burnScar) * 0.4 * (1.0 - g.basin));
        // (per pixel from here: only where there is or was sea; no derivatives or fetches inside)
        if (g.land < 1.0) {
            // the boiling seas: the water left behind turning to brine, foam along the shores
            sf.sea = mix(sf.sea, vec3(0.05, 0.085, 0.09), dry * 0.6);
            sf.sea = mix(sf.sea, vec3(0.40, 0.45, 0.47), burnSteam * 0.35 * clamp((g.h - level) * 40.0 + 1.0, 0.0, 1.0));
        }
        if (g.basin > 0.0) {
            // what the sea leaves as it boils away: grey-brown silt on the shelves, salt where the last water dried (the
            // deepest floors), dark wet mud right by the water; close up the salt is cracked into polygons
            float c5 = c3 * 0.2439;
            float kf = burnLine(g.fine, c5 * 0.2463, 0.03) * clamp(c5 * 0.123 - 0.5, 0.0, 1.0);
            float deep = clamp((0.47 - g.h) * 11.0, 0.0, 1.0);
            vec3 bed = mix(vec3(0.30, 0.27, 0.22), vec3(0.72, 0.69, 0.62), deep) * ((0.86 + 0.28 * g.h5) * (1.0 - 0.2 * kf * deep));
            bed = mix(bed, vec3(0.09, 0.075, 0.06), clamp((level + 0.03 - g.h) * 33.0, 0.0, 1.0) * clamp(dry * 4.0, 0.0, 1.0));
            sf.ground = mix(sf.ground, bed, g.basin);
        }
    }

    // ── scorched: dark basalt, patches of pale ash (the close-range detail frays their edges; less ash on the slopes,
    // none once it melts) and rust on the heights, dark rifts opening; ash in the torn cloud. Then molten. The colour
    // is worked out as a scalar shade on one rock colour where it can be: vector work costs three times as much ──
    if (burnScar > 0.003) {
        float c4 = c3 * 0.4975;
        float k3 = burnLine(v3, c3, 0.004 + 0.016 * smoothstep(0.25, 0.75, g.h5 + 0.2 * fr));   // rifts, narrowing and widening
        float k4 = burnLine(g.h4 + fr * 0.10, c4, 0.008 + 0.008 * g.h3)
                 * clamp((g.h5 + 0.4 * fr - 0.52) * 6.0, 0.0, 1.0);                             // cracks, in segments
        float c5 = c4 * 0.4902;
        float kf = burnLine(g.fine, c5 * 0.2463, 0.03) * clamp(c5 * 0.123 - 0.5, 0.0, 1.0)     // the crackle close up,
                 * clamp((g.h5 - g.h4 + 0.6 * fr) * 5.0 + 0.3, 0.0, 1.0);                       // in patches
        // the dark fissures show while it is really scorched (burnVein: the scorch as it is now, not its memory), so
        // after a pass they go first, before the scorch fades
        float shade = (0.8 + 0.4 * g.fine) * (1.0 - 0.75 * burnVein * max(max(k3, k4 * 0.6), kf * 0.45));
        vec3 rock = vec3(0.075, 0.070, 0.066);
        if (burnFlow < 0.997) {                                         // (molten through, the ash and rust are gone: both fade with burnFlow)
            float h5r = mix(0.5, g.h5, clamp(c4 * 0.12 - 0.5, 0.0, 1.0));   // h5 only where it is resolved (else a speckle)
            float ash = clamp(h5r * 2.5 + g.fine * 3.75 + g.h4 * 1.875 - g.slope * 3.125 - 3.56, 0.0, 1.0) * (1.0 - burnFlow);
            rock += vec3(0.085, 0.022, -0.008) * (clamp(g.h4 * 2.5 - 1.12, 0.0, 1.0) * (1.0 - ash) * (1.0 - burnFlow));
            rock = mix(rock, vec3(0.20, 0.175, 0.15), ash * 0.65);
        }

        // ── molten: where it flows is burnFlow (crusting over black after a pass), its glow lava's alone, cut short
        // as it cools ──
        if (burnFlow > 0.003) {
            float k5 = burnLine(g.h5 + fr * 0.16, c5, 0.014) * clamp((g.h4 + 0.5 * fr - 0.52) * 6.0, 0.0, 1.0);   // in segments
            // the cracks: the rifts first, then finer and finer (each tier's heat for this extent: burnMolten.zw,
            // burnMolten2.x; the crackle's follows the finest's)
            // (the rifts hotter in places along them: the vents)
            float heat = k3 * burnMolten.z * (0.6 + 0.5 * g.h4);
            float fine = max(k4 * burnMolten.w, max(k5, kf * 0.5) * burnMolten2.x);
            // lava pools in the low ground, rising with the heat (to burnMolten2.y): the deepest old sea floors first
            float pool = clamp((burnMolten2.y - g.h - fr * 0.02) * 83.0, 0.0, 1.0) * burnMolten2.z;
            float crust = max(heat, fine * burnVein);                    // what stays black after a pass: the rifts, the pools
            heat = max(heat, fine);
            if (pool > 0.0) {                                           // (per pixel: no derivatives or fetches in here)
                // on it, plates of crust with open lava between, their edges glowing, a crackle on the crust close up;
                // fresh channels in the open lava. The plates: the close-range detail and the difference of two
                // octaves (not the height's sum, which is low in every pool)
                float pn = 0.5 + (g.h5 - g.h4) * 0.5 + fr * 0.9 - 0.15 * g.h4;
                float flow = 0.34 + 0.3 * g.h4 + 0.5 * fr + 0.35 * k5;
                float lake = pool * max(mix(flow, 0.1 + 0.55 * max(kf, k5), clamp((pn - 0.30) * 16.7, 0.0, 1.0)),
                                        burnLine(pn + 0.17, c5 * 0.27, 0.03) * 0.75);
                heat = max(heat, lake);
                crust = max(crust, lake);
            }
            float wet = mix(g.land, 1.0, dry);                          // none under water still there
            shade *= 1.0 - 0.55 * clamp(crust * 2.0, 0.0, 1.0) * wet;    // lava is black glass in the light
            // the rock round the rifts hot too: a wide dull halo (the night side's light)
            heat = max(heat, burnMolten2.w * (0.12 + 0.08 * g.h5 + 0.06 * fr + 0.22 * clamp(1.0 - abs(v3 - 0.5) * 14.0, 0.0, 1.0))) * wet;
            // cooling (lava below its flows' extent) it dims and reddens (burnMolten.xy)
            sf.emission += burnGlow(heat * burnMolten.y) * (burnMolten.x * (1.0 - 0.55 * sf.cloud));
        }
        if (burnScar > 0.997)                                           // (scorched through: no mixing)
            sf.ground = rock * shade;
        else
            sf.ground = mix(sf.ground, rock * shade, burnScar);          // (continuous with the branch above)
        sf.cloudCol = mix(sf.cloudCol, vec3(0.40, 0.32, 0.26), burnScar * (1.0 - 0.8 * burnSteam));   // ash; less while it steams
    }
    // ── steam off the boiling seas, and in the air once they are going: low, billowing, white and denser than the
    // weather's cloud, soft at the edge, shaded by its own form, lit through near the limb when seen towards a sun.
    // Drawn after the scorch, so no ash or dust gets into it; the billows and their form are two fetches ──
    if (burnSteam > 0.003) {
        // where it rises: over the seas of the height without its finer octaves (a coast blurred and a little off the
        // real one, as if blown: steam cut off at the real coast would read as ice), and in the air everywhere what
        // has boiled off so far (dry)
        float hc = g.h - 0.065 * g.h4 - 0.035 * g.h5 - 0.07 * fr;
        float src = 0.75 * clamp((level - 0.03 - hc) * 6.0 + 0.5, 0.0, 1.0) + 0.8 * dry * (1.5 - dry);
        vec3 pq = g.s * 6.1 + g.bend * vec3(0.7, -0.5, 0.6) + vec3(0.0, worldTime * 0.006, 0.0) + seed.zxy;
        float puff = n3(pq);
        // the billows' form: the same noise a little towards the suns (lMainS): lit where the density falls towards
        // the light (the sunward flanks), shadowed where it rises (the far sides, the folds)
        float form = clamp(0.86 + (puff - n3(pq + lMainS * 0.15)) * 3.5, 0.62, 1.0);
        float cov = src * (0.25 + 1.1 * puff) + 0.2 * fr + 0.12 * (g.h5 - 0.5);
        float st = smoothstep(0.85 - 0.5 * burnSteam, 1.1 - 0.5 * burnSteam, cov);
        st = (1.0 - (1.0 - st) * (1.0 - st)) * min(1.0, burnSteam * 3.0);   // dense inside, the same outline
        // white, shaded by its form; never brighter than about 0.8 in a lit pixel, however strong the suns of a close
        // pass (it is lit by L.Ef in MAIN: the colour is scaled down by that light where it is over ~1); a sun behind it
        // seen near the limb shines through it (forward scattering), only there
        vec3 fw = max(vec3(dot(g.rd, l0), dot(g.rd, l1), dot(g.rd, l2)), 0.0);
        fw *= fw; fw *= fw; fw *= fw;
        float rim = 1.0 - g.mu;
        float lightIn = max(dot(L.Ef, vec3(0.3, 0.59, 0.11)), 1e-3);
        vec3 steamCol = vec3(0.96, 0.97, 1.0) * ((0.88 * form + 0.06 * fr) * min(1.0, 0.95 / lightIn)
                                                 * (1.0 + 0.9 * max(fw.x, max(fw.y, fw.z)) * rim * rim));
        // the weather's own cloud turns to steam as well: as white, a little denser inside its same outline
        sf.cloudCol = mix(sf.cloudCol, steamCol, max(burnSteam, clamp(st / max(sf.cloud, 1e-3), 0.0, 1.0)));
        sf.cloud = max(mix(sf.cloud, 1.0 - (1.0 - sf.cloud) * (1.0 - sf.cloud), 0.5 * burnSteam), st);
    }

    // the last pools in the deepest trenches go too, and their glint with them
    if (dry > 0.997)
        sf.sea = sf.ground;
    else
        sf.sea = mix(sf.sea, sf.ground, dry * dry * dry);
    sf.waterGloss *= 1.0 - dry;
}
// ==== BURNING end ====

// ==== FROZEN begin ====
// Ice sheets and frozen seas, and how all ice looks (the polar caps' too).
// Uniforms (LivingWorld.qml, FROZEN block): frost, sheetLine, frozenDeep, frozenMelt, frozenSummer, frozenPackTone,
// frozenSnow, frozenNight, frozenColdLight; shared: sky.
//
// Where: e = how far a point is inside the ice line (> 0: ice), its g.polar against sheetLine, the line moved
// towards the pole in the hemisphere's summer and away in its winter; HABITABLE's caps (sf.ice) count as ice too.
// The seas freeze from the coasts out; on land a thinner snow reaches further than the sheets, on flat ground
// first (on high ground only while the HUD says Rehydration), the steep ground showing through it; the sheets
// bury all but the steepest heights (wind-scoured rock).
// Every edge is ragged at every scale (the terrain's own fine octaves) and about a pixel sharp, so the ice
// breaks into floes and the snow into patches instead of fading.
// How: one tone t from white snow (0) to thin grey sea ice (1), times a brightness: snow bright on the heights,
// bluish-grey in the hollows, blue where the wind scours it; sea ice greyer, thin near its edge, thick and harder
// in the deep freeze; both streaked by the wind (one stretched noise), whose contours are also the sea ice's long
// leads, only some of them; near the edge the leads open into water between floes. In a
// thaw (just after a warming, frozenMelt, or in a mild cold's summer) the sea ice thins, the snow greys and melt
// ponds lie on the low flat ice. The deep freeze is harder: more leads, stronger wind streaks, more blue ice and
// bare rock, greyer snow. Under far, weak suns the ice's light is made colder, blue-white instead of the orange
// suns' beige (frozenColdLight: an artistic choice, not physics); frozenNight sets how it shows at night. At night the ice shows faintly in the starlight, the land's snow most. Over a
// frozen world the cloud thins to a veil.
// (Register pressure: with this much in it the world shader is expected to lose its 16-wide build on this GPU, as
// the earlier, similar versions did when measured; a leaner variant without ponds, blue ice and the veil kept it.
// See the FROZEN report.)

// a line along the 0.5 contour of v, half width w (units of v); dv = how much v changes over one pixel there.
// Never narrower than about a pixel: thinner lines get fainter instead, and much thinner ones are not drawn.
float frozenLine(float v, float w, float dv)
{
    float wl = max(w, dv);
    return (1.0 - smoothstep(wl, wl + dv, abs(v - 0.5))) * (w / wl) * (1.0 - smoothstep(2.0 * w, 5.0 * w, dv));
}

void frozenSurface(in WGeo g, in WLight L, inout WSurface sf)
{
    // a frozen world's thin, high cloud: a veil (everywhere, so before the early return)
    sf.cloud *= 1.0 - 0.5 * frost;
    sf.cloudCol = mix(sf.cloudCol, vec3(0.86, 0.91, 0.97), frost);
    // inside the ice line by e; HABITABLE's caps (sf.ice) count as ice too, their edge where they are 0.7
    float e = max(g.polar - sheetLine - 0.22 * g.season, sf.ice * 0.5 - 0.35);
    float eSea = e + 0.12 * (1.0 - g.depth);                    // the seas freeze from the coasts out
    // open sea once the HUD says Dehydration for the cold (frozenSnow): cold water, steel grey instead of the
    // stable era's blue, everywhere it is still open
    float coldSea = frozenSnow * (1.0 - g.land);
    sf.albedo = mix(sf.albedo, vec3(0.046, 0.057, 0.068) * (0.9 + 0.2 * g.h5), coldSea * 0.85);
    if (mix(eSea, e + 0.12, g.land) < -0.15) {
        sf.ice = 0.0;                                           // no ice and no snow here (not even a cap's fringe)
        return;
    }
    float aa = 0.0003 + 3.0 * g.px;                             // an edge's softness, in e: about a pixel
    float rag = g.h5 * 0.6 + g.fine * 0.4 - 0.5;                // ragged edges, finer close up
    float steep = g.slope * smoothstep(0.05, 0.3, g.mu);        // (the slope is not to be trusted edge-on)
    float thaw = max(frozenMelt, smoothstep(0.05, 0.35, g.season) * frozenSummer);
    // the wind's streaks: a noise stretched along one direction, its fine wiggle from the terrain's octaves, and
    // the leads along its contours. Neither with no frost at all (only the caps of a warm world)
    float wind = 0.5 + g.h5 * 0.25 + g.fine * 0.15 - 0.2;
    float edge = 1.0 - smoothstep(0.0, 0.15, eSea);
    float lead = 0.0;
    if (frost > 0.0) {
        float on = min(frost * 500.0, 1.0);
        wind += (n3(rot * (g.p * vec3(0.8, 0.12, 0.8)) + 2.7) - 0.5) * 0.6 * on;
        lead = frozenLine(wind, mix(0.002, 0.03, edge) * (0.5 + g.h4), g.px * 10.0) * on
             * mix(smoothstep(0.4 - 0.15 * frozenDeep, 0.55 - 0.15 * frozenDeep, g.h4 * 0.4 + g.bend * 0.6 + 0.3), 1.0, edge);
    }
    float streak = wind - 0.5;

    // sea: the pack, ragged at its edge (floes); the leads open near the edge; thin and grey near it, thick inside
    float gap = lead * (1.0 - smoothstep(0.02, 0.08, eSea));
    float iceS = smoothstep(-aa, aa, eSea + 0.3 * rag) * (1.0 - gap);
    // in the cold, off the pack's edge: grey slush on the water, small pancakes of new ice, and sea smoke, fog
    // streaming off the open water in the wind (a low veil of cloud)
    float off = smoothstep(-0.15, 0.0, eSea) * coldSea;
    sf.albedo = mix(sf.albedo, vec3(0.13, 0.14, 0.15), off * 0.6);
    iceS = max(iceS, smoothstep(0.5, 0.58, g.fine * 0.5 + g.h4 * 0.3 + g.h5 * 0.2 + off * 0.25) * off * 0.85);
    sf.cloud = max(sf.cloud, off * (1.0 - iceS) * smoothstep(0.4, 0.7, wind) * 0.5);
    float tS = mix(1.0, frozenPackTone, clamp(smoothstep(-0.02, 0.1, eSea + 0.1 * rag) * (0.75 + 0.5 * g.h3) - 0.5 * thaw, 0.0, 1.0));
    float bS = (0.94 + 0.44 * streak * (1.0 + 0.5 * frozenDeep)) * (1.0 - (0.5 + 0.2 * frozenDeep) * (lead - gap));
    // land: the sheets; snow on the flats (it reaches further); bare rock on steep ground
    float sheet = smoothstep(-aa, aa, e + 0.12 * rag);
    float bare = mix(0.7 * smoothstep(0.035, 0.12, steep), 0.8 * smoothstep(0.06 - 0.018 * frozenDeep, 0.14 - 0.018 * frozenDeep, steep) * smoothstep(0.35, 0.75, g.alt), sheet);
    // the snow beyond the sheets: while the HUD still says Rehydration only on high ground, from its dry limit on
    // over the flats as well (frozenSnow, LivingWorld.qml)
    float reach = 0.12 * mix(smoothstep(0.35, 0.75, g.alt), 1.0, frozenSnow);
    sf.ice = mix(iceS, max(sheet, smoothstep(-aa - 0.005, aa + 0.005, e + reach + 0.3 * rag - 0.25 * steep)) * (1.0 - bare), g.land);

    float t = mix(tS, 0.3 - 0.3 * smoothstep(0.0, 0.55, g.alt), g.land);
    float b = mix(bS, 1.0 + 0.2 * streak * (1.0 + frozenDeep) - 0.12 * thaw - 0.06 * frozenDeep, g.land);
    vec3 col = (vec3(0.94, 0.96, 0.98) - vec3(0.44, 0.34, 0.22) * t) * b;
    // blue ice where the wind scours the sheets' snow off, on the heights (more of it in the deep freeze's hard winds)
    col = mix(col, vec3(0.62, 0.77, 0.92), smoothstep(0.66 - 0.05 * frozenDeep, 0.74 - 0.05 * frozenDeep, wind * 0.75 + rag * 0.25 + 0.125)
                                            * smoothstep(0.25, 0.6, g.alt) * sheet * g.land * (0.35 + 0.3 * frozenDeep));
    // melt ponds in a thaw: on the sea ice near its edge, on the land's low flat ice
    float pond = smoothstep(0.64, 0.68, g.h5 * 0.4 + g.fine * 0.6) * thaw
               * mix(edge, (1.0 - smoothstep(0.15, 0.5, g.alt)) * (1.0 - smoothstep(0.03, 0.08, steep)), g.land);
    col = mix(col, vec3(0.10, 0.22, 0.36), pond * 0.85);
    // far, weak suns: the light's own colour taken out of the ice first (neutral by about 0.6), and a cold blue-white
    // put in (more of it the stronger frozenColdLight). Only by day: at night there is no light colour to take out.
    float lum = dot(L.Ef, vec3(0.3, 0.59, 0.11));
    float k = frozenColdLight * smoothstep(0.0, 0.05, lum);
    vec3 tint = clamp(L.Ef / max(lum, 1e-4), vec3(0.6), vec3(1.6));
    col *= mix(vec3(1.0), 1.0 / tint, min(k * 1.6, 1.0)) * max(mix(vec3(1.0), vec3(0.85, 0.96, 1.15), k), vec3(0.3));
    // at night: frozenNight below 1 darkens the ice towards black (0: a quarter of its starlight, and no sheen).
    // By the light there, so that twilight past the day/night line still lights the ice fully
    float night = 1.0 - smoothstep(0.0, 0.04, lum);
    col *= 1.0 - night * 0.75 * (1.0 - min(frozenNight, 1.0));
    sf.albedo = mix(sf.albedo, col, sf.ice);
    sf.iceGloss = mix(0.4, 0.15, g.land) + 0.4 * pond;
    // starlight on the ice at night: the land's snow most, towards the limb more (a sheen), more in the deep freeze
    float r = 1.0 - g.mu;
    // (brighter than 1: towards a moonlit blue-white, and the snow's own texture shows)
    vec3 glow = mix(sky, vec3(dot(sky, vec3(0.33))) * vec3(0.85, 0.95, 1.15), clamp(frozenNight - 1.0, 0.0, 1.0) * 0.6);
    sf.emission += glow * (sf.ice * (0.3 + 0.5 * g.land) * (1.0 + 0.5 * frozenDeep) * frozenNight * night
                           * (0.5 + 1.3 * r * r) * (1.0 - 0.6 * sf.cloud) * dot(col, vec3(0.4)));
}
// ==== FROZEN end ====

// ==== CIVILIZATION begin ====
// City lights where the daylight is weak (the night side, twilight, under a far sun) while a civilization lives and is
// hydrated (the HUD's log and its state line), and the flare of its death.
// Where people live (`pop`): lowland, more near the coast, more in some regions than others; away from the poles, the
// polar caps' band and the ice, never on ice. How far they have spread (civSpread: the civilization's age, and how far
// the cities are lit again after a dehydration) lowers the bar a settlement field has to clear: a few cores at first,
// then clusters, then a web with roads leading out of it. The field is the terrain's own finer octaves (city-sized
// patches over clusters of them), each turned upside down or not by the civilization, so each one founds its cities
// elsewhere. What shows, as in night photographs from orbit:
//   * point lights: lattices of cells, at most one light in each round a point jittered well inside it, at its own
//     brightness; thick in the cores, sparse at the edges, strung along the roads. Each light ~2 px across at any
//     range (two lattices an octave apart, chosen by the pixel size, the finer fading in as you come closer); none from
//     far. Steady: a light is fixed to the ground and always wider than a pixel
//   * under them a dim glow of the built-up land (stronger where there are no points, from far, so the light keeps its
//     average), broken into districts close up by the terrain's fine detail and one octave of grain; whiter in the
//     cores but never clipped. The colour is the scene's: the HUD's blue at the thin edges, cyan, near white in the points
// Uniforms (LivingWorld.qml, CIVILIZATION block):
//   lights     0..1 the gate (world.js): 0 = all dark. Falling from 1 it is also the clock of the wave that puts
//              them out: each place goes dark at its own moment, ordered by civOrder
//   civSpread  x: how far the civilization has spread with its age (0.12 newborn .. ~1); y: how far it is lit again
//              after the lights came back (0 = a few cores .. 1)
//   civSeed    xyz 0 or 1: which octaves of the field are turned upside down (its own pattern); w: its regions
//   civOrder   the wave's order, weights of: bands across civDir (a tear), latitude (cold), cluster by cluster, region by region
//   civDir     drawing space: the star that tore it, or the brightest sun
//   civBoom    the death: seconds since the HUD's log recorded it, -1 none. A flare front sweeps over the land where the
//              dead civilization's cities were (lit or long dark), each place flashing at its own moment 0.2 .. 0.65 s
//              in, in the order civBoomOrder / civBoomDir (as civOrder / civDir, for the cause of the death), in the
//              colour civBoomTint (a white-cyan flash; the HUD's blue for a freeze). Its own term, not city light
//   civRate    1 / (the lights' falling time (world.js CIVILIZATION_PACE) * ln 2): the wave's clock, per second
//   civCold    0..1 how cold it is for them (world.js): people keep away from the poles and the ice, further as it cools
// Shared, read: capLine (HABITABLE: where the polar caps reach down to).
// one lattice of point lights at q (cells), seed: which lattice; n: the ground's normal in the same frame; w: a light's
// radius (sigma) in cells; dens: how many stand here (0..1). Returns the light here and that light's own brightness
vec2 civPoint(vec3 q, float seed, vec3 n, float w, float dens)
{
    vec3 ci = floor(q);
    vec3 h = fract((ci + seed) * vec3(0.1031, 0.1030, 0.0973));  // its numbers (hash without sine, D. Hoskins)
    h += dot(h, h.yzx + 33.33);
    h = fract((h.xxy + h.yzz) * h.zyx);
    // round a point within 0.2 of the cell's middle; as seen on the ground's slice through the lattice (a little dimmer
    // the further the slice passes from its point)
    vec3 d = q - ci - 0.5 - (h - 0.5) * 0.4;
    float dr = dot(d, n);
    float b = fract(h.x * 13.7 + h.y * 7.3);
    return vec2(exp2(-0.72 * (dot(d, d) - 0.92 * dr * dr) / (w * w)) * smoothstep(h.z - 0.05, h.z + 0.02, dens), b);
}
void civilizationSurface(in WGeo g, in WLight L, inout WSurface sf)
{
    bool cityOn = lights * exp2(0.65 * civRate) > 1.0;               // (else the wave below has put out every place)
    bool boomOn = civBoom >= 0.0;
    if (!(cityOn || boomOn) || L.day >= 0.3) return;
    // where the land suits them (low, near a coast, their regions), and of that where they live now: not on the ice, not
    // near the poles or in the polar caps' band, further from them as it cools. The death's flare (alone: the lights
    // long out) shows the dead civilization's cities where they had been, as far as they had spread, under ice or not
    float pop = g.land * (1.0 - smoothstep(0.2, 0.8, g.alt))
              * (0.35 + 0.3 * (1.0 - smoothstep(0.0, 0.1, g.h - level)) + 0.45 * smoothstep(0.3, 0.7, mix(g.h3, g.h4, 0.5) + civSeed.w));
    float reach = min(0.95 - 0.75 * civCold, capLine - 0.06);
    pop *= cityOn ? (1.0 - smoothstep(0.0, 0.15, sf.ice)) * (1.0 - smoothstep(reach - 0.3, reach, g.polar)) : 1.0 - smoothstep(0.65, 0.95, g.polar);
    if (pop <= 0.003) return;
    pop *= civSpread.x * (cityOn ? 0.25 + 0.75 * civSpread.y : 1.0);
    // the settlement field and its bar (the two octaves fade out as their cells shrink from 3 to 1.5 px, like g.fine's)
    float c = mix(g.fine, 1.0 - g.fine, civSeed.x) + (mix(g.h5, 1.0 - g.h5, civSeed.y) - 0.5) * 0.6 * (1.0 - smoothstep(0.333, 0.667, 28.6 * g.px))
            + (mix(g.h4, 1.0 - g.h4, civSeed.z) - 0.5) * 0.4 * (1.0 - smoothstep(0.333, 0.667, 14.3 * g.px));
    float bar = 0.92 - 0.55 * pop;
    // the edge: about a pixel of the field's own slope close up; from far, as wide as the part of the field that is no
    // longer resolved (g.fine's octaves fading out), so that the light keeps its average instead of vanishing or flaring
    float edge = min(max(max(0.03, 40.0 * g.px), 0.2 * clamp((g.px * 1460.0 - 1.0) * 0.25, 0.0, 1.0)), 0.25);
    if (c < bar - 0.12 - edge) return;                              // nothing lit near: most of the land
    // the glow: districts close up (the terrain's fine detail and a grain once it is resolved, at least ~2 px)
    float gcell = 1.0 / (600.0 * max(g.px, 1e-7));
    float gr = (mix(g.fine, 1.0 - g.fine, civSeed.x) - 0.5) * 1.5 + (gcell > 1.5 ? (n3(rot * g.p * 21.0) - 0.5) * 1.6 * smoothstep(1.5, 3.0, gcell) : 0.0);
    float lit = smoothstep(bar - edge, bar + edge, c + gr * 0.12);
    float lift = smoothstep(bar, bar + 0.25, c);                    // denser towards the middle of a cluster
    float core = smoothstep(bar + 0.14, bar + 0.32, c);
    // roads: thin lines leading out of the clusters into the land round them (a middle contour of the two finest terrain
    // octaves), ~0.0003 radii wide but never narrower than a pixel (dimmed instead)
    float rd = max(0.002, 6.0 * g.px);
    float road = (1.0 - smoothstep(rd * 0.4, rd, abs(mix(g.h4, g.h5, 0.5) - 0.5 + civSeed.w * 0.2))) * (0.002 / rd)
               * smoothstep(bar - 0.12, bar - 0.03, c) * (1.0 - lit);
    // the point lights: two lattices an octave apart, chosen by the pixel size so that their cells are 3.5 to 14 px and
    // each light ~0.9 px in radius whatever the range; the finer fades in as the coarser fades out (as you come
    // closer, more lights appear, as in a photograph's finer grain). None from far (under ~0.01 radii cells).
    float lk = log2(1.0 / (700.0 * max(g.px, 1e-7)));              // in octaves: cells of 7 px at 0
    float pw = smoothstep(-1.0, 0.0, lk);
    vec3 pts = vec3(0.0);
    if (pw > 0.0) {
        float k = max(floor(lk), 0.0), t = clamp(lk - k, 0.0, 1.0);
        float fa = 100.0 * exp2(k);                                 // the coarser lattice's cells per radius
        float wa = 0.9 * fa * max(g.px, 1e-7);                      // 0.9 px in its cells (half that in the finer one's)
        float dens = lit * (0.4 + 0.6 * lift) + min(road * 3.0, 1.0) * 0.8 + 0.03 * pop;     // how many stand here
        vec2 a = civPoint(g.s * fa, k * 113.0 + civSeed.w * 731.0, g.s, wa, dens);
        vec2 f = civPoint(g.s * fa * 2.0, k * 113.0 + 113.0 + civSeed.w * 731.0, g.s, wa * 2.0, dens);
        float wA = (1.0 - t) * pw, wB = t * pw;
        pts = mix(vec3(0.10, 0.80, 0.82), vec3(0.80, 1.00, 1.00), a.y * a.y) * (a.x * (0.45 + 1.9 * a.y * a.y) * wA)
            + mix(vec3(0.10, 0.80, 0.82), vec3(0.80, 1.00, 1.00), f.y * f.y) * (f.x * (0.45 + 1.9 * f.y * f.y) * wB);
    }
    // the glow, dim under the points, at full strength where there are none; whiter in the cores, never clipped
    vec3 glow = mix(vec3(0.07, 0.48, 0.80), vec3(0.06, 0.70, 0.66), lift) * (lit * (0.3 + 0.7 * lift) * max(1.0 + 0.7 * gr, 0.1))
              + vec3(0.12, 0.22, 0.22) * (core * core);
    glow = glow * mix(1.0, 0.32, pw) + vec3(0.05, 0.55, 0.55) * (road * mix(1.0, 0.4, pw));
    glow /= 1.0 + 0.6 * max(glow.g, glow.b);                       // a soft shoulder: the dense cores never clip
    // the wave: each place goes dark at its own moment as the gate falls, `p` = how far it still is from its moment
    // (> 1.5 on, < 1 dark): in bands sweeping across civDir (a tear), from the poles (cold), cluster by cluster, region
    // by region (both stepped, so that whole places go out at once). (While the gate is high every place has p >= 3.)
    float on = cityOn ? 1.0 : 0.0;
    vec4 orderIn = vec4(fract(dot(g.n, civDir) * 6.0), g.lat, floor(g.h5 * 7.0) * 0.1667, floor(g.h4 * 5.0) * 0.25);
    if (cityOn && lights * exp2(0.2 * civRate) < 3.0) {
        float p = lights * exp2((0.65 - 0.45 * clamp(dot(civOrder, orderIn), 0.0, 1.0)) * civRate);   // moments 0.2 .. 0.65 s
        on = clamp((p - 1.0) * 2.0, 0.0, 1.0);
    }
    // the death's flare: each place flashes as the front passes (at the moment its lights would go out: 0.2 .. 0.65 s)
    float flash = 0.0;
    if (boomOn) {
        orderIn.x = fract(dot(g.n, civBoomDir) * 6.0);
        float tOff = 0.65 - 0.45 * clamp(dot(civBoomOrder, orderIn), 0.0, 1.0);
        flash = smoothstep(tOff - 0.12, tOff - 0.02, civBoom) * (1.0 - smoothstep(tOff, tOff + 0.2, civBoom));
    }
    // dusk: on where the daylight is weak (the night side, twilight, a far sun's dim light): the cores first, from where
    // the suns give 0.3 down; the dimmer places from 0.12 down
    float dusk = 1.0 - smoothstep(0.04 + 0.1 * core, 0.12 + 0.18 * core, L.day);
    // under cloud dimmed; towards the limb they fade into the long way through the air (never lighting up the horizon)
    float seen = g.land * (1.0 - 0.7 * sf.cloud) * smoothstep(0.03, 0.2, g.mu) * dusk;
    sf.emission += (glow + pts) * (on * seen * (1.0 - sf.ice))
                 + (civBoomTint * (lit * (0.6 + 1.4 * lift) + 0.2 * pop) + pts * 2.0) * (flash * 2.2 * seen);
}
// ==== CIVILIZATION end ====

// The rim's profile across the limb, integrated: u = 1 - q (> 0 inside the edge), H = the scale height outside.
// Outside exp(u / H); inside 0.85 exp(-mu / 0.10) with mu ~ sqrt(2u) (the haze over the ground seen edge-on), whose
// slope is infinite at the edge. The rim is the average of the profile over the pixel, (G(u + px/2) - G(u - px/2)) / px,
// so the brightest line along the limb is never thinner than a pixel and does not bead or crawl.
float rimG(float u, float H)
{
    float v = sqrt(2.0 * max(u, 0.0));
    return H * exp(min(u, 0.0) / H) + 0.85 * (0.01 - 0.1 * exp(-v / 0.1) * (v + 0.1));
}
// the airglow layer's path length for a ray whose closest approach to the centre is q radii (lo, hi = the layer's
// inner and outer radius, squared): through it twice past the edge, once in front of the ground
float airPath(float q, float lo, float hi)
{
    float qq = q * q;
    return (sqrt(max(hi - qq, 0.0)) - sqrt(max(lo - qq, 0.0))) * (q < 1.0 ? 1.0 : 2.0);
}

void MAIN()
{
    vec3 ro = CAMERA_POSITION;
    vec3 rd = normalize(vWorld - ro);
    vec3 oc = ro - vCentre;
    float b = dot(oc, rd);
    float d2 = max(dot(oc, oc) - b * b, 0.0);       // the ray's closest approach to the centre, squared
    float q = sqrt(d2) / vRad;                      // ... in radii: 1 at the planet's edge
    float pixel = max(fwidth(q), 1e-5);
    // the surface point's normal; outside the edge, the direction of the closest approach. The point in the planet's
    // own frame and its screen-space derivatives are taken here, before any branch, so that they are defined for
    // every pixel of a 2x2 quad
    vec3 n = normalize(oc + rd * (-b - sqrt(max(vRad * vRad - d2, 0.0))));
    vec3 sN = (surf * vec4(n, 0.0)).xyz;
    vec3 dsdx = dFdx(sN);
    vec3 dsdy = dFdy(sN);
    if (q > 1.09 || b > 0.0) {
        FRAGCOLOR = vec4(0.0);
        return;
    }
    float cover = clamp((1.0 - q) / pixel + 0.5, 0.0, 1.0);
    float mu = max(dot(n, -rd), 0.0);

    float x0 = dot(n, l0);
    float x1 = dot(n, l1);
    float x2 = dot(n, l2);

    // The air: the horizon itself, a thin band of the HUD's blue along the limb (rimCol), on the lit side
    // only, much brighter towards a sun (forward scattering: a sun low behind the limb sets it alight).
    // Outside the edge it falls off over a scale height of `rimHeight` planet radii; inside, a haze over
    // the ground seen edge-on. The same from far (a thin rim round the disc) and from low orbit (the band
    // along the horizon arc).
    float rim = 1.0 - mu;
    float u = 1.0 - q;
    float band = ((rimG(u + 0.5 * pixel, rimHeight) - rimG(u - 0.5 * pixel, rimHeight)) / pixel
                  + 0.15 * rim * rim * rim * clamp(u / pixel + 0.5, 0.0, 1.0)) * air * rimGain;
    vec3 col = vec3(0.0);
    if (band > 0.002) {
        vec3 c = max(vec3(dot(rd, l0), dot(rd, l1), dot(rd, l2)), 0.0);
        vec3 f = c * c; f *= f; f *= f;                 // ^8: forward scattering, a glow round a sun near the limb
        vec3 x = vec3(x0, x1, x2);
        // lit side only: from a little past the day/night line (twilight) to full day
        vec3 w = smoothstep(vec3(-0.12), vec3(0.25), x) * (1.0 + 4.0 * f);
        // twilight in the air past the day/night line: the same band, lit by suns just under the horizon, a tenth as
        // bright and fading out over 10..20 degrees into the night (brighter towards the sun's side)
        w += exp(min(x + 0.06, 0.0) / 0.08) * (1.0 - smoothstep(vec3(-0.06), vec3(0.05), x)) * (1.0 + 3.0 * f) * 0.1;
        vec3 sum = (k0 * w.x + k1 * w.y + k2 * w.z) * band;
        // tone-mapped by its brightness: as it was up to 0.6, then easing towards 1, so that however strong or many
        // the suns it stays a thin line of the HUD's blue and never swells into a white band
        float Y = dot(sum, vec3(0.3, 0.59, 0.11));
        float T = Y < 0.6 ? Y : 0.6 + 0.4 * (1.0 - exp((0.6 - Y) / 0.4));
        col = rimCol * sum * (T / max(Y, 1e-5));
        // the flare: where a sun stands at the limb, a narrow hot spot right on the edge, a few degrees wide, in the
        // sun's own light and brighter than white (it feeds the scene's glow). Its height profile is never thinner
        // than about a pixel.
        vec3 f2 = f * f; f2 *= f2; f2 *= f2;            // ^128
        float sg = max(0.35 * rimHeight, pixel);
        float fl = exp(-(u * u) / (sg * sg)) * air * rimGain;
        col += (k0 * f2.x * smoothstep(-0.05, 0.1, x0) + k1 * f2.y * smoothstep(-0.05, 0.1, x1) + k2 * f2.z * smoothstep(-0.05, 0.1, x2))
               * vec3(1.0, 0.96, 0.9) * (5.0 * fl);
    }
    // Airglow (shared): the night side's own faint light, a thin layer of the air glowing at about 1.3 % of the
    // radius up (Earth's ~85 km). Seen edge-on it is a thin line just over the night limb; below it, in front of the
    // ground, a much fainter haze. Its brightness is the path length through the layer (exact for a spherical
    // shell), widened to at least a pixel and kept dim; hidden where any sun lights that part of the limb.
    {
        const float AH = 0.013, AW = 0.0022;                           // the layer's height and half thickness, radii
        float aw = max(AW, 0.7 * pixel);
        float lo = (1.0 + AH - aw) * (1.0 + AH - aw), hi = (1.0 + AH + aw) * (1.0 + AH + aw);
        // averaged over the pixel (four taps across it): its edges, and the step at the limb, stay smooth
        float path = 0.25 * (airPath(q - 0.375 * pixel, lo, hi) + airPath(q - 0.125 * pixel, lo, hi)
                           + airPath(q + 0.125 * pixel, lo, hi) + airPath(q + 0.375 * pixel, lo, hi));
        float peak = 2.0 * sqrt(hi - (1.0 + AH) * (1.0 + AH));        // the path through it at its own height
        float lit = clamp(k0.g * smoothstep(-0.2, 0.1, x0) + k1.g * smoothstep(-0.2, 0.1, x1) + k2.g * smoothstep(-0.2, 0.1, x2), 0.0, 1.0);
        col += mix(rimCol, vec3(0.55, 0.95, 0.90), 0.3) * (0.1 * path / peak * sqrt(AW / aw) * air * 2.0 * (1.0 - lit) * airGlow);
    }

    // The ground is worked out on and right round the planet (a few pixels past the edge too), so that every
    // 2x2 quad at the limb computes it and the screen-space derivatives below stay defined there.
    if (q < 1.0 + 3.0 * pixel) {
        // ── the terrain, in the planet's own turning frame ──
        WGeo g;
        g.n = n;
        g.rd = rd;
        g.mu = mu;
        g.s = sN;
        // the ground's pixel size: measured (length(fwidth(g.s))), but near the limb from the sphere itself (one pixel of
        // q over mu): the measured one is constant over each 2x2 quad and halves from one quad to the next there, and
        // everything that fades with it (the finest octaves, the clouds' detail) would come out in blocks along the edge
        float pxM = length(abs(dsdx) + abs(dsdy));
        g.px = mix(pixel / max(mu, 0.02), pxM, smoothstep(0.15, 0.35, mu));
        // the relief's share of each octave, by the width of its lattice cell in pixels (see "relief" below):
        // in log2 pixels, on from 1 to 2 (2..4 px), off from 7 to 8 (128..256 px)
        float lc = log2(1.0 / max(g.px, 1e-6) / 1.7);
        #define RELIEF_W(k) (clamp(lc - 1.0 - (k), 0.0, 1.0) * clamp(8.0 - lc + (k), 0.0, 1.0))
        vec3 p = g.s * 1.7 + seed;
        g.bend = n3p(p * 0.9 + 3.1) - 0.5;                              // precise: it moves every finer octave
        p += g.bend * vec3(0.9, 0.6, -0.8);                             // bend the lattice: coasts instead of blobs
        float o = n3(p);
        float h = o * 0.52;
        // (the two coarsest octaves stay out of the relief: their cells are wider than 128 px everywhere the
        // relief shows, the satellite's views, so their share would be 0 there anyway)
        p = rot * p * 2.02;
        o = n3(p);
        h += o * 0.26;
        p = rot * p * 2.03;
        g.h3 = n3(p);
        p = rot * p * 2.01;
        g.h4 = n3(p);
        p = rot * p * 2.04;
        g.h5 = n3(p);
        h += g.h3 * 0.13 + g.h4 * 0.065 + g.h5 * 0.035;
        float hRelief = g.h3 * 0.13 * RELIEF_W(2.036) + g.h4 * 0.065 * RELIEF_W(3.043) + g.h5 * 0.035 * RELIEF_W(4.072);
        // close up (the satellite, the dive): four more octaves, each only once it is wider than ~2 px on screen
        vec3 qd = rot * p * 2.03;
        g.fine = detail(qd, 1.0 / (length(fwidth(qd)) + 1e-6), 4);
        h += (g.fine - 0.5) * 0.07;
        g.h = h;
        g.p = p;
        // the coast: as soft as the old 0.006 far away, down to about a pixel close up
        float coast = clamp(fwidth(h) * 1.5, 0.0008, 0.006);
        g.land = smoothstep(level - coast, level + coast, h);
        // ── relief: the height field as a bump on the normal (Mikkelsen 2010, the surface gradient from
        // screen-space derivatives: no extra fetches). Land only, the open sea stays flat; it fades out at
        // the limb (grazing views) and from far away. Each octave takes part only while one of its lattice
        // cells spans between ~2 and ~150 pixels: the texture unit interpolates with 8-bit weights, so the
        // slope of a cell much wider than 256 pixels comes out as a staircase (stripes), and one narrower
        // than 2 pixels as noise. Close up the relief is the finer octaves', from far the coarser ones'. ──
        hRelief += (g.fine - 0.5) * 0.07 * RELIEF_W(5.094);            // (accumulated with the octaves above)
        // worked out in the planet's own frame (s, a unit sphere), with the point's derivatives taken at the start
        float H = hRelief * reliefDepth;
        float dhdx = dFdx(H);
        float dhdy = dFdy(H);
        // the gradient along the two screen directions (the pixel's footprint is close enough to square that
        // the full surface-gradient construction, with its cross products, buys nothing visible here)
        vec3 grad = dhdx * dsdx / max(dot(dsdx, dsdx), 1e-30) + dhdy * dsdy / max(dot(dsdy, dsdy), 1e-30);
        grad -= g.s * dot(grad, g.s);
        // (a quad across the limb, or a degenerate one, has no usable gradient: then no relief at all)
        float gl = dot(grad, grad);
        g.slope = gl < 1e6 ? sqrt(gl / (1.0 + gl)) : 0.0;              // = sin of the angle between n and n - grad
        float relief = q < 1.0 && gl < 1e6 ? g.land * smoothstep(0.03, 0.25, mu) * (1.0 - smoothstep(0.004, 0.02, pxM)) : 0.0;   // (the measured size: as before)
        // the light leans with the slope towards (or away from) each sun, and the three are averaged by how much light
        // each gives there. (Not one mean direction for all three: with the suns on different sides of the planet their
        // mean points sideways or below the horizon, and lit the relief as a raking light that is not there, in hard
        // bands across it: streaks radiating from the horizon's vanishing point.) The relief is a shading, not cast
        // shadows. Per sun, to first order dot(normalize(s - grad), l) / dot(s, l) = 1 - dot(grad, l) / dot(s, l),
        // kept from blowing up near its day/night line: as if it stood at least about 12 degrees high (lower, with no
        // cast shadows, the slopes towards it come out as hard bands across its light).
        vec3 gradD = (vec4(grad, 0.0) * surf).xyz;                       // the gradient in the space the suns are in
        vec3 lw = vec3(soft0(x0, soft.x) * k0.g, soft0(x1, soft.y) * k1.g, soft0(x2, soft.z) * k2.g);
        vec3 tilt = clamp(vec3(dot(gradD, l0), dot(gradD, l1), dot(gradD, l2)) / max(vec3(x0, x1, x2), 0.2), -2.0, 1.0);
        g.lean = 1.0 - relief * dot(lw, tilt) / max(lw.x + lw.y + lw.z, 1e-6);

        g.alt = clamp((h - 0.5) * 4.5, 0.0, 1.0);
        g.depth = clamp((level - h) * 7.0, 0.0, 1.0);
        g.basin = 1.0 - smoothstep(0.47, 0.50, h);
        g.lat = abs(g.s.y);
        g.polar = g.lat + (g.h4 - 0.5) * 0.22 + g.alt * 0.25 * g.land - (1.0 - g.land) * 0.10;
        g.season = g.s.y * season;


        // ── the sunlight there ──
        WLight L;
        float d0 = soft0(x0, soft.x);
        float d1 = soft0(x1, soft.y);
        float d2s = soft0(x2, soft.z);
        L.d = vec3(d0, d1, d2s);
        // low suns shine through more air: redder (by the sun's height over the smooth ground, not the slope)
        vec3 dusk = vec3(1.0, 0.56, 0.30);
        float r0 = clamp(1.0 - x0 * 4.0, 0.0, 1.0);
        float r1 = clamp(1.0 - x1 * 4.0, 0.0, 1.0);
        float r2 = clamp(1.0 - x2 * 4.0, 0.0, 1.0);
        // far, weak suns (farWash > 0): their colours washed towards white, the same on everything (ground, sea, ice,
        // cloud): the soft light of distant suns rather than the orange of the near ones. The rim keeps k0..k2.
        const vec3 LUM = vec3(0.3, 0.59, 0.11);
        vec3 c0 = mix(k0, vec3(dot(k0, LUM)), farWash);
        vec3 c1 = mix(k1, vec3(dot(k1, LUM)), farWash);
        vec3 c2 = mix(k2, vec3(dot(k2, LUM)), farWash);
        L.Ef = c0 * d0 * mix(vec3(1.0), dusk, air * r0 * r0)
             + c1 * d1 * mix(vec3(1.0), dusk, air * r1 * r1)
             + c2 * d2s * mix(vec3(1.0), dusk, air * r2 * r2);
        // twilight: past the day/night line the air overhead still catches a sun, and lights the ground softly, warm
        // at first, then the sky's blue, fading out over 10..20 degrees into the night; never more than 5 % of the
        // sun's light, and not counted as daylight (L.day)
        {
            vec3 x = vec3(x0, x1, x2);
            vec3 tw = exp(min(x, 0.0) / 0.12) * (1.0 - smoothstep(vec3(-0.02), vec3(0.06), x)) * 0.05 * air * 2.0;
            vec3 blue = smoothstep(vec3(0.02), vec3(-0.1), x);
            L.Ef += c0 * tw.x * mix(vec3(1.0, 0.72, 0.5), rimCol, blue.x)
                  + c1 * tw.y * mix(vec3(1.0, 0.72, 0.5), rimCol, blue.y)
                  + c2 * tw.z * mix(vec3(1.0, 0.72, 0.5), rimCol, blue.z);
        }
        L.E = L.Ef * g.lean;
        L.day = d0 * k0.g + d1 * k1.g + d2s * k2.g;

        // ── the surface: the four versions, in order ──
        WSurface sf;
        sf.sea = vec3(0.0);
        sf.ground = vec3(0.0);
        sf.albedo = vec3(0.0);
        sf.ice = 0.0;
        sf.cloud = 0.0;
        sf.cloudCol = vec3(1.0);
        sf.emission = vec3(0.0);
        sf.waterGloss = 1.0;
        sf.iceGloss = 0.25;
        habitableSurface(g, L, sf);
        burningSurface(g, L, sf);
        sf.albedo = mix(sf.sea, sf.ground, g.land);
        frozenSurface(g, L, sf);
        civilizationSurface(g, L, sf);

        // ── lit ──
        float water = (1.0 - g.land) * (1.0 - sf.ice);
        // the glint of each sun on water and ice (skipped where there is nothing to glint: dry land, night, cloud).
        // Water: the sun's own reflection, a little blurred by the waves (a few degrees, much brighter than white),
        // in a faint wide sheen; ice: a broad, weak glare.
        float glossW = water * sf.waterGloss * (1.0 - sf.cloud);
        float glossI = sf.ice * sf.iceGloss * (1.0 - sf.cloud);
        vec3 glint = vec3(0.0);
        if ((glossW + glossI) * L.day > 0.0005) {
            vec3 nh = max(vec3(dot(n, normalize(l0 - rd)), dot(n, normalize(l1 - rd)), dot(n, normalize(l2 - rd))), 0.0);
            vec3 spec = glossI * pow(nh, vec3(70.0)) + glossW * (0.08 * pow(nh, vec3(150.0)) + 2.0 * pow(nh, vec3(1500.0)));
            float fres = 0.04 + 0.96 * rim * rim * rim * rim * rim;
            glint = (c0 * spec.x * d0 + c1 * spec.y * d1 + c2 * spec.z * d2s) * (0.5 + 5.0 * fres);
        }
        // the night side is not quite black: starlight shows cloud and ice; dark seas stay dark.
        // The ground is lit on its relief, the cloud over it on the smooth sphere.
        vec3 lit = mix(sf.albedo * (L.E + sky), sf.cloudCol * (L.Ef + sky), sf.cloud) + glint;

        if (cover > 0.0)                                // (pixels past the edge: their derivatives may be garbage)
            col += (lit + sf.emission) * cover;
    }
    FRAGCOLOR = vec4(col, cover);
}
