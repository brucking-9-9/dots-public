// One faint galaxy: a soft smudge with a brighter middle, its disc squashed by the angle it is seen at
// (cosmos-smudges.vert). Added to what is behind.
VARYING vec4 vCol;
VARYING vec4 vShape;
VARYING float vKind;
void MAIN()
{
    vec2 o = (gl_PointCoord - 0.5) * vCol.a;                 // px from the middle
    vec2 q = vec2(vShape.z * o.x + vShape.w * o.y, -vShape.w * o.x + vShape.z * o.y);
    q.y /= max(0.15, vShape.y);
    float r = length(q) / vShape.x;                          // 1 at the radius
    float g = vKind > 0.5 ? exp(-r * r * 2.2) * (0.7 + 0.6 * exp(-r * r * 12.0))
                          : exp(-r * 2.6) * 0.8 + 0.6 * exp(-r * r * 30.0);
    FRAGCOLOR = vec4(vCol.rgb * g, 0.0);
}
