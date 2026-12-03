// A sun as the satellite sees it (SatelliteView.qml), on a quad facing the camera, 1/discR star radii
// across: the photosphere and the corona. (Its glare, the halo and the diffraction spikes, is star.frag
// on a quad of its own: that one is turned down behind the HUD's text; this one never is.)
//   the disc     limb darkened as a real star's is (I = 1 - u1 (1 - mu) - u2 (1 - mu)^2, mu the cosine
//                of the angle to the line of sight): white-hot in the middle, its own colour deepening
//                towards the edge; a faint slow mottling of hotter and cooler patches; opaque (alpha 1)
//   the corona   a bright rim hugging the limb that falls off within a tenth of a radius, and a fainter
//                glow reaching two to three radii out, a little uneven around the star, slowly drifting;
//                added to what is behind (alpha 0)
// Values above 1 feed the bloom. Blend: one, one-minus-source-alpha. Uniforms: tint (the star's
// colour), level (brightness), discR (the disc's radius on this quad, 0..1), time, phase.
VARYING vec2 uv;
VARYING vec3 vWorld;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 w = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), w.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), w.x), w.y);
}

void MAIN()
{
    vec2 p = (uv - 0.5) * 2.0;                  // -1..1 across the quad
    float r = length(p);
    float s = r / discR;                        // in star radii
    float aa = fwidth(s) * 1.25;

    // the photosphere
    float inside = 1.0 - smoothstep(1.0 - aa, 1.0 + aa, s);
    float mu = sqrt(max(1.0 - s * s, 0.0));
    float om = 1.0 - mu;
    float limb = 1.0 - 0.56 * om - 0.22 * om * om;            // 1 at the middle, 0.22 at the edge
    vec2 q = p / discR;
    float mott = vnoise(q * 3.1 + vec2(phase * 7.0, time * 0.02)) * 0.6 + vnoise(q * 7.3 - vec2(time * 0.03, phase * 3.0)) * 0.4;
    float spots = 1.0 + 0.07 * (mott - 0.5) * mu;
    vec3 hot = mix(tint, vec3(1.0), 0.62);                    // the middle burns towards white
    vec3 deep = tint * vec3(1.0, 0.78, 0.62);                 // the edge is redder
    vec3 disc = mix(deep, hot, smoothstep(0.0, 1.0, mu)) * limb * spots * level * 1.6;

    // the corona: a rim and a glow, a little uneven around the star
    float od = max(s - 1.0, 0.0);
    float ang = atan(p.y, p.x);
    float rays = 1.0 + 0.18 * sin(ang * 5.0 + phase * 2.0 + time * 0.09)
                     + 0.12 * sin(ang * 11.0 - time * 0.06 + phase)
                     + 0.07 * sin(ang * 19.0 + time * 0.04);
    float fade = 1.0 - smoothstep(0.75, 1.0, r);              // nothing reaches the quad border
    float cor = (0.75 * exp(-od / 0.09) + 0.30 * rays * exp(-od / 0.55) + 0.06 * exp(-od / 1.6)) * fade;
    vec3 corona = mix(tint, vec3(1.0), 0.45) * cor * level * (1.0 - inside);

    FRAGCOLOR = vec4(disc * inside + corona, inside);
}
