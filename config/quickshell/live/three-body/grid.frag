// The orbit plane as a holographic projection, drawn additively on one quad. p is in
// world units on the plane.
//   rings    dashed, each turning slowly its own way; ring hiRing is finely segmented
//            and brighter, the outermost is the solid rim with tick marks (5 and 30 deg)
//   spokes   rows of dots
//   colour   one hue (tint); towards the rim the rings split a little into their colour
//            channels, as projected light does
//   motion   scan bands drifting across the plane, a ping expanding from the centre,
//            a slight flicker and a rare sideways glitch
//   crossing where a trail went through the plane (k0..k3: x, y, seconds ago) a ring
//            spreads from the spot and fades
//   light    each star lights the plane like a lamp over a floor: a pool as wide as the
//            star is high, brightest at the plane and dimming gently with height. It
//            shows as a fine square mesh lying in the plane plus a little fill, so it
//            foreshortens with the grid and reads as flat on it.
VARYING vec2 uv;

// coverage of a line of width w at distance d from its centre, aw = pixel
// footprint in the same units; lines thinner than a pixel fade instead of smearing
float lineCov(float d, float aw, float w)
{
    aw += 1e-6;
    return clamp((0.5 * w + 0.5 * aw - d) / aw, 0.0, 1.0) * min(1.0, w / aw);
}

