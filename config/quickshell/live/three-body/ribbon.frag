// Trail ribbon: uv.x runs 0 (tail) .. 1 (body), uv.y across the width; brighter
// where the trail is nearer the camera than the centre of mass (z0), dimmer behind it.
VARYING vec2 uv;
VARYING float wz;
void MAIN()
{
    float fade = pow(clamp(uv.x, 0.0, 1.0), fadePow);
    float e = 1.0 - abs(uv.y * 2.0 - 1.0);
    float edge = e * e * (3.0 - 2.0 * e);
    float depth = clamp(1.0 + depthGain * (wz - z0) / depthRange, 0.3, 1.7);
    FRAGCOLOR = vec4(tint * (fade * edge * gain * depth), 0.0);
}
