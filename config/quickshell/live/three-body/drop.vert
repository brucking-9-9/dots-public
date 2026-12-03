VARYING float vy;
void MAIN()
{
    vy = VERTEX.y;          // -50 .. 50 along the cylinder
    POSITION = MODELVIEWPROJECTION_MATRIX * vec4(VERTEX, 1.0);
}