void MAIN()
{
    vec2 p = (uv - 0.5) * 2.0 * extent;

    // glitch: for an eighth of a second now and then, bands of the plane slip sideways
    float slot = floor(time * 8.0);
    float gl = step(1.0 - glitch, fract(sin(slot * 127.1) * 43758.5453));
    p.x += gl * 0.035 * sign(sin(p.y * 23.0 + slot));

    float r = length(p);
    float outer = rings * ringStep;
    float ang = atan(p.y, p.x);
    float awr = fwidth(r);
    vec2 aw = fwidth(p);

    // rings, once per colour channel at slightly different radii (red in, blue out)
    float split = splitAmt * (r / outer) * (r / outer);
    vec3 ringC = vec3(0.0);
    for (int c = 0; c < 3; c++) {
        float rc = r * (1.0 + (float(c) - 1.0) * split);
        float q = rc / ringStep;
        float idx = floor(q + 0.5);
        float isHi = 1.0 - step(0.5, abs(idx - hiRing));
        float isOuter = 1.0 - step(0.5, abs(idx - rings));
        float cov = lineCov(abs(q - idx) * ringStep, awr, lineW * (1.0 + 0.8 * isHi))
                  * step(0.5, idx) * step(idx, rings + 0.5);
        // dashes of equal length on every ring: their number grows with the radius
        float n = floor(idx * dashCount + 0.5) * (1.0 + 3.0 * isHi);
        float turn = time * dashSpeed * (mod(idx, 2.0) < 0.5 ? 1.0 : -1.0) / max(idx, 1.0);
        float f = fract((ang / 6.2831853 + turn) * n);
        float dash = smoothstep(0.0, 0.06, f) * smoothstep(dashDuty, dashDuty - 0.06, f);
        ringC[c] = cov * mix(dash, 1.0, isOuter) * (1.0 + hiGain * isHi + outerGain * isOuter);
    }

    // spokes: 12 rows of dots between the first ring and the rim
    float spoke = 0.0;
    for (int k = 0; k < 6; k++) {
        float a = float(k) * 0.5235988;
        vec2 dir = vec2(cos(a), sin(a));
        float s = dot(p, vec2(-dir.y, dir.x));
        float t = (fract(abs(dot(p, dir)) / dotStep - 0.5) - 0.5) * dotStep;
        spoke = max(spoke, lineCov(sqrt(s * s + t * t), awr, dotSize));
    }
    spoke *= step(ringStep, r) * step(r, outer) * spokeGain;

    // rim: ticks just outside the outermost ring
    float ta = (fract(ang * 72.0 / 6.2831853 + 0.5) - 0.5) * 6.2831853 / 72.0 * r;
    float tb = (fract(ang * 12.0 / 6.2831853 + 0.5) - 0.5) * 6.2831853 / 12.0 * r;
    float tick = lineCov(abs(ta), awr, lineW) * step(outer, r) * step(r, outer + tickLen)
               + lineCov(abs(tb), awr, lineW * 1.5) * step(outer, r) * step(r, outer + 2.2 * tickLen);
    tick = min(tick, 1.0) * rimGain;

    float fade = 1.0 - 0.5 * smoothstep(0.0, outer, r);
    vec3 lines3 = (ringC * fade + vec3(max(spoke * fade, tick))) * alpha;
    float lines = max(lines3.r, max(lines3.g, lines3.b));

    // scan bands (dropped where they would be finer than the pixels), ping, flicker
    float scan = 1.0 - scanAmp * clamp(1.0 - aw.y * scanFreq * 0.6, 0.0, 1.0)
                     * (0.5 - 0.5 * sin(p.y * scanFreq - time * scanSpeed));
    float ph = fract(time / pingPeriod);
    float rs = ph * (outer + 0.25);
    float band = (exp(-pow((r - rs) / 0.05, 2.0)) + 0.3 * exp(-max(rs - r, 0.0) / 0.3) * step(r, rs)) * (1.0 - ph);
    float flick = 1.0 - flicker * fract(sin(floor(time * 24.0) * 91.7) * 43758.5453);
    float live = scan * flick;

    // crossing rings
    float crossing = 0.0;
    float ca = k0.z / crossLife;
    if (ca < 1.0)
        crossing += lineCov(abs(length(p - k0.xy) - (0.03 + 0.12 * pow(ca, 0.6))), awr, lineW * 1.4) * (1.0 - ca) * (1.0 - ca);
    ca = k1.z / crossLife;
    if (ca < 1.0)
        crossing += lineCov(abs(length(p - k1.xy) - (0.03 + 0.12 * pow(ca, 0.6))), awr, lineW * 1.4) * (1.0 - ca) * (1.0 - ca);
    ca = k2.z / crossLife;
    if (ca < 1.0)
        crossing += lineCov(abs(length(p - k2.xy) - (0.03 + 0.12 * pow(ca, 0.6))), awr, lineW * 1.4) * (1.0 - ca) * (1.0 - ca);
    ca = k3.z / crossLife;
    if (ca < 1.0)
        crossing += lineCov(abs(length(p - k3.xy) - (0.03 + 0.12 * pow(ca, 0.6))), awr, lineW * 1.4) * (1.0 - ca) * (1.0 - ca);

    // star light: width w = 0.10 + 0.9 h, peak = poolGain / (1 + h / 0.35)^1.3, shape (1 + (d/w)^2)^-1.5
    vec3 pool = vec3(0.0);
    vec2 d = p - l0.xy;
    float w = 0.10 + 0.9 * l0.z;
    pool += c0 * (poolGain * pow(1.0 + l0.z / 0.35, -1.3) * pow(1.0 + dot(d, d) / (w * w), -1.5));
    d = p - l1.xy;
    w = 0.10 + 0.9 * l1.z;
    pool += c1 * (poolGain * pow(1.0 + l1.z / 0.35, -1.3) * pow(1.0 + dot(d, d) / (w * w), -1.5));
    d = p - l2.xy;
    w = 0.10 + 0.9 * l2.z;
    pool += c2 * (poolGain * pow(1.0 + l2.z / 0.35, -1.3) * pow(1.0 + dot(d, d) / (w * w), -1.5));
    pool *= 1.0 - smoothstep(0.8 * extent, extent, r);     // no light at the quad's edge

    // distance to the nearest mesh line on each axis; lines under a pixel wide fade out
    vec2 g = abs(fract(p / meshStep - 0.5) - 0.5) * meshStep;
    float mesh = max(lineCov(g.x, aw.x, lineW * 0.6), lineCov(g.y, aw.y, lineW * 0.6));

    // the projection in its own colour, brighter where the ping passes and where a
    // star's light falls; the mesh and fill in the star's colour
    float pl = dot(pool, vec3(0.3, 0.6, 0.1));
    vec3 lit = tint * lines3 * (live * (1.0 + pingGain * band) * (1.0 + 4.0 * pl))
             + tint * (band * pingFill * (1.0 - smoothstep(outer, outer + 0.1, r)))
             + tint * (crossing * crossGain)
             + pool * (live * (floorGlow + meshGain * mesh + 1.5 * lines));
    FRAGCOLOR = vec4(min(lit, vec3(1.3)), 0.0);
}
