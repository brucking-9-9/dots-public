// The planet's air, what it adds (SatelliteAir.qml's second shell; satair-dim.frag is what it takes away):
// sunlight scattered towards the camera by the air (Rayleigh: blue, 1/lambda^4) and by haze (Mie: grey,
// thrown forward), with extinction on the way in and on the way out. Single scattering in closed form, no
// ray is marched. By day a thin line on the limb, pale at the bottom, deep blue above, fading to black; a
// blue haze over the ground that thickens towards the horizon; where a sun stands at or under the limb a
// layered band, red lowest, then pale, then blue, each sun in its own light; a twilight arc past the
// day/night line. Blend: one, one (added); values above 1 feed the scene's glow.
//
// The air as in satair-dim.frag: airP = (H air, c air, H haze, c haze), betaR / betaM the vertical
// scattering optical depths, betaMx the haze's extinction. Lengths in planet radii; the surface is r = 1.
// The suns: l0..l2 directions, k0..k2 colour times strength as the ground has them (a white ground facing
// sun i sends back k_i), sunW the sines of their angular radii. hazeP = (g, second, gain, cap), hazeSide.
//
//   L = sum over suns  k_i * Tsun_i * (wR fR_i + wM fM_i) * (1 - exp(-tau)) / tau       (per colour)
// wR, wM: the scattering optical depths along the view ray; tau: its extinction. (1 - exp(-tau)) / tau is
// exact for a source that is constant along the ray: thin air gives L ~ betaR (blue), thick air saturates
// in every colour (the pale band low on the limb). fR, fM: the phase functions (times pi, k being what a
// white ground sends back). Tsun_i: the sunlight left at the place where the light seen is scattered, the
// "effective scattering point": on the ray at the mean optical depth of what is seen (half way through thin
// air, depth 1 in thick air). With a sun behind the limb, light and view run along one line and
// Tsun * (1 - exp(-tau)) ~ tau exp(-tau): each colour is brightest where its own depth is 1, red lowest.
VARYING vec3 vWorld;
VARYING vec3 vCentre;
VARYING float vRad;

// (as in satair-dim.frag: the air mass of a ray from far outside, averaged over the pixel near the edge)
float airG(float u, float H, float c)
{
    if (u <= 0.0)
        return 2.0 * c * H * exp(u / H);
    float v = sqrt(2.0 * u);
    float k = c - 1.0;
    return 2.0 * c * H + (c / k) * (v - log(k * v + 1.0) / k);
}
float airMass(float u, float px, float H, float c)
{
    float deep = c / ((c - 1.0) * sqrt(max(u * (2.0 - u), 0.0)) + 1.0);
    if (u > 0.08)
        return deep;
    float edge = (airG(u + 0.5 * px, H, c) - airG(u - 0.5 * px, H, c)) / px;
    return mix(edge, deep, smoothstep(0.02, 0.08, u));
}

// the airglow layer's path length for a ray whose closest approach to the centre is q radii (lo, hi = the layer's
// inner and outer radius, squared): through it twice past the edge, once in front of the ground (as world.frag's)
float airPath(float q, float lo, float hi)
{
    float qq = q * q;
    return (sqrt(max(hi - qq, 0.0)) - sqrt(max(lo - qq, 0.0))) * (q < 1.0 ? 1.0 : 2.0);
}

