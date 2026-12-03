// Cosmos's stars: one point per star, each made here from its own index and the catalogue's settings,
// so the sky needs no star data and no time to build it. The points are one small mesh of pointBatch
// drawn again and again (instanced): a star's index is the copy's (INSTANCE_INDEX) times pointBatch plus
// the point's own (gl_VertexIndex); the last copy's points past starCount are dropped. The same index
// and settings always give the same star. Three kinds, by index:
//   * the first anchorCount: bright stars spread evenly over the sky (a jittered spiral lattice), so
//     every view has a few, with their soft glow and subtle spikes
//   * the next clusterCount x clusterSize: open clusters, compact groups of young (bluer) stars, a
//     Gaussian clusterSpread radians wide around a centre near the band
//   * the rest: a share `bandShare` crowds along the band (the frame's equator, a Gaussian
//     bandSigma radians wide; a third of those towards the bulge), the rest uniform on the sphere
//   * light: fmin u^(-1/slope) for a uniform u: many faint, few bright; the core is held at fmax,
//     the stars whose light goes past spikeFrom get spikes
//   * colour by temperature, blue-white .. white .. orange
// The sprite is drawn by cosmos-stars.frag; the per-star dims are worked out here: exposure and the
// flicker (starGain), the under-plane tint and the dark patches behind the HUD.
VARYING vec4 vCol;          // tint x light, the spikes' strength
VARYING float vSize;        // the sprite's size, px
VARYING float vWing;        // the soft glow around a bright star's core

uint mix32(uint x)
{
    x ^= x >> 16u; x *= 0x7feb352du; x ^= x >> 15u; x *= 0x846ca68bu; x ^= x >> 16u;
    return x;
}
float rnd(uint i, uint k) { return (float(mix32(i * 16u + k + mix32(uint(starSeed))) >> 8u) + 0.5) / 16777216.0; }

vec3 starTint(float t)
{
    vec3 hot = vec3(0.68, 0.80, 1.0), mid = vec3(1.0, 0.96, 0.90), cool = vec3(1.0, 0.68, 0.42);
    vec3 c = t < 0.5 ? mix(hot, mid, t * 2.0) : mix(mid, cool, t * 2.0 - 1.0);
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    return mix(vec3(l), c, starSat) / l;
}

// How much of the dark patch behind a HUD text group (zone = x0, x1, y0, y1; x in screen heights from
// the middle, y from the top) lies on point p: a box rounded as far as it goes (so it reads as a soft
// blob, never a rectangle), 1 inside, feathered over hudSoft outside. The same in all three shaders.
float hudPatch(vec2 p, vec4 z)
{
    vec2 b = vec2(z.y - z.x, z.w - z.z) * 0.5;
    float rad = min(b.x, b.y);
    vec2 q = abs(p - vec2(z.x + z.y, z.z + z.w) * 0.5) - b + rad;
    float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - rad;
    return 1.0 - smoothstep(-0.3 * hudSoft, hudSoft, d);
}

