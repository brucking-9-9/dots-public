// Trail tube, drawn in two passes over the same mesh:
//   solid (tailPass 0): the newer part (along >= thinFrom) is opaque, so the depth buffer
//       sorts out every overlap with itself, the other trails and the bodies
//   tail  (tailPass 1): the oldest part is added as light with no depth, so it fades to
//       nothing without ever darkening what is behind it
VARYING float along;
VARYING vec3 nrm;
// Anything below the orbit plane (planeN through (0, 0, planeZ)) takes a tint of the
// projection's hue (underAmt) and is a little dimmer (underDim).
VARYING vec3 toCam;
VARYING vec3 vWorld;
void MAIN()
{
    float t = clamp(along, 0.0, 1.0);
    // a round cord seen from the camera: bright along its middle, darker at the edges
    float ndv = abs(dot(normalize(nrm), normalize(toCam)));
    vec3 col = tint * (gain * mix(rim, 1.0, ndv * ndv) * pow(t, fadePow));
    float below = smoothstep(0.01, -0.05, dot(vWorld - vec3(0.0, 0.0, planeZ), planeN));
    col = mix(col, holo * (dot(col, vec3(0.3, 0.6, 0.1)) * 1.15), underAmt * below) * (1.0 - underDim * below);
    if (tailPass > 0.5) {
        if (t >= thinFrom)
            discard;
        FRAGCOLOR = vec4(col * 0.5, 0.0);       // front and back wall both add
    } else {
        if (t < thinFrom)
            discard;
        FRAGCOLOR = vec4(col, 1.0);
    }
}
