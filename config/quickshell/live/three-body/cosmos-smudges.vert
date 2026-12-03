// Cosmos's faint galaxies: a few dozen tiny smudges spread round the sky, most barely there, each a point
// made here from its own index (as the stars are, and from the same small mesh of points: no data, nothing
// to build; the index is INSTANCE_INDEX x pointBatch + gl_VertexIndex, the points past smudgeCount
// dropped). Real ones avoid the band (its dust hides them), so do these. cosmos-smudges.frag draws the
// smudge inside the point's sprite.
VARYING vec4 vCol;          // colour x light, and the sprite's size in px
VARYING vec4 vShape;        // radius px, axis ratio, angle cos and sin
VARYING float vKind;        // 0 a disc galaxy (seen at some angle), 1 an elliptical

uint mix32(uint x)
{
    x ^= x >> 16u; x *= 0x7feb352du; x ^= x >> 15u; x *= 0x846ca68bu; x ^= x >> 16u;
    return x;
}
float rnd(uint i, uint k) { return (float(mix32(i * 16u + k + mix32(uint(smudgeSeed))) >> 8u) + 0.5) / 16777216.0; }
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
    if (i >= uint(smudgeCount)) {
        vCol = vec4(0.0, 0.0, 0.0, 1.0); vShape = vec4(1.0, 1.0, 1.0, 0.0); vKind = 0.0;
        POINT_SIZE = 1.0;
        POSITION = vec4(2.0, 2.0, 2.0, 1.0);
        return;
    }
    const float PI = 3.14159265;
    // away from the band: |sin latitude| from 0.2 to 1
    float y = (rnd(i, 0u) < 0.5 ? -1.0 : 1.0) * (0.2 + 0.8 * rnd(i, 1u));
    float r = sqrt(max(0.0, 1.0 - y * y)), lon = 2.0 * PI * rnd(i, 2u);
    vec3 dir = vec3(r * cos(lon), y, r * sin(lon));
    float u = rnd(i, 3u);
    float rad = 1.4 + 7.0 * u * u * u;                  // px: most tiny, a few larger
    float light = smudgeLight * (0.25 + 0.75 * rnd(i, 4u)) * (0.6 + 0.4 * u);
    float ang = PI * rnd(i, 5u);
    vKind = rnd(i, 6u) < 0.3 ? 1.0 : 0.0;
    vShape = vec4(rad, vKind > 0.5 ? 0.6 + 0.4 * rnd(i, 7u) : 0.2 + 0.8 * rnd(i, 7u), cos(ang), sin(ang));
    vec3 tint = vKind > 0.5 ? vec3(1.0, 0.9, 0.78) : mix(vec3(0.86, 0.88, 0.96), vec3(1.0, 0.9, 0.8), rnd(i, 8u));

    vec4 p = INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(dir, 1.0);
    p.xy *= zoom;
    light *= gain;
    if (underAmt > 0.0) {
        vec3 w = normalize((INSTANCE_MODEL_MATRIX * vec4(dir, 0.0)).xyz);
        tint *= mix(vec3(1.0), holo * 0.6 + vec3(0.5), underAmt * smoothstep(0.2, -0.8, planeH + underDist * dot(w, planeN)));
    }
    if (hudDim > 0.0 && p.w > 0.0) {
        vec2 q = vec2(p.x / p.w * 0.5 * aspect, 0.5 - 0.5 * p.y / p.w);
        light *= 1.0 - hudDim * max(max(hudPatch(q, hz0), hudPatch(q, hz1)), max(hudPatch(q, hz2), hudPatch(q, hz3)));
    }
    float size = ceil(rad * 6.0) + 1.0;
    vCol = vec4(tint * light, size);
    if (light < 0.002) p = vec4(2.0, 2.0, 2.0, 1.0);
    POINT_SIZE = size;
    POSITION = p;
}
