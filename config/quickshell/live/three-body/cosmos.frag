// The sky's background (Cosmos.qml): the galaxy band, the neon nebulae, the dark patches behind
// the HUD, the under-plane tint. It covers the whole screen; the stars and galaxies are drawn on
// their own, where they are (cosmos-stars, cosmos-galaxy).
//   The band and the nebulae come from cosmos-sky.png (ownTex, baked from noise by
//   cosmos-bake.py beside it, nothing of the creator's): R the sky's light (the band, and everywhere the
//   faint glow of unresolved stars and thin cirrus; stored as its square root), G dust (cut with a soft
//   edge), B nebula light (stored as the square root of a sixth of it: the band's clouds reach 1, the two far
//   from it, alone on the dark sky, 5), A nebula hue (cyan .. purple .. pink).
VARYING vec2 vUv;
VARYING float vUnder;
VARYING vec4 vClip;

// the dark patch behind a HUD text group (cosmos-stars.vert has the same)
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
    vec4 o = textureLod(ownTex, vUv, 0.0);
    float light = o.r * o.r;                                  // stored as its square root
    float lane = smoothstep(dustEdge, dustEdge + dustSoft, o.g);
    vec3 col = mix(ownCool, ownWarm, smoothstep(0.15, 0.9, light)) * (light * (1.0 - laneAmt * lane) * bandGain);
    float neb = 6.0 * o.b * o.b;                              // see cosmos-bake.py, NEB_RANGE
    float wp = smoothstep(0.55, 0.85, o.a), wc = smoothstep(0.45, 0.15, o.a);
    col += (nebPurple * (1.0 - wp - wc) + nebPink * wp + nebCyan * wc) * (neb * nebGain * (1.0 - 0.7 * lane));
    col = col * faintGain + veil.rgb * veil.a;

    if (hudDim > 0.0) {
        vec2 ndc = vClip.xy / vClip.w;
        vec2 p = vec2(ndc.x * 0.5 * aspect, 0.5 - 0.5 * ndc.y);
        col *= 1.0 - hudDim * max(max(hudPatch(p, hz0), hudPatch(p, hz1)), max(hudPatch(p, hz2), hudPatch(p, hz3)));
    }
    // the orbit view's under-plane tint (as on the old sky: a sky `underDist` units away)
    if (underAmt > 0.0)
        col *= mix(vec3(1.0), holo * 0.6 + vec3(0.5), underAmt * smoothstep(0.2, -0.8, vUnder));
    FRAGCOLOR = vec4(col, 1.0);
}
