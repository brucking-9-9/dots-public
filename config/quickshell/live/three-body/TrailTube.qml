// One body's trail as a round cord in space. The points live in the float texture
// Scene.qml uploads once per frame (shared with the ground tracks, see TrailRibbon.qml)
// and tube.vert places the rings, so nothing is rebuilt in JS.
import QtQuick
import QtQuick3D

Model {
    id: tube
    property Texture points         // RGBA32F, one row: per body (segs + 1) texels, oldest first, the body last
    property int row: 0             // which body's block
    property int segs: 400
    property int sides: 8           // must match the mesh (Scene.qml tubeMesh)
    property vector3d tint: Qt.vector3d(1, 1, 1)
    property real radius: 0.006     // world units at the body
    property real tailWidth: 0.3    // fraction of the radius left at the tail
    property real gain: 1.25        // > 1 at the body feeds the bloom
    property real fadePow: 1.4      // brightness along the trail (> 1 = dims sooner)
    property real thinFrom: 0.35    // the oldest part (this fraction of the trail) is light only, not solid
    property bool tail: false       // false: the solid pass, true: the light-only pass for the oldest part
    property real rim: 0.28         // brightness left at the cord's edges
    property real camZ: 6
    // below the orbit plane (planeN through (0, 0, planeZ)) the cord takes the hue `holo`
    property vector3d planeN: Qt.vector3d(0, 1, 0)
    property real planeZ: 0
    property vector3d holo: Qt.vector3d(0, 1, 0.78)
    property real underAmt: 0
    property real underDim: 0       // and is this much dimmer
    property real underThin: 0      // and this much thinner

    materials: CustomMaterial {
        shadingMode: CustomMaterial.Unshaded
        vertexShader: "tube.vert"
        fragmentShader: "tube.frag"
        cullMode: Material.NoCulling
        sourceBlend: tube.tail ? CustomMaterial.One : CustomMaterial.NoBlend
        destinationBlend: tube.tail ? CustomMaterial.One : CustomMaterial.NoBlend
        depthDrawMode: tube.tail ? Material.NeverDepthDraw : Material.OpaqueOnlyDepthDraw
        property real tailPass: tube.tail ? 1 : 0
        property TextureInput trailTex: TextureInput { texture: tube.points }
        property int row: tube.row
        property int segs: tube.segs
        property real sides: tube.sides
        property vector3d tint: tube.tint
        property real radius: tube.radius
        property real tailWidth: tube.tailWidth
        property real gain: tube.gain
        property real fadePow: tube.fadePow
        property real thinFrom: tube.thinFrom
        property real rim: tube.rim
        property real camZ: tube.camZ
        property vector3d planeN: tube.planeN
        property real planeZ: tube.planeZ
        property vector3d holo: tube.holo
        property real underAmt: tube.underAmt
        property real underDim: tube.underDim
        property real underThin: tube.underThin
    }
}
