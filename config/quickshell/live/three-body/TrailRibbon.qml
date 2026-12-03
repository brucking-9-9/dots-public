// One body's trail as a camera-facing ribbon. The points live in a float texture
// shared by all ribbons (Scene.qml uploads it once per frame) and ribbon.vert places
// the strip, so nothing is rebuilt in JS. With `flatten` the same points are projected
// onto the orbit plane: the trail's ground track.
import QtQuick
import QtQuick3D

Model {
    id: ribbon
    property Texture points         // RGBA32F, one row: per body (segs + 1) texels, oldest first, the body last
    property int row: 0             // which body's block
    property int segs: 400
    property vector3d tint: Qt.vector3d(1, 1, 1)
    property real width: 0.011      // world units at the body (constant in the world: only perspective changes it on screen)
    property real tailWidth: 0.25   // fraction of width left at the tail
    property real gain: 1.3         // > 1 near the body feeds the bloom
    property real fadePow: 1.6      // > 1 = the tail fades sooner
    property real camZ: 6
    // depth: brightness (not width) follows a point's z relative to z0 (the centre
    // of mass), 1 -+ depthGain over depthRange world units
    property real z0: 0
    property real depthGain: 0.45
    property real depthRange: 1.5
    // flatten: project every point onto the plane through (0,0,z0) with normal planeN
    property bool flatten: false
    property vector3d planeN: Qt.vector3d(0, 1, 0)

    materials: CustomMaterial {
        shadingMode: CustomMaterial.Unshaded
        vertexShader: "ribbon.vert"
        fragmentShader: "ribbon.frag"
        sourceBlend: CustomMaterial.One
        destinationBlend: CustomMaterial.One
        depthDrawMode: Material.NeverDepthDraw
        cullMode: Material.NoCulling
        property TextureInput trailTex: TextureInput { texture: ribbon.points }
        property int row: ribbon.row
        property int segs: ribbon.segs
        property vector3d tint: ribbon.tint
        property real ribbonW: ribbon.width
        property real tailWidth: ribbon.tailWidth
        property real gain: ribbon.gain
        property real fadePow: ribbon.fadePow
        property real camZ: ribbon.camZ
        property real z0: ribbon.z0
        property real depthGain: ribbon.depthGain
        property real depthRange: ribbon.depthRange
        property real flatten: ribbon.flatten ? 1 : 0
        property vector3d planeN: ribbon.planeN
    }
}
