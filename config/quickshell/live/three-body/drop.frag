// A drop line as a dashed beam: dashes of dashLen world units flowing from the body
// to the orbit plane (dir = +1 when the body is above it).
VARYING float vy;
void MAIN()
{
    float along = (vy / 100.0 + 0.5) * len;
    float f = fract(along / dashLen + dir * time * flow);
    float dash = smoothstep(0.0, 0.1, f) * smoothstep(duty, duty - 0.1, f);
    // a beam under the plane takes the projection's hue, like the body it comes from
    vec3 col = mix(tint, holo * (dot(tint, vec3(0.3, 0.6, 0.1)) * 1.15), under);
    FRAGCOLOR = vec4(col * (gain * dash), 0.0);
}
