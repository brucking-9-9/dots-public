pragma ComponentBehavior: Bound
// The satellite view's 3D picture for one screen: the sky, the suns and the living planet as the
// satellite camera (SatelliteRig.qml) sees them, rendered at `renderScale` and scaled up to fill
// this item. Its own View3D: nothing of Scene.qml, no dust, no grid, no trails (so it redraws only
// when the camera or the simulation moves: once per step).
//
// DRAWN CENTRED ON THE PLANET. The rig works in the simulation's frame; here every position has the
// planet's subtracted (in doubles, before it becomes a vector3d), so the camera is 0.012 units from
// the origin instead of wherever the planet is. A pixel of the nearest ground is ~2e-6 units, and a
// float's step is 1e-6 once the planet is ten units out: drawn where it is, the ground would shimmer.
//
// The planet: `world` is the LivingWorld; this item sets only its place, size and suns. Whoever owns
// the view sets the rest (temperature, time, civilization, hudConfig, …) on `world`, as satellite-preview.qml
// does.
//
// THE SUNS: each a limb-darkened photosphere with its corona (satsun.frag), plus the scene's glare,
// halo and diffraction spikes (star.frag, its own corona off). A sun behind the planet is hidden by it
// (depth), glare included. While a sun sits behind one of the HUD's text groups (satellite.js
// hudZones) its glare is turned down (to 40 %); the disc and corona never are (`hudShown` false: no
// dimming).
//
// THE HUD OVER A BRIGHT PLANET: under each of the HUD's text groups (hudZones: Hud.qml textZones) a soft,
// feathered dark patch, as the sky's (Cosmos.qml) are behind the same groups, here as strong as the planet
// is bright behind that group (satellite.js lightBehind: the light on the ground there times the cloud
// and ice cover), at most patchDim: none over the night side or space. Drawn over the 3D picture, under
// whatever is put on top of this item (the HUD). (satellite-preview.qml adds a halo round every glyph.)
//
// THE PLANET'S AIR: `limb`, one of "A" the stylised band in the HUD's blue along the limb (world.frag
// draws it with the planet), "B" the air as a photograph from orbit shows it (Rayleigh
// scattering and haze with extinction: SatelliteAir.qml, two shells drawn over the planet; the default), "C" as B with
// its blue nudged towards the HUD's. Under B and C the stylised band is off and the airglow line on the night limb is the
// air's own (drawn over its dimming, not under it); the ground's own dusk and twilight (world.frag) stay.
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers
import QtQuick.Effects
import "satellite.js" as Sat

