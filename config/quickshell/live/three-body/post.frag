#version 440
// Final pass over the whole frame (scene + HUD): what a real lens and sensor add.
//   * lateral chromatic aberration: red and blue land slightly apart towards the corners
//   * natural vignetting: the cos^4 falloff of a 50 degree lens, partly applied
//   * sensor noise: fine animated grain, stronger in the shadows (also hides banding)
//   * a gentle filmic contrast curve
// Qt Quick needs this compiled: post.frag.qsb is built from this file with
//   qsb --qt6 -o post.frag.qsb post.frag        (qsb is in qt6.qtshadertools)
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;         // seconds, drives the grain
    float aspect;       // width / height
    float aberration;   // red/blue shift at the corners, as a fraction of the height
    float vignette;     // 0 = none, 1 = the full cos^4 falloff
    float grain;        // noise amplitude in the shadows
    float contrast;     // 0 = none
};
layout(binding = 1) uniform sampler2D source;

float hash(vec2 p)
{
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void main()
{
    vec2 uv = qt_TexCoord0;
    vec2 c = uv - 0.5;
    vec2 cs = vec2(c.x * aspect, c.y);          // in screen heights from the centre
    float r2 = dot(cs, cs);

    // aberration grows with the square of the distance from the axis
    vec2 off = c * (r2 * aberration * 1.12);
    vec3 col = vec3(texture(source, uv + off).r, texture(source, uv).g, texture(source, uv - off).b);

    // cos^4: half the horizontal field is 25 degrees, so tan(angle) = 0.4663 * x / (aspect / 2)
    float tn = 0.4663 * sqrt(r2) / (0.5 * aspect);
    float cos2 = 1.0 / (1.0 + tn * tn);
    col *= mix(1.0, cos2 * cos2, vignette);

    col = mix(col, col * col * (3.0 - 2.0 * col), contrast);

    // two hashes = triangular noise; per-channel so it reads as sensor noise, not a veil
    vec2 px = gl_FragCoord.xy;
    float t = fract(time * 7.13) * 91.7;
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    vec3 n = vec3(hash(px + t) + hash(px + t + 17.3), hash(px + t + 41.1) + hash(px + t + 59.9), hash(px + t + 73.7) + hash(px + t + 97.1)) - 1.0;
    float nl = n.x * 0.3 + n.y * 0.5 + n.z * 0.2;
    col += mix(vec3(nl), n, 0.35) * grain * (1.0 - 0.75 * smoothstep(0.0, 0.7, luma));

    fragColor = vec4(max(col, vec3(0.0)), 1.0) * qt_Opacity;
}