void MAIN()
{
    uint i = uint(INSTANCE_INDEX) * uint(pointBatch) + uint(gl_VertexIndex);
    if (i >= uint(starCount)) {                                // the last copy's points past the catalogue
        vCol = vec4(0.0); vSize = 1.0; vWing = 0.0;
        POINT_SIZE = 1.0;
        POSITION = vec4(2.0, 2.0, 2.0, 1.0);
        return;
    }
    const float PI = 3.14159265;
    float lon = 2.0 * PI * rnd(i, 0u);
    vec3 dir;
    uint nA = uint(anchorCount), nC = uint(clusterCount) * uint(clusterSize);
    float raw = fmin * pow(rnd(i, 7u), -1.0 / slope);
    float temp = pow(rnd(i, 8u), 0.9);
    if (i < nA) {
        // an anchor: the i-th point of a golden-angle spiral over the sphere, nudged a little
        float y = 1.0 - 2.0 * (float(i) + 0.2 + 0.6 * rnd(i, 2u)) / float(nA);
        float r = sqrt(max(0.0, 1.0 - y * y)), a = float(i) * 2.39996323 + 0.5 * (rnd(i, 3u) - 0.5);
        dir = vec3(r * cos(a), y, r * sin(a));
        raw = anchorLight * (1.0 + 1.5 * rnd(i, 4u));
    } else if (i < nA + nC) {
        // an open cluster's member: its centre from the cluster's index, near the band but off its middle
        uint c = (i - nA) / uint(clusterSize);
        float clat = (rnd(c, 9u) < 0.5 ? -1.0 : 1.0) * (0.06 + 0.16 * rnd(c, 10u));
        float clon = 2.0 * PI * (float(c) + 0.25 + 0.5 * rnd(c, 11u)) / max(1.0, clusterCount);
        vec3 cc = vec3(cos(clat) * cos(clon), sin(clat), cos(clat) * sin(clon));
        vec3 e1 = normalize(cross(cc, vec3(0.0, 1.0, 0.0))), e2 = cross(e1, cc);
        vec2 g = sqrt(-2.0 * log(rnd(i, 2u))) * vec2(cos(2.0 * PI * rnd(i, 3u)), sin(2.0 * PI * rnd(i, 3u)));
        dir = normalize(cc + clusterSpread * (g.x * e1 + g.y * e2));
        raw = 3.0 * fmin * pow(rnd(i, 7u), -1.0 / 1.1);         // brighter than the field, a few very bright
        temp *= 0.45;                                          // young: blue-white
    } else if (rnd(i, 1u) < bandShare) {
        float g = sqrt(-2.0 * log(rnd(i, 2u))) * cos(2.0 * PI * rnd(i, 3u));
        float lat = clamp(g * bandSigma, -1.5, 1.5);
        float lb = rnd(i, 4u) < 0.35 ? 0.47 * 2.0 * PI + 0.35 * sqrt(-2.0 * log(rnd(i, 5u))) * cos(2.0 * PI * rnd(i, 6u)) : lon;
        dir = vec3(cos(lat) * cos(lb), sin(lat), cos(lat) * sin(lb));
    } else {
        float y = 2.0 * rnd(i, 2u) - 1.0, r = sqrt(max(0.0, 1.0 - y * y));
        dir = vec3(r * cos(lon), y, r * sin(lon));
        raw *= fieldGain;                                      // the even scatter, a little brighter: rich wherever it looks
    }
    vec3 tint = starTint(temp);

    vec4 p = INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(dir, 1.0);
    p.xy *= zoom;
    float light = min(fmax, raw) * starGain;
    float spikes = raw > spikeFrom ? spikeAmt * min(3.0, 1.0 + log(raw / spikeFrom)) * starGain : 0.0;
    if (underAmt > 0.0) {
        vec3 w = normalize((INSTANCE_MODEL_MATRIX * vec4(dir, 0.0)).xyz);
        tint *= mix(vec3(1.0), holo * 0.6 + vec3(0.5), underAmt * smoothstep(0.2, -0.8, planeH + underDist * dot(w, planeN)));
    }
    if (hudDim > 0.0 && p.w > 0.0) {
        vec2 q = vec2(p.x / p.w * 0.5 * aspect, 0.5 - 0.5 * p.y / p.w);
        float k = max(max(hudPatch(q, hz0), hudPatch(q, hz1)), max(hudPatch(q, hz2), hudPatch(q, hz3)));
        // points are the sharpest thing behind the text: they go a little further than the background
        float m = 1.0 - min(1.0, 1.25 * hudDim) * k;
        light *= m; spikes *= m;
    }
    vWing = wing * smoothstep(0.25, 1.0, light / max(starGain, 1e-4));
    vSize = spikes > 0.0 ? min(63.0, 2.0 * spikeLen * 4.0 + 5.0) : (vWing > 0.0 ? 13.0 : 5.0);
    vCol = vec4(tint * light, spikes / max(light, 1e-4));
    // too faint to see: off the screen, so it costs nothing
    if (light < 0.004 && spikes <= 0.0) p = vec4(2.0, 2.0, 2.0, 1.0);
    POINT_SIZE = vSize;
    POSITION = p;
}