Item {
    id: sv
    property var rig: null                          // SatelliteRig
    property var radii: [0.048, 0.037, 0.026, 0.01] // drawn radii (SimDriver.radii)
    property string assets
    property real renderScale: 0.75
    property real runtime: 0                        // seconds: the suns' pulse and shimmer (SimDriver.runtime)
    property bool hudShown: true                    // the HUD is over this view: keep the suns' glare off its text
    property string limb: "B"                       // the planet's air: "A" | "B" | "C" (see above)
    property quaternion skyRotation: Qt.quaternion(1, 0, 0, 0)     // the star field's turn in the simulation's frame (on top of the texture's yaw)
    // THE SKY is this one component, loaded into a node that sits on the camera (sv.camPos) turned by skyRotation:
    // swap it for another (the shared Cosmos sky) without touching anything else. It may read sv.exposure,
    // sv.camRot, sv.aspect and the view's lens (sv.rig.fovFor(sv.aspect)).
    property Component sky: cosmosSky
    // for the sky (Cosmos.qml): the HUD's text zones (soft dark patches behind them; by default this view's
    // own copy of them, satellite.js hudZones), the login panel being up (the sky dims under it), and when its
    // flicker must wait (the lock-in lines, the dive, the panel). Whoever owns the view sets them.
    property var hudZones: zones
    property bool panelUp: false
    property bool skyQuiet: false
    property bool skyFlicker: false                 // the sky's flicker (the lock's easter egg): only on the lock
    // how much bright stuff is in view, 0..1, for a sky that adapts its exposure: the lit planet's share of the
    // frame plus the suns in view by size and brightness (satellite.js exposureOf). exposureNow is this
    // step's; `exposure` follows it with a 0.7 s lag on the camera's clock, so that flying in or out (the
    // planet growing from a dot to the whole frame in a second) it changes smoothly.
    property real exposureNow: 0
    property real exposure: 0
    property real patchDim: 0.45                    // the patches' darkest, over a bright cloud deck
    property var zoneLight: [0, 0, 0, 0]            // 0..1: how much each text group's patch is drawn (from the light behind it)
    property real expoLag: 0.7
    // once per camera step (the rig makes a new pose every step, the simulation paused or not): the exposure's
    // lag, and the sky's clock (lock time and step by wall time: it never asks for a frame of its own)
    property real stepLast: -1
    property real skyT0: Date.now()
    Connections {
        target: sv.rig
        function onPoseChanged() { sv.stepped(); }
    }
    function stepped() {
        if (!posed) return;
        const t = sv.rig.now, dt = stepLast < 0 ? 0 : Math.max(0, Math.min(0.5, t - stepLast));
        exposureNow = Sat.exposureOf(sv.rig.poseFor(aspect), aspect, bodies, radii, sv.rig.light(), [0, 1, 2].map(i => sv.rig.hidden(i, radii[i])));
        exposure = stepLast < 0 ? exposureNow : exposure + (exposureNow - exposure) * (1 - Math.exp(-dt / Math.max(0.01, expoLag)));
        stepLast = t;
        if (hudShown) {
            const pf = sv.rig.poseFor(aspect), lit = world.sunlight, alb = 0.35 + 0.55 * Math.max(world.cloud, world.frost), zl = [];
            for (let k = 0; k < Math.min(4, hudZones.length); k++) {
                const b = Sat.lightBehind(pf, aspect, planet, radii[3], hudZones[k], lit, alb);
                const target = Sat.smooth((b - 0.10) / 0.45);
                const prev = zoneLight[k] || 0;
                zl.push(prev + (target - prev) * (1 - Math.exp(-dt / 0.4)));    // a little lag, so a patch never pops
            }
            zoneLight = zl;
        }
        const s = skyLoader.item;
        if (s && typeof s.tick === "function") {
            s.lockTime = (Date.now() - skyT0) / 1000;
            s.tick(dt);
        }
    }
    readonly property alias world: world
    readonly property alias view3d: view
    readonly property real aspect: width / Math.max(1, height)
    readonly property var zones: Sat.hudZones(aspect)

    // the bodies, the planet at the origin
    readonly property var bodies: sv.rig ? sv.rig.bodies : []
    readonly property var planet: bodies && bodies.length > 3 ? bodies[3] : ({ x: 0, y: 0, z: 0 })
    readonly property var rel: {
        const b = bodies, P = planet, out = [];
        for (let i = 0; i < 3; i++) out.push(b && b.length > 3 ? { x: b[i].x - P.x, y: b[i].y - P.y, z: b[i].z - P.z } : { x: 0, y: 0, z: -60 });
        return out;
    }
    readonly property bool posed: sv.rig !== null && sv.rig.pose !== null
    readonly property vector3d camPos: posed ? Qt.vector3d(sv.rig.px - planet.x, sv.rig.py - planet.y, sv.rig.pz - planet.z) : Qt.vector3d(0, 0, 60)
    readonly property quaternion camRot: posed ? Qt.quaternion(sv.rig.qw, sv.rig.qx, sv.rig.qy, sv.rig.qz) : Qt.quaternion(1, 0, 0, 0)
    // sun i on screen: { x, y } in screen heights from the top centre, rad: the bright part of its glare; null when not in front
    function glow(i) {
        if (!posed) return null;
        const p = sv.rig.project(bodies[i], aspect);
        if (!p || p.behind) return null;
        return { x: (p.x - 0.5) * aspect, y: p.y, rad: Math.max(0.03, 6 * radii[i] * p.scale) };
    }
    // how much of sun i's glare to keep: less behind the HUD's text
    function glare(i) {
        const g = hudShown ? glow(i) : null;
        return g ? 1 - 0.6 * Sat.zoneOverlap(g.x, g.y, g.rad, hudZones) * (1 - sv.rig.hidden(i, radii[i])) : 1;
    }

    View3D {
        id: view
        width: parent.width * sv.renderScale; height: parent.height * sv.renderScale
        transformOrigin: Item.TopLeft; scale: 1 / sv.renderScale; smooth: true
        // Scene.qml's light tints and glow pulse
        readonly property var tints: [Qt.vector3d(1.0, 0.86, 0.72), Qt.vector3d(1.0, 0.74, 0.58), Qt.vector3d(1.0, 0.50, 0.30)]
        // the photospheres' colours (satsun.frag): a yellow-white, a pale orange and a deep orange star
        readonly property var photo: [Qt.vector3d(1.0, 0.93, 0.80), Qt.vector3d(1.0, 0.74, 0.52), Qt.vector3d(1.0, 0.50, 0.27)]
        readonly property real pulse: {
            const s = 0.5 - 0.5 * Math.cos(1.37 * sv.runtime);
            return 0.114 + 0.824 * Math.pow(s * s * (3 - 2 * s), 0.89);
        }

        environment: ExtendedSceneEnvironment {     // as Scene.qml
            backgroundMode: SceneEnvironment.Color
            clearColor: "black"
            tonemapMode: SceneEnvironment.TonemapModeNone
            glowEnabled: true
            glowQualityHigh: false
            glowUseBicubicUpscale: false
            glowStrength: 0.6
            glowIntensity: 0.8
            glowBloom: 0.15
            glowHDRMinimumValue: 1.0
            glowHDRMaximumValue: 4
            glowLevel: ExtendedSceneEnvironment.GlowLevel.One | ExtendedSceneEnvironment.GlowLevel.Two | ExtendedSceneEnvironment.GlowLevel.Three
        }
        PerspectiveCamera {
            position: sv.camPos
            rotation: sv.camRot
            fieldOfView: sv.rig ? sv.rig.fovFor(sv.aspect) : Sat.VFOV
            fieldOfViewOrientation: PerspectiveCamera.Vertical
            clipNear: (sv.rig ? sv.rig.nearScale : Sat.NEAR) * sv.radii[3]; clipFar: Sat.FAR
        }
        // the star field: `sky` on a node around the camera
        Node {
            position: sv.camPos
            rotation: sv.skyRotation
            Loader3D { id: skyLoader; sourceComponent: sv.sky }
        }
        // the shared sky (Cosmos.qml), as the orbit view has it: the same frame (the simulation's), so the same
        // stars and band. Exposure from this view (the lit planet and the suns in the frame, satellite.js
        // exposureOf), stretched so that a frame half filled by the lit planet counts as nearly full light
        Component {
            id: cosmosSky
            Cosmos {
                radius: Sat.SKY_SCALE * 50
                exposure: Math.min(1, 1.8 * sv.exposure)
                zones: sv.hudShown ? sv.hudZones : []
                aspect: sv.aspect
                quiet: sv.skyQuiet
                panelUp: sv.panelUp
                flickerOn: sv.skyFlicker
            }
        }
        // the creator's sky: the st2 texture on a sphere around the camera (as the world rig draws it), for comparison
        Component {
            id: stSky
            Model {
                source: "#Sphere"
                eulerRotation.y: -135
                scale: Qt.vector3d(1, 1, 1).times(Sat.SKY_SCALE)
                materials: PrincipledMaterial {
                    lighting: PrincipledMaterial.NoLighting
                    cullMode: Material.NoCulling
                    baseColorMap: Texture { source: sv.assets + "/textures/sky_st2_4k.jpg"; generateMipmaps: true; mipFilter: Texture.Linear }
                }
            }
        }
        // the suns where they are: a glowing sphere and the scene's star light on a quad facing the camera
        Repeater3D {
            model: 3
            Node {
                id: sun
                required property int index
                readonly property var p: sv.rel[index]
                position: Qt.vector3d(p.x, p.y, p.z)
                Node {
                    rotation: sv.camRot
                    // the photosphere and corona: a quad four star radii out from the centre, a hair in front of
                    // the glare's so that it is drawn after it (the disc covers the glare's core)
                    Model {
                        source: "#Rectangle"
                        z: 0.01 * sv.radii[sun.index]
                        scale: Qt.vector3d(1, 1, 1).times(4 * sv.radii[sun.index] / 50)
                        materials: CustomMaterial {
                            shadingMode: CustomMaterial.Unshaded
                            vertexShader: "star.vert"
                            fragmentShader: "satsun.frag"
                            sourceBlend: CustomMaterial.One
                            destinationBlend: CustomMaterial.OneMinusSrcAlpha
                            cullMode: Material.NoCulling
                            property vector3d tint: view.photo[sun.index]
                            property real level: 1.0
                            property real discR: 0.25
                            property real time: sv.runtime
                            property real phase: sun.index * 1.7
                        }
                    }
                    // the glare
                    Model {
                        source: "#Rectangle"
                        scale: Qt.vector3d(1, 1, 1).times(512 * 0.13 * sv.radii[sun.index] / 100 * 0.45)
                        materials: CustomMaterial {
                            shadingMode: CustomMaterial.Unshaded
                            vertexShader: "star.vert"
                            fragmentShader: "star.frag"
                            sourceBlend: CustomMaterial.One
                            destinationBlend: CustomMaterial.OneMinusSrcAlpha
                            depthDrawMode: Material.NeverDepthDraw
                            cullMode: Material.NoCulling
                            property vector3d tint: view.tints[sun.index]
                            property real pulse: 0.55 + 0.45 * view.pulse
                            property real time: sv.runtime
                            property real phase: sun.index * 1.7
                            property real gain: sv.glare(sun.index)
                            property real sep: 0.62
                            property real coreSize: 0.044
                            property real haloSize: 0.067
                            property real spike: 0.14
                            property real discR: 1 / (0.5 * 512 * 0.13 * 0.45)
                            property real corona: 0.0
                            property vector3d planeN: Qt.vector3d(0, 1, 0)
                            property real planeZ: 0
                            property vector3d holo: Qt.vector3d(0, 1, 0.78)
                            property real underAmt: 0
                            property real underDim: 0
                            property real spikeSharp: 85
                            property real spikeLen: 15
                        }
                    }
                }
            }
        }
        // the planet, at the origin
        LivingWorld {
            id: world
            radius: sv.radii[3]
            suns: sv.rel
            sunRadii: sv.radii
        }
        // its air under limb B and C (SatelliteAir.qml), loaded by name: without that file the view still comes
        // up, with the stylised band (the Binding below)
        Loader3D {
            id: airLoader
            active: sv.limb === "B" || sv.limb === "C"
            source: "SatelliteAir.qml"
            onLoaded: {
                item.world = world;
                item.radius = Qt.binding(() => sv.radii[3]);
                item.hueNudge = Qt.binding(() => sv.limb === "C" ? 0.8 : 0);
            }
        }
    }
    // the stylised band goes only once the air is really there (and comes back by itself)
    Binding { target: world; property: "rimGain"; value: 0; when: airLoader.item !== null }
    // (and the airglow line: the air draws it itself, over its own dimming)
    Binding { target: world; property: "airGlow"; value: 0; when: airLoader.item !== null }

    // the soft patches under the HUD's text groups: a black rounded rectangle the size of the group, blurred
    // far out (drawn at a twelfth of the size and scaled up: the feather reaches about a quarter of the screen's
    // height, so no edge shows: a soft shade, not a box)
    Repeater {
        model: sv.hudShown ? Math.min(4, sv.hudZones.length) : 0
        Item {
            id: patch
            required property int index
            readonly property var zone: sv.hudZones[index]
            readonly property real u: sv.height
            readonly property real pad: 0
            readonly property real q: 12
            x: sv.width / 2 + zone[0] * u - pad
            y: zone[2] * u - pad
            width: (zone[1] - zone[0]) * u + 2 * pad
            height: (zone[3] - zone[2]) * u + 2 * pad
            opacity: sv.patchDim * (sv.zoneLight[index] || 0)
            visible: opacity > 0.01
            Rectangle {
                width: patch.width / patch.q; height: patch.height / patch.q
                transformOrigin: Item.TopLeft; scale: patch.q
                radius: Math.min(width, height) * 0.45
                color: "black"
                layer.enabled: true
                layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: Math.max(4, Math.round(32 * patch.u / 1600)); autoPaddingEnabled: true }
            }
        }
    }
}
