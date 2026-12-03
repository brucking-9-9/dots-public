// Trail dot: the sprite's alpha is the shape, the instance colour carries tint and
// opacity. Premultiplied output (blend One, OneMinusSrcAlpha).
VARYING vec2 uv;
VARYING vec4 col;
void MAIN()
{
    float a = clamp(texture(dotTex, uv).a * col.a * gain, 0.0, 1.0);
    FRAGCOLOR = vec4(col.rgb * a, a);
}
