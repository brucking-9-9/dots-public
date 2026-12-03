// The sky's background (Cosmos.qml): a latitude-longitude sphere centred on the camera, so a
// point of it is the view ray's direction. Its texture coordinates come with the mesh (as the
// creator's shell did), so the fragment shader does no trigonometry. `zoom` magnifies the whole sky
// about the middle of the view (the orbit view's intro dolly): only where it lands changes.
VARYING vec2 vUv;           // longitude, latitude (0 south .. 1 north) of the ray in the sky's own frame
VARYING float vUnder;       // the ray's height over the orbit plane, for the under-plane tint: linear in the ray, so per vertex
VARYING vec4 vClip;         // where it lands on screen (clip space: the dark patches behind the HUD)
void MAIN()
{
    vUv = UV0;
    vec3 w = normalize((MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz);
    vUnder = planeH + underDist * dot(w, planeN);
    vec4 p = MODELVIEWPROJECTION_MATRIX * vec4(VERTEX, 1.0);
    p.xy *= zoom;
    vClip = p;
    POSITION = p;
}
