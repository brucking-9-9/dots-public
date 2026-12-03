// The planet's air as a photograph from orbit shows it (SatelliteView.qml's limb "B" and "C"; "A" is the
// stylised band in the HUD's blue that world.frag draws itself): Rayleigh scattering and haze, with
// extinction. By day a thin line on the limb, pale low down and deep blue above, fading to black, and a
// blue haze over the ground that thickens towards the horizon; where a sun stands at or under the limb a
// layered band, red lowest, each sun in its own light; a twilight arc past the day/night line; a sun
// seen through the limb dims and reddens.
//
// Two shells round the planet, drawn after it (the planet writes no depth and all three share a centre:
// the order is forced by depthBias, a negative one being drawn later):
//   1. what the air takes away (satair-dim.frag): everything behind is multiplied by the air's
//      transmittance, per colour. `dim: false` leaves it out (the air then only adds light).
//   2. what it adds (satair.frag): the scattered sunlight.
// Each is the planet's own kind of stand-in: a sphere of 1.1 planet radii (world.vert, re-used), its far
// side drawn, so there is one fragment per pixel whether the camera is outside the air or inside it (the
// unlock dive ends inside); the shaders find the real ray through the air themselves. No ray is marched.
// The formulas and the numbers: satair.frag's header; they were fixed on an offline model against
// numerical integration, not by eye alone.
//
// Not physical, on purpose: the air is about 2.4 times as high for the planet's size as Earth's (or it
// would be a pixel thin from far), the haze layer a third of it (on Earth a seventh), and `gain` sets
// the brightness for a scene whose colours are display values.
import QtQuick
import QtQuick3D

Node {
    id: air
    property var world: null                        // the LivingWorld: its suns (sunDir, sunGain, lit.width)
    property real radius: 0.01                      // the planet's drawn radius, in the parent's units
    property bool dim: true                         // shell 1 (see above)
    property real hueNudge: 0                       // variant C: 0..1, the air's blue towards the HUD's blue
    // ── the air (lengths in planet radii) ──
    property real airHeight: 0.003                  // the air's scale height: the blue band is about 5 of these tall
    property real hazeHeight: 0.001                 // the haze's
    // vertical optical depths: the air's by colour (1/lambda^4; 0.65 of Earth's), the haze's (a clear day)
    property vector3d airDepth: Qt.vector3d(0.030, 0.070, 0.172)
    property real hazeDepth: 0.015
    property real hazeForward: 0.76                 // how much the haze throws forward (g): the glow round a sun at the limb
    property real hazeSide: 0.15                    // and what it sends sideways and back: the pale band low on the day limb
    property real second: 0.15                      // light scattered more than once (and the twilight), as a share
    property real gain: 2.4                         // brightness: the day limb's pale band at about 0.56
    property real cap: 1.4                          // the brightest it ever gets (a soft shoulder)

    readonly property real proxy: 1.1               // the stand-in sphere, in planet radii (as the planet's)
    readonly property real top: 12 * airHeight      // nothing above this height
    readonly property vector4d airP: Qt.vector4d(airHeight, Math.sqrt(Math.PI / (2 * airHeight)),
                                                  hazeHeight, Math.sqrt(Math.PI / (2 * hazeHeight)))
    readonly property vector3d sunW: world ? Qt.vector3d(world.lit.width[0], world.lit.width[1], world.lit.width[2]) : Qt.vector3d(0, 0, 0)
    function sunDir(i) { return world ? world.sunDir(i) : Qt.vector3d(0, 1, 0); }
    function sunGain(i) { return world ? world.sunGain(i) : Qt.vector3d(0, 0, 0); }

    // 1. what the air takes away
    Model {
        visible: air.dim
        source: "#Sphere"
        scale: Qt.vector3d(1, 1, 1).times(air.radius * air.proxy / 50)
        castsShadows: false; receivesShadows: false
        depthBias: -0.5 * air.radius
        materials: CustomMaterial {
            shadingMode: CustomMaterial.Unshaded
            vertexShader: "world.vert"
            fragmentShader: "satair-dim.frag"
            sourceBlend: CustomMaterial.Zero
            destinationBlend: CustomMaterial.SrcColor
            depthDrawMode: Material.NeverDepthDraw
            cullMode: Material.FrontFaceCulling
            property real proxy: air.proxy
            property vector4d airP: air.airP
            property vector3d betaR: air.airDepth
            property real betaMx: 1.1 * air.hazeDepth
            property real airTop: air.top
        }
    }
    // 2. what it adds
    Model {
        source: "#Sphere"
        scale: Qt.vector3d(1, 1, 1).times(air.radius * air.proxy / 50)
        castsShadows: false; receivesShadows: false
        depthBias: -1.0 * air.radius
        materials: CustomMaterial {
            shadingMode: CustomMaterial.Unshaded
            vertexShader: "world.vert"
            fragmentShader: "satair.frag"
            sourceBlend: CustomMaterial.One
            destinationBlend: CustomMaterial.One
            depthDrawMode: Material.NeverDepthDraw
            cullMode: Material.FrontFaceCulling
            property real proxy: air.proxy
            property vector4d airP: air.airP
            property vector3d betaR: air.airDepth
            property real betaM: air.hazeDepth
            property real betaMx: 1.1 * air.hazeDepth
            property real airTop: air.top
            property vector3d l0: air.sunDir(0)
            property vector3d l1: air.sunDir(1)
            property vector3d l2: air.sunDir(2)
            property vector3d k0: air.sunGain(0)
            property vector3d k1: air.sunGain(1)
            property vector3d k2: air.sunGain(2)
            property vector3d sunW: air.sunW
            property vector4d hazeP: Qt.vector4d(air.hazeForward, air.second, air.gain, air.cap)
            property real hazeSide: air.hazeSide
            property real hueNudge: air.hueNudge
            // the airglow line (world.frag's, drawn here instead: over the air's dimming): its colour and strength
            property vector3d glowCol: Qt.vector3d(0.7 * 0x97 / 255 + 0.3 * 0.55, 0.7 * 0xc3 / 255 + 0.3 * 0.95, 0.7 + 0.3 * 0.90)
            property real glowAmt: air.world ? 0.2 * air.world.airDepth : 0
            // the HUD's blue (#97c3ff) at luminance 1
            property vector3d rimColN: Qt.vector3d(0x97 / 255, 0xc3 / 255, 1.0).times(1 / (0.3 * 0x97 / 255 + 0.59 * 0xc3 / 255 + 0.11))
        }
    }
}
