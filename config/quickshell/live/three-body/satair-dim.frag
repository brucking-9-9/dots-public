// The planet's air, what it takes away (SatelliteAir.qml's first shell; satair.frag is what it adds).
// Everything behind the air is multiplied by its transmittance, per colour: the ground fades and warms
// towards the horizon, the stars sink into it, a sun seen through the limb dims and reddens.
// Blend: zero, source colour (dst * T); alpha is left alone.
//
// The air: two gases with exponential density, air (Rayleigh) and haze (Mie), each given by its scale
// height H and c = sqrt(pi / (2 H)), the air mass of a horizontal ray from the ground (the Chapman
// function at 90 degrees). airP = (H air, c air, H haze, c haze); betaR, betaMx: their vertical optical
// depths (the haze's with its absorption). All lengths in planet radii; the surface is r = 1.
// No ray is marched: the air mass along the view ray is a closed form (see airMass).
VARYING vec3 vWorld;
VARYING vec3 vCentre;
VARYING float vRad;

// The air mass of a ray from far outside by u = 1 - (its closest approach to the centre): past the edge
// (u <= 0) the whole line, 2c exp(u / H); on the ground (u > 0) c / ((c - 1) mu + 1) with mu the cosine at
// the ground, ~ sqrt(2u) near the edge. At the edge it halves within a pixel, and from far away the whole
// layer is thinner than a pixel: so near the edge it is the exact average over the pixel, from this
// antiderivative. (Point-sampled, the limb beads and crawls.)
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
    float mR;
    float mM;
    if (b >= 0.0) {
        // looking up or out: air only with the camera inside it (the dive's end)
        if (hc > airTop) {
            FRAGCOLOR = vec4(1.0);
            return;
        }
        float x = b / r;
        mR = exp(-hc / airP.x) * airP.y / ((airP.y - 1.0) * x + 1.0);
        mM = exp(-hc / airP.z) * airP.w / ((airP.w - 1.0) * x + 1.0);
    } else {
        float u = 1.0 - q;
        if (u + 0.5 * pixel < -airTop) {
            FRAGCOLOR = vec4(1.0);
            return;
        }
        mR = airMass(u, pixel, airP.x, airP.y);
        mM = airMass(u, pixel, airP.z, airP.w);
        if (hc < airTop) {
            // the camera inside the air: less the part of the line behind it
            float x = -b / r;
            mR = max(mR - exp(-hc / airP.x) * airP.y / ((airP.y - 1.0) * x + 1.0), 0.0);
            mM = max(mM - exp(-hc / airP.z) * airP.w / ((airP.w - 1.0) * x + 1.0), 0.0);
        }
    }
    FRAGCOLOR = vec4(exp(-(betaR * mR + betaMx * mM)), 1.0);
}
