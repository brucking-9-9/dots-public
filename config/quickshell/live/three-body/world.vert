// The living world is drawn on a stand-in sphere a little larger than the planet
// (LivingWorld.qml); world.frag finds the real surface inside it. Its centre and radius
// come from the model's own transform, so the planet can be put and scaled anywhere.
VARYING vec3 vWorld;
VARYING vec3 vCentre;
VARYING float vRad;
void MAIN()
{
    vWorld = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    vCentre = MODEL_MATRIX[3].xyz;
    vRad = length(MODEL_MATRIX[0].xyz) * 50.0 / proxy;      // "#Sphere" has radius 50
    POSITION = MODELVIEWPROJECTION_MATRIX * vec4(VERTEX, 1.0);
}
