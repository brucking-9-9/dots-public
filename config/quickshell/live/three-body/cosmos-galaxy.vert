// A distant galaxy (Cosmos.qml): a quad on the sky sphere facing the camera, drawn by cosmos-galaxy.frag.
VARYING vec2 vUv;
VARYING float vDim;         // the HUD patches' and the under-plane tint's dimming at its middle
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
    vUv = UV0;
    vec4 p = MODELVIEWPROJECTION_MATRIX * vec4(VERTEX, 1.0);
    p.xy *= zoom;
    vec4 c = MODELVIEWPROJECTION_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
    c.xy *= zoom;
    vDim = 1.0;
    if (hudDim > 0.0 && c.w > 0.0) {
        vec2 q = vec2(c.x / c.w * 0.5 * aspect, 0.5 - 0.5 * c.y / c.w);
        vDim = 1.0 - hudDim * max(max(hudPatch(q, hz0), hudPatch(q, hz1)), max(hudPatch(q, hz2), hudPatch(q, hz3)));
    }
    if (underAmt > 0.0) {
        vec3 w = normalize((MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz - CAMERA_POSITION);
        vDim *= 1.0 - underAmt * 0.4 * smoothstep(0.2, -0.8, planeH + underDist * dot(w, planeN));
    }
    POSITION = p;
}
