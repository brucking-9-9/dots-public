// One star: a small round Gaussian (sigma px) at the star's exact place on the screen, so its
// light is the same wherever it falls between pixels and nothing crawls as the view turns; the
// brightest have short four-point spikes, screen-aligned (star.frag's), and the bright ones a soft glow around the
// core, as a lens gives them, so their size follows their brightness. Added to what is behind.
VARYING vec4 vCol;
VARYING float vSize;
VARYING float vWing;
void MAIN()
{
    vec2 o = (gl_PointCoord - 0.5) * vSize;
    float g = exp(-dot(o, o) / (2.0 * sigma * sigma));
    if (vWing > 0.0) g += vWing * exp(-dot(o, o) / (2.0 * 2.4 * 2.4 * sigma * sigma));
    if (vCol.a > 0.0) {
        vec2 q = abs(o);
        float len = spikeLen * 1.0;
        g += vCol.a * (exp(-q.y * 1.6) * exp(-q.x / len) + exp(-q.x * 1.6) * exp(-q.y / len));
    }
    FRAGCOLOR = vec4(vCol.rgb * g, 0.0);
}
