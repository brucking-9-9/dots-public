// A distant galaxy: a faint, soft smudge the eye might just catch, still recognisable up close.
// kind 0: a spiral (a small bright bulge, a soft disc, two loose arms that only hint); 1: an
// elliptical (a soft glow brightening to the middle). shape = (axis ratio, position angle, kind, -),
// look = (light, arms, arm pitch, phase).
VARYING vec2 vUv;
VARYING float vDim;
void MAIN()
{
    vec2 p = (vUv - 0.5) * 2.0;                      // 1 at the quad's rim
    float cs = cos(shape.y), sn = sin(shape.y);
    p = vec2(cs * p.x - sn * p.y, sn * p.x + cs * p.y);
    p.y /= max(0.1, shape.x);                        // the disc's own plane
    float r = length(p);
    vec3 col;
    if (shape.z < 0.5) {
        float th = atan(p.y, p.x);
        float arm = 0.5 + 0.5 * cos(look.y * (th - log(r + 0.05) / tan(look.z)) + look.w);
        float disc = exp(-r * r / (2.0 * 0.22 * 0.22)) * (0.45 + 0.55 * arm * smoothstep(0.08, 0.3, r));
        float bulge = exp(-r * r / (2.0 * 0.06 * 0.06));
        col = vec3(0.84, 0.87, 0.95) * disc + vec3(1.0, 0.91, 0.78) * bulge;
    } else {
        col = vec3(1.0, 0.92, 0.82) * (0.6 * exp(-r * r / (2.0 * 0.22 * 0.22)) + 0.4 * exp(-r * r / (2.0 * 0.07 * 0.07)));
    }
    FRAGCOLOR = vec4(col * (look.x * gain * vDim * smoothstep(1.0, 0.7, r)), 0.0);
}
