VARYING vec3 vNormal;
VARYING vec3 vWorld;
void MAIN()
{
    vNormal = NORMAL;       // the body spheres are never rotated or squashed
    vWorld = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    POSITION = MODELVIEWPROJECTION_MATRIX * vec4(VERTEX, 1.0);
}
