// The projector's light: a faint cone from the emitter (the cone's tip) up to the rim
// of the orbit plane. Only the wall is drawn (the flat base is dropped), brighter where
// it is seen edge-on and near the emitter, with slowly turning rays in it.
VARYING vec3 mpos;
VARYING vec3 vWorld;
void MAIN()
{
    // Qt's #Cone stands on its base: y = 0 there, 100 at the tip
    if (mpos.y < 0.1 && length(mpos.xz) < 49.0)
        discard;                                        // the base
    float toTip = clamp(mpos.y / 100.0, 0.0, 1.0);
    // the wall's true normal from the surface itself (the mesh's own normals are smoothed at the tip)
    vec3 gn = normalize(cross(dFdx(vWorld), dFdy(vWorld)));
    float edge = 1.0 - abs(dot(gn, normalize(vec3(0.0, 0.0, camZ) - vWorld)));
    float ang = atan(mpos.z, mpos.x);
    float rays = 0.62 + 0.38 * sin(ang * 31.0 + time * 0.5) * sin(ang * 9.0 - time * 0.21);
    float b = gain * (0.2 + 0.8 * edge * edge) * rays * mix(0.25, 1.0, toTip * toTip);
    FRAGCOLOR = vec4(tint * b, 0.0);
}
