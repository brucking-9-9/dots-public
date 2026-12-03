// Places one vertex of a trail ribbon. UV0 = (point index, side 0/1); the points come
// from trailTex (see TrailRibbon.qml). The strip is widened across the direction the
// trail runs in as the camera at (0, 0, camZ) sees it.
VARYING vec2 uv;
VARYING float wz;
void MAIN()
{
    int i = int(UV0.x + 0.5);
    int base = row * (segs + 1);
    vec3 p = texelFetch(trailTex, ivec2(base + i, 0), 0).xyz;
    vec3 a = texelFetch(trailTex, ivec2(base + max(i - 1, 0), 0), 0).xyz;
    vec3 b = texelFetch(trailTex, ivec2(base + min(i + 1, segs), 0), 0).xyz;
    if (flatten > 0.5) {
        vec3 o = vec3(0.0, 0.0, z0);
        p -= planeN * dot(p - o, planeN);
        a -= planeN * dot(a - o, planeN);
        b -= planeN * dot(b - o, planeN);
    }
    float t = float(i) / float(segs);
    vec2 d = b.xy / max(0.05, camZ - b.z) - a.xy / max(0.05, camZ - a.z);
    float l = length(d);
    vec2 n = l > 1e-7 ? vec2(-d.y, d.x) / l : vec2(0.0, 1.0);
    float hw = 0.5 * ribbonW * (tailWidth + (1.0 - tailWidth) * t);
    vec3 pos = p + vec3(n * (hw * (UV0.y * 2.0 - 1.0)), 0.0);
    uv = vec2(t, UV0.y);
    wz = pos.z;
    POSITION = VIEWPROJECTION_MATRIX * vec4(pos, 1.0);
}
