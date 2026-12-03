// The light around a star: a corona hugging the disc, a tinted halo with a long soft
// falloff, and the diffraction spikes a camera adds (a cross plus a faint diagonal
// pair). Drawn additively on a quad 15 star radii across, behind the star's own
// sphere; values above 1 feed the bloom. The alpha it writes is not its own opacity but
// how much it darkens what is behind it (blend: one, one-minus-source-alpha): a thin
// ring just outside the disc, so a star in front of another keeps a clear outline.
// Anything below the orbit plane (planeN through (0, 0, planeZ)) takes a tint of the
// projection's hue (underAmt) and is a little dimmer (underDim).
VARYING vec2 uv;
VARYING vec3 vWorld;
void MAIN()
{
    vec2 p = (uv - 0.5) * 2.0;              // -1..1 across the quad
    float r = length(p);
    float edge = clamp(1.0 - r, 0.0, 1.0);
    edge *= edge;                            // nothing reaches the quad border

    float core = exp(-r * r / (coreSize * coreSize));
    float halo = haloSize * haloSize / (r * r + haloSize * haloSize);
    float wide = 0.02 * exp(-r * 3.2);

    // spikes: thin across, long along; flicker slightly out of phase per arm
    float fl = 0.92 + 0.08 * sin(time * 2.3 + phase);
    float ax = exp(-abs(p.y) * spikeSharp) * exp(-abs(p.x) * spikeLen) * fl;
    float ay = exp(-abs(p.x) * spikeSharp) * exp(-abs(p.y) * spikeLen) * (1.84 - fl);
    vec2 q = vec2(p.x + p.y, p.x - p.y) * 0.7071;
    float diag = (exp(-abs(q.y) * spikeSharp * 1.5) * exp(-abs(q.x) * spikeLen * 2.2)
                + exp(-abs(q.x) * spikeSharp * 1.5) * exp(-abs(q.y) * spikeLen * 2.2)) * 0.22;
    float spikes = (ax + ay + diag) * spike;

    // scintillation: the whole star breathes a little, faster than the creator's 4.6 s pulse
    float tw = 1.0 + 0.06 * sin(time * 7.1 + phase * 3.0) + 0.04 * sin(time * 12.7 + phase);

    // corona: a rim of light hugging the disc (radius discR on this quad) that falls off
    // within a quarter of the star's radius, and fainter streamers reaching a few radii
    // out, uneven around the star and slowly drifting
    float od = max(r - discR, 0.0) / discR;             // distance from the limb, in star radii
    float ang = atan(p.y, p.x);
    float rays = 1.0 + 0.24 * sin(ang * 7.0 + phase * 2.0 + time * 0.11)
                     + 0.17 * sin(ang * 13.0 - time * 0.07 + phase)
                     + 0.10 * sin(ang * 23.0 + time * 0.05);
    float cor = corona * (0.55 * exp(-od / 0.25) + 0.22 * rays * exp(-od / 1.2)) * step(discR * 0.9, r);

    vec3 hot = mix(tint, vec3(1.0), 0.75);   // core burns towards white
    vec3 col = hot * core * 2.2
             + tint * (halo * 0.16 + wide * 0.6) * pulse
             + mix(tint, vec3(1.0), 0.35) * spikes * pulse
             + mix(tint, vec3(1.0), 0.4) * cor;
    float below = smoothstep(0.01, -0.05, dot(vWorld - vec3(0.0, 0.0, planeZ), planeN));
    col = mix(col, holo * (dot(col, vec3(0.3, 0.6, 0.1)) * 1.15), underAmt * below) * (1.0 - underDim * below);
    float ring = sep * smoothstep(discR * 0.97, discR * 1.03, r) * (1.0 - smoothstep(discR * 1.12, discR * 1.38, r));
    FRAGCOLOR = vec4(col * tw * edge * gain, ring);
}