void MAIN()
{
    vec3 rd = normalize(vWorld - CAMERA_POSITION);
    vec3 oc = (CAMERA_POSITION - vCentre) / vRad;       // the camera, in planet radii from the centre
    float b = dot(oc, rd);
    vec3 pc = oc - rd * b;                              // the ray's closest approach to the centre
    float q = length(pc);
    float pixel = max(fwidth(q), 1e-5);                 // (before any return: defined for the whole 2x2 quad)
    float r = length(oc);
    float hc = r - 1.0;                                 // the camera's height
    float HR = airP.x;
    float cR = airP.y;
    float HM = airP.z;
    float cM = airP.w;

    // ── the view ray's air mass, and the effective scattering point P at height h ──
    float mR;
    float mM;
    float h;
    vec3 P;
    vec3 tau;
    if (b >= 0.0) {
        // looking up or out: air only with the camera inside it (the dive's end); the point is the camera
        if (hc > airTop) {
            FRAGCOLOR = vec4(0.0);
            return;
        }
        float xc = b / r;
        mR = exp(-hc / HR) * cR / ((cR - 1.0) * xc + 1.0);
        mM = exp(-hc / HM) * cM / ((cM - 1.0) * xc + 1.0);
        tau = betaR * mR + betaMx * mM;
        h = hc;
        P = oc;
    } else {
        float u = 1.0 - q;
        if (u + 0.5 * pixel < -airTop) {
            FRAGCOLOR = vec4(0.0);
            return;
        }
        mR = airMass(u, pixel, HR, cR);
        mM = airMass(u, pixel, HM, cM);
        if (hc < airTop) {
            // the camera inside the air: less the part of the line behind it
            float xc = -b / r;
            mR = max(mR - exp(-hc / HR) * cR / ((cR - 1.0) * xc + 1.0), 0.0);
            mM = max(mM - exp(-hc / HM) * cM / ((cM - 1.0) * xc + 1.0), 0.0);
        }
        tau = betaR * mR + betaMx * mM;
        // the mean optical depth of what is seen (by green), and the height where the ray has it: from the ray's
        // lowest height hb (its tangent point, or the ground), where the depth from the camera is half the line's
        // (past the edge) or all of it (on the ground), up by HR ln(ratio); then once more with the ray's
        // steepening at that height (the air mass per height falls as the ray turns away from the horizontal)
        float t = clamp(tau.g, 0.02, 40.0);
        float tbar = 1.0 - t / (exp(t) - 1.0);
        float cover = clamp(u / pixel + 0.5, 0.0, 1.0);
        float hb = max(-u, 0.0);
        float ratio = max(t * (1.0 - 0.5 * cover) / tbar, 1.0);
        float q2 = q * q;
        float r0 = 1.0 + hb;
        float r1 = r0 + HR * log(ratio);
        float mu0 = sqrt(max(r0 * r0 - q2, 0.0)) / r0;
        float mu1 = sqrt(max(r1 * r1 - q2, 0.0)) / r1;
        h = hb + HR * log(max(ratio * ((cR - 1.0) * mu0 + 1.0) / ((cR - 1.0) * mu1 + 1.0), 1.0));
        if (hc < airTop)
            h = min(h, max(hc, hb));
        P = pc - rd * sqrt(max((1.0 + h) * (1.0 + h) - q2, 0.0));     // the near side of the line, |P| = 1 + h
    }

    // ── the sunlight at P, the three suns at once (vec3 over the suns) ──
    // x: the cosine of each sun's zenith angle there. Above the horizontal the air mass towards it is the Chapman
    // function; below, the light first sinks to its lowest height hs: the whole line through that point, less
    // the half behind P (continuous through 90 degrees). hs < 0: the planet is in the way; the sun's own
    // size makes that edge soft (vis; exactly 1 at 90 degrees, so no seam along the day/night line).
    float rP = 1.0 + h;
    vec3 x = vec3(dot(P, l0), dot(P, l1), dot(P, l2)) / rP;
    vec3 xa = abs(x);
    vec3 hs = rP * sqrt(max(1.0 - x * x, 0.0)) - 1.0;
    vec3 down = step(x, vec3(0.0));
    vec3 low = max(hs, 0.0);
    vec3 sR = exp(-h / HR) * cR / ((cR - 1.0) * xa + 1.0);
    vec3 sM = exp(-h / HM) * cM / ((cM - 1.0) * xa + 1.0);
    vec3 aR = mix(sR, 2.0 * cR * exp(-low / HR) - sR, down);
    vec3 aM = mix(sM, 2.0 * cM * exp(-low / HM) - sM, down);
    vec3 vis = mix(vec3(1.0), clamp(hs / max(sunW * rP * xa, vec3(1e-5)) * 0.5 + 0.5, 0.0, 1.0), down);
    vec3 T0 = exp(-(betaR * aR.x + betaMx * aM.x)) * vis.x;
    vec3 T1 = exp(-(betaR * aR.y + betaMx * aM.y)) * vis.y;
    vec3 T2 = exp(-(betaR * aR.z + betaMx * aM.z)) * vis.z;

    // ── the phase functions: Rayleigh, and the haze's forward peak (Cornette-Shanks): the glow round a sun at the limb ──
    vec3 ct = vec3(dot(rd, l0), dot(rd, l1), dot(rd, l2));
    vec3 c2 = 1.0 + ct * ct;
    vec3 fR = 0.1875 * c2;
    float g = hazeP.x;
    // (hazeSide: what haze sends sideways and back, more than this peak alone says; with it the low limb by day is the
    // pale band a photograph shows)
    vec3 fM = (0.375 * (1.0 - g * g) / (2.0 + g * g)) * c2 / pow(1.0 + g * g - 2.0 * g * ct, vec3(1.5)) + hazeSide;
    // light scattered more than once, a fudge: a soft share that is not shadowed. By day a little more light in the
    // air; past the day/night line the twilight, dying out over about 15 degrees
    vec3 tw = hazeP.y * exp(min(x + 0.05, 0.0) / 0.12);

    vec3 wR = betaR * mR;
    float wM = betaM * mM;
    vec3 ws = wR + wM;
    vec3 L = k0 * (T0 * (wR * fR.x + wM * fM.x) + ws * tw.x)
           + k1 * (T1 * (wR * fR.y + wM * fM.y) + ws * tw.y)
           + k2 * (T2 * (wR * fR.z + wM * fM.z) + ws * tw.z);
    L *= (1.0 - exp(-tau)) / max(tau, vec3(1e-4)) * hazeP.z;

    // ── the look ──
    // never green: three colours stand in for a whole spectrum, and where red is not yet opaque while the sunlight has
    // lost some blue, green alone would lead (a thin olive line low on the day limb). Real air goes from blue through
    // white and yellow to red.
    L.g -= 0.85 * max(L.g - max(L.r, L.b), 0.0);
    // variant C: where the light is blue, its hue goes towards the HUD's blue (red and orange stay as they are)
    if (hueNudge > 0.0) {
        float Y = dot(L, vec3(0.3, 0.59, 0.11));
        float blue = clamp((L.b - L.r) / max(L.b, 1e-4), 0.0, 1.0);
        L = mix(L, rimColN * Y, hueNudge * blue);
    }
    // a shoulder: however strong or many the suns, it never clips into a white band; a sun right at the limb still
    // goes a little over 1 (the scene's glow)
    L = hazeP.w * (1.0 - exp(-L / hazeP.w));
    // The airglow: the night side's own faint light, a thin layer at about 1.3 % of the radius up, above nearly all
    // of this air. So it is added here, undimmed (drawn with the planet, the first shell would dim it as if it lay
    // behind the air). The same line as world.frag's, which is off while this shell is up; hidden where a sun lights
    // that part of the limb.
    if (b < 0.0 && glowAmt > 0.0) {
        const float AH = 0.013, AW = 0.0022;
        float aw = max(AW, 0.7 * pixel);
        float lo = (1.0 + AH - aw) * (1.0 + AH - aw), hi = (1.0 + AH + aw) * (1.0 + AH + aw);
        float path = 0.25 * (airPath(q - 0.375 * pixel, lo, hi) + airPath(q - 0.125 * pixel, lo, hi)
                           + airPath(q + 0.125 * pixel, lo, hi) + airPath(q + 0.375 * pixel, lo, hi));
        float peak = 2.0 * sqrt(hi - (1.0 + AH) * (1.0 + AH));
        vec3 nn = normalize(pc - rd * sqrt(max(1.0 - q * q, 0.0)));        // the ground point, or the closest approach
        vec3 xn = vec3(dot(nn, l0), dot(nn, l1), dot(nn, l2));
        vec3 sl = smoothstep(vec3(-0.2), vec3(0.1), xn);
        float lit = clamp(k0.g * sl.x + k1.g * sl.y + k2.g * sl.z, 0.0, 1.0);
        L += glowCol * (glowAmt * path / peak * sqrt(AW / aw) * (1.0 - lit));
    }
    FRAGCOLOR = vec4(L, 0.0);
}
