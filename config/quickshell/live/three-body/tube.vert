// Places one vertex of a trail tube. UV0 = (point index, side index); the points come
// from trailTex (see TrailTube.qml). Each ring is a circle around the trail's direction,
// so the trail is a round cord in space: it leaves the body at its centre, and where the
// path doubles back the nearer strand covers the farther one.
VARYING float along;
VARYING vec3 nrm;
VARYING vec3 toCam;
VARYING vec3 vWorld;
void MAIN()
{
    int i = int(UV0.x + 0.5);
    int base = row * (segs + 1);
    vec3 p = texelFetch(trailTex, ivec2(base + i, 0), 0).xyz;
    vec3 a = texelFetch(trailTex, ivec2(base + max(i - 1, 0), 0), 0).xyz;
    vec3 b = texelFetch(trailTex, ivec2(base + min(i + 1, segs), 0), 0).xyz;
    vec3 tg = b - a;
    float tl = length(tg);
    tg = tl > 1e-6 ? tg / tl : vec3(0.0, 0.0, 1.0);
    vec3 vd = normalize(vec3(0.0, 0.0, camZ) - p);
    // any frame across the direction will do: the shading only uses the normal
    vec3 u = cross(tg, vd);
    float ul = length(u);
    if (ul < 0.02) { u = cross(tg, vec3(0.0, 1.0, 0.0)); ul = length(u); }
    if (ul < 0.02) { u = cross(tg, vec3(1.0, 0.0, 0.0)); ul = length(u); }
    u /= ul;
    vec3 v = cross(tg, u);
    float ang = UV0.y * 6.2831853 / sides;
    vec3 n = cos(ang) * u + sin(ang) * v;
    float t = float(i) / float(segs);
    // thinner where the trail runs under the orbit plane
    float sunk = underThin * smoothstep(0.01, -0.05, dot(p - vec3(0.0, 0.0, planeZ), planeN));
    vec3 pos = p + n * (radius * (tailWidth + (1.0 - tailWidth) * t) * (1.0 - sunk));
    along = t;
    nrm = n;
    toCam = vd;
    vWorld = pos;
    POSITION = VIEWPROJECTION_MATRIX * vec4(pos, 1.0);
}
