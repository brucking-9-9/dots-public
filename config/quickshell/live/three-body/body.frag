// The surface of a body.
//   star:   a surface fixed to the star and turning with it. The normal is taken back
//           through the camera's orbit (tilt, yaw) and the star's own spin about `axis`,
//           so the pattern is anchored in space: it drifts across the disc, squashes at
//           the edge, and shows another side as the camera moves round. On it:
//           granulation (fine mottling), a few dark spots in two belts either side of the
//           equator, limb darkening I(mu) = 1 - u (1 - mu) (u larger for blue, so the
//           edge is darker and redder), and the light of the other stars on the side
//           facing them
//   planet: lit by the three stars (their colours, inverse-square falloff), dark on the far side;
//           the light on it stops at lightCap times its colour (2.5, which is white close to a star)
// Anything below the orbit plane (planeN through (0, 0, planeZ)) takes a tint of the
// projection's hue (underAmt) and is a little dimmer (underDim).
VARYING vec3 vNormal;
VARYING vec3 vWorld;

float hash31(vec3 p)
{
    p = fract(p * 0.3183099 + 0.1);
    p *= 17.0;
    return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
float vnoise(vec3 x)
{
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(hash31(i), hash31(i + vec3(1.0, 0.0, 0.0)), f.x),
                   mix(hash31(i + vec3(0.0, 1.0, 0.0)), hash31(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
               mix(mix(hash31(i + vec3(0.0, 0.0, 1.0)), hash31(i + vec3(1.0, 0.0, 1.0)), f.x),
                   mix(hash31(i + vec3(0.0, 1.0, 1.0)), hash31(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}
// v turned by angle a about the unit axis k
vec3 turn(vec3 v, vec3 k, float a)
{
    float c = cos(a);
    float s = sin(a);
    return v * c + cross(k, v) * s + k * (dot(k, v) * (1.0 - c));
}

void MAIN()
{
    vec3 n = normalize(vNormal);
    // light from the three stars on this point (a star's own entry gives nothing: its
    // centre is behind its surface)
    vec3 light = vec3(0.0);
    vec3 d = s0 - vWorld;
    light += c0 * (max(dot(n, normalize(d)), 0.0) / max(dot(d, d), 0.03));
    d = s1 - vWorld;
    light += c1 * (max(dot(n, normalize(d)), 0.0) / max(dot(d, d), 0.03));
    d = s2 - vWorld;
    light += c2 * (max(dot(n, normalize(d)), 0.0) / max(dot(d, d), 0.03));

    vec3 col;
    if (planet > 0.5) {
        col = base * min(vec3(ambient) + light * power, vec3(lightCap));
    } else {
        vec3 s = turn(turn(n, vec3(1.0, 0.0, 0.0), -tilt), vec3(0.0, 1.0, 0.0), -yaw);
        s = turn(s, axis, -time * spin);
        float lat = abs(dot(s, axis));                  // sine of the latitude
        float gran = vnoise(s * 9.0 + seed) * 0.6 + vnoise(s * 19.0 - seed) * 0.4;
        float belts = smoothstep(0.08, 0.25, lat) * (1.0 - smoothstep(0.45, 0.7, lat));
        float spot = smoothstep(0.66, 0.76, vnoise(s * 3.6 + seed * 2.0)) * belts;
        float surf = (1.0 + grain * (gran * 2.0 - 1.0)) * (1.0 - spots * spot);

        float mu = clamp(dot(n, normalize(vec3(0.0, 0.0, camZ) - vWorld)), 0.0, 1.0);
        col = base * (vec3(1.0) - limb * (1.0 - mu)) * boost * surf
            + min(light * crossLight, vec3(0.7));
    }
    float below = smoothstep(0.01, -0.05, dot(vWorld - vec3(0.0, 0.0, planeZ), planeN));
    col = mix(col, holo * (dot(col, vec3(0.3, 0.6, 0.1)) * 1.15), underAmt * below) * (1.0 - underDim * below);
    FRAGCOLOR = vec4(col, 1.0);
}
