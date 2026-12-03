// The sky behind the three-body scene, for both lock views (the orbit view, Scene.qml, and the
// satellite view, SatelliteView.qml). Whoever uses it puts this node at the camera's position and
// turns it (or a parent) with the simulation's frame; the sky is infinitely far away, so it only
// ever turns, never shifts. Its own frame (`orient`) puts the band where the lock opens on it.
//
// Three draws, each paid for only where it shows:
//   * the background (cosmos.vert/frag): a sphere around the camera (cosmos-sphere.mesh, written by
//     cosmos-sphere.py) with the galaxy band and the faint nebulae (cosmos-sky.png, baked from noise
//     by cosmos-bake.py), the dark patches behind the HUD's text and the orbit view's under-plane tint
//   * the stars (cosmos-stars.vert/frag): `starCount` points; each makes its own star from its
//     index on the GPU, so there is no catalogue to build or load: bright anchors spread evenly, a
//     few open clusters, the band's crowd and an even scatter everywhere. The points are one small
//     mesh of `pointBatch` drawn as many times as it takes (instanced): the index is the copy's
//     number times pointBatch plus the point's own, so loading builds 1,024 points, not 284,600
//   * distant galaxies: two soft ones as quads (cosmos-galaxy.*), and a few dozen tiny faint
//     smudges round the sky as points made on the GPU, as the stars are (cosmos-smudges.*)
// Changes over time are stepped by the view on its own tick (tick(dt), wall seconds; cosmos.js
// step()), never by an animation, so the sky never makes the window redraw more than the view does:
//   * exposure: how much bright stuff is in view (0..1, worked out by the view); the sky adapts to
//     it over about adaptSeconds, like an eye, dimming the stars and the faint layers
//   * the book's flicker (cosmos.js): about every flickerEvery seconds of lock time; not while
//     `quiet` (the lock-in lines, the unlock dive, the login panel up)
//   * panelUp: the login panel is up; the sky dims under it so the panel reads as it does on black
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers
import "cosmos.js" as CosmosJs

Node {
    id: cosmos

    // `count` copies of a mesh, all where the model is: the same identity transform, white, no data
    component PointCopies: RandomInstancing {
        property int count: 1
        instanceCount: Math.max(1, count)
        position: InstanceRange { from: Qt.vector3d(0, 0, 0); to: Qt.vector3d(0, 0, 0) }
        scale: InstanceRange { from: Qt.vector3d(1, 1, 1); to: Qt.vector3d(1, 1, 1) }
        rotation: InstanceRange { from: Qt.vector3d(0, 0, 0); to: Qt.vector3d(0, 0, 0) }
        color: InstanceRange { from: "white"; to: "white" }
        customData: InstanceRange { from: Qt.vector4d(0, 0, 0, 0); to: Qt.vector4d(0, 0, 0, 0) }
    }
    property real radius: 100               // drawn this far out: inside the camera's far plane, behind everything
    property real zoom: 1                   // > 1 magnifies the sky about the middle of the view (the orbit view's intro dolly)
    // the sky's own frame in the simulation's: the band sweeps diagonally across the orbit view as the
    // lock comes on (its core in the middle 9 s into the scene, yaw 27, tilt 32)
    property vector3d orient: Qt.vector3d(-38.904, 14.429, -1.113)

    // ── the band and the nebulae (cosmos-sky.png) ──
    property real bandGain: 0.4
    property real laneAmt: 0.6              // how dark the dust is
    property real dustEdge: 0.12            // where the dust starts, and over how much it thickens
    property real dustSoft: 0.45
    // natural colours, as in a photograph: a warm core, faintly blue-white arms
    property vector3d ownWarm: Qt.vector3d(1.0, 0.88, 0.72)
    property vector3d ownCool: Qt.vector3d(0.80, 0.84, 0.94)
    // faint wisps, tinted towards the desktop's palette (#d57bff, #ff0055, #00ffc8) but toned as real emission
    // nebulae photograph: hydrogen's red-pink, a muted violet, oxygen's teal
    property real nebGain: 0.05
    property vector3d nebPurple: Qt.vector3d(0.62, 0.48, 0.74)
    property vector3d nebPink: Qt.vector3d(0.86, 0.30, 0.38)
    property vector3d nebCyan: Qt.vector3d(0.36, 0.68, 0.66)

    // ── the stars (cosmos-stars.vert has what each means) ──
    // 400 anchors, 3 open clusters of 70, then 243,000 spread evenly over the sky and 41,000 crowding the band:
    // about 6,500 in an orbit view off the band (three times what it was), about 18,000 along it (the lock's opening)
    property int starCount: 284600
    property int anchorCount: 400           // bright stars spread evenly: about ten in every orbit view
    property real anchorLight: 4.5          // their light (before the cap): all get the soft glow, the subtle spikes
    property int clusterCount: 3
    property int clusterSize: 70
    property real clusterSpread: 0.35       // degrees
    property real starLevel: 1
    property real bandShare: 0.144          // of the stars after the anchors and clusters
    property real bandSigma: 7.5            // degrees
    property real fmin: 0.052
    property real fieldGain: 1.3            // the even scatter's light, over the band's
    property real slope: 1.35
    property real fmax: 1.0
    property real starSat: 0.45             // natural colour: blue-white to pale orange, mostly near white
    property int starSeed: 7
    property real sigma: 0.65               // the Gaussian's width, px of the 3D view
    property real spikeFrom: 4.0            // light (before the cap) from which a star gets spikes: the brightest 0.25 % (about 50 in the view along the band)
    property real spikeAmt: 0.15            // subtle
    property real spikeLen: 3               // px
    property real wing: 0.12                // the bright stars' soft glow around the core (a lens's), so size follows brightness

    // ── distant galaxies: [{ dir: [x, y, z] (the sky's own frame), radius (rad), axis, angle (rad),
    //    kind (0 spiral, 1 elliptical), light, arms, pitch, phase }] ──
    property var galaxies: [
        { dir: [-0.91709, 0.20485, 0.34202], radius: 0.016, kind: 0, light: 0.2, axis: 0.7, angle: 0.5, arms: 2, pitch: 0.35, phase: 0.6 },
        { dir: [-0.97066, -0.23289, 0.05982], radius: 0.008, kind: 1, light: 0.12, axis: 0.75, angle: 1.1 }
    ]
    property real galLevel: 1
    property int smudgeCount: 40            // tiny faint galaxies round the sky, away from the band
    readonly property int pointBatch: 1024  // the points of the one small mesh the stars and the faint galaxies are drawn with
    property real smudgeLight: 0.09
    property int smudgeSeed: 3

    // ── the orbit view's under-plane tint ──
    property real underAmt: 0
    property vector3d holo: Qt.vector3d(0, 1, 0.784)
    property vector3d planeN: Qt.vector3d(0, 1, 0)     // the plane's normal in the scene's frame
    property real planeH: 0                             // the camera's height over the plane
    property real underDist: 13.3                       // where the tint's edge lies: the old shell's within 0.2 deg straight ahead, 1 deg at the frame's sides

    // ── dark patches behind the HUD's text groups: zones [[x0, x1, y0, y1], ...] (x in screen heights from
    //    the middle, y from the top: Hud.qml textZones), at most four ──
    property var zones: []
    property real hudDim: 0.85
    property real hudSoft: 0.10
    property real aspect: 1.6
    function zone(i) { const z = zones && zones.length > i ? zones[i] : null; return z ? Qt.vector4d(z[0], z[1], z[2], z[3]) : Qt.vector4d(0, 0, -9, -9); }

    // ── exposure: gentle (A, then halved) ──
    property real exposure: 0               // input: how much bright stuff is in view, 0..1
    property real adaptSeconds: 2.5
    property real expStars: 0.175           // at full exposure the stars lose this much
    property real expFaint: 0.225           // ... and the band, nebulae and galaxies this much
    property real starFloor: 0.7            // and the stars never go below this share of their light
    // ── the flicker: B's countdown at a gentle strength, about every 5 minutes ──
    property bool flickerOn: true
    property string flickerKind: "countdown"
    property real flickerAmp: 0.22
    property real flickerEvery: 300
    property int flickerSeed: 1
    property vector3d glowColor: Qt.vector3d(0.75, 0.25, 0.6)     // "glow" kind only
    property real glowLevel: 0.035
    // ── inputs, per tick ──
    property real lockTime: 0               // seconds since the lock came up (wall time)
    property bool quiet: false              // the flicker must not run (lock-in lines, unlock dive, login panel)
    property bool panelUp: false            // the login panel is up
    property real panelDim: 0.9             // how much the sky dims under it
    property real fade: 1                   // the whole sky's light (the orbit view's intro)
    property real flickerTau: -1            // >= 0: show the flicker this far into an 8 s event (sheets and tests)

    // ── the state (cosmos.js step()) ──
    property real adapted: 0
    property real gate: 1
    property real panel: 0
    property int skip: -1
    property real mult: 1
    property real glow: 0
    function tick(dt) {
        const o = CosmosJs.step({ adapted: adapted, gate: gate, panel: panel, skip: skip },
                                { exposure: exposure, adaptSeconds: adaptSeconds, quiet: quiet, panelUp: panelUp, lockTime: lockTime,
                                  on: flickerOn, kind: flickerKind, amp: flickerAmp, seed: flickerSeed, every: flickerEvery }, dt);
        adapted = o.adapted; gate = o.gate; panel = o.panel; skip = o.skip; mult = o.mult; glow = o.glow;
    }
    readonly property var testShape: flickerTau >= 0 ? CosmosJs.shape(flickerKind, flickerTau, 8, 0, flickerSeed, flickerAmp) : null
    readonly property real flick: testShape ? testShape.mult : mult
    readonly property vector4d veil: Qt.vector4d(glowColor.x, glowColor.y, glowColor.z, glowLevel * (testShape ? testShape.glow : glow))
    readonly property real dim: (1 - panelDim * panel) * fade
    readonly property real faintGain: (1 - expFaint * adapted) * flick * dim
    readonly property real starGain: starLevel * Math.max(starFloor, 1 - expStars * adapted) * flick * dim

    Node {
    eulerRotation: cosmos.orient
    Node {
    eulerRotation.y: -135               // the band's frame (the creator's shell lay so: the bulge at the same place)
    scale: Qt.vector3d(1, 1, 1).times(cosmos.radius)

    // ── the background: a latitude-longitude sphere, its texture coordinates in its vertices ──
    Model {
        // drawn after everything else that is opaque, so what covers it saves its pixels
        depthBias: 1e6
        // 128 x 64 cells, made by cosmos-sphere.py beside it (a file: nothing to build at load)
        source: "cosmos-sphere.mesh"
        materials: CustomMaterial {
            shadingMode: CustomMaterial.Unshaded
            cullMode: Material.NoCulling
            vertexShader: "cosmos.vert"
            fragmentShader: "cosmos.frag"
            property TextureInput ownTex: TextureInput {
                texture: Texture {
                    source: "cosmos-sky.png"
                    mipFilter: Texture.None
                    tilingModeHorizontal: Texture.Repeat; tilingModeVertical: Texture.ClampToEdge
                }
            }
            property real bandGain: cosmos.bandGain
            property real laneAmt: cosmos.laneAmt
            property real dustEdge: cosmos.dustEdge
            property real dustSoft: cosmos.dustSoft
            property vector3d ownWarm: cosmos.ownWarm
            property vector3d ownCool: cosmos.ownCool
            property real nebGain: cosmos.nebGain
            property vector3d nebPurple: cosmos.nebPurple
            property vector3d nebPink: cosmos.nebPink
            property vector3d nebCyan: cosmos.nebCyan
            property real faintGain: cosmos.faintGain
            property vector4d veil: cosmos.veil
            // shared with the other two draws
            property real zoom: cosmos.zoom
            property real hudDim: cosmos.hudDim
            property real hudSoft: cosmos.hudSoft
            property real aspect: cosmos.aspect
            property vector4d hz0: cosmos.zone(0)
            property vector4d hz1: cosmos.zone(1)
            property vector4d hz2: cosmos.zone(2)
            property vector4d hz3: cosmos.zone(3)
            property real underAmt: cosmos.underAmt
            property vector3d holo: cosmos.holo
            property vector3d planeN: cosmos.planeN
            property real planeH: cosmos.planeH
            property real underDist: cosmos.underDist
        }
    }

    // ── the stars: starCount points, all made in the vertex shader ──
    Model {
        visible: cosmos.starLevel > 0 && cosmos.starCount > 0
        depthBias: 1e6
        scale: Qt.vector3d(0.99, 0.99, 0.99)
        // pointBatch points, shared with the faint galaxies; the points carry nothing (the shaders make
        // everything from the index): their positions only give the mesh bounds around the sphere
        geometry: ProceduralMesh {
            id: pointBatchMesh
            primitiveMode: ProceduralMesh.Points
            Component.onCompleted: {
                const pos = new Array(cosmos.pointBatch).fill(Qt.vector3d(0, 0, 0));
                pos[0] = Qt.vector3d(-1, -1, -1); pos[1] = Qt.vector3d(1, 1, 1);
                positions = pos;
            }
        }
        // drawn ceil(starCount / pointBatch) times; every copy where the model is (the shader takes only its index)
        instancing: PointCopies { count: Math.ceil(cosmos.starCount / cosmos.pointBatch) }
        materials: CustomMaterial {
            shadingMode: CustomMaterial.Unshaded
            cullMode: Material.NoCulling
            vertexShader: "cosmos-stars.vert"
            fragmentShader: "cosmos-stars.frag"
            sourceBlend: CustomMaterial.One
            destinationBlend: CustomMaterial.One
            depthDrawMode: Material.NeverDepthDraw
            property real starGain: cosmos.starGain
            property real starCount: cosmos.starCount
            property real pointBatch: cosmos.pointBatch
            property real bandShare: cosmos.bandShare
            property real anchorCount: cosmos.anchorCount
            property real fieldGain: cosmos.fieldGain
            property real anchorLight: cosmos.anchorLight
            property real clusterCount: cosmos.clusterCount
            property real clusterSize: cosmos.clusterSize
            property real clusterSpread: cosmos.clusterSpread * Math.PI / 180
            property real bandSigma: cosmos.bandSigma * Math.PI / 180
            property real fmin: cosmos.fmin
            property real slope: cosmos.slope
            property real fmax: cosmos.fmax
            property real starSat: cosmos.starSat
            property real starSeed: cosmos.starSeed
            property real sigma: cosmos.sigma
            property real spikeFrom: cosmos.spikeFrom
            property real spikeAmt: cosmos.spikeAmt
            property real spikeLen: cosmos.spikeLen
            property real wing: cosmos.wing
            property real zoom: cosmos.zoom
            property real hudDim: cosmos.hudDim
            property real hudSoft: cosmos.hudSoft
            property real aspect: cosmos.aspect
            property vector4d hz0: cosmos.zone(0)
            property vector4d hz1: cosmos.zone(1)
            property vector4d hz2: cosmos.zone(2)
            property vector4d hz3: cosmos.zone(3)
            property real underAmt: cosmos.underAmt
            property vector3d holo: cosmos.holo
            property vector3d planeN: cosmos.planeN
            property real planeH: cosmos.planeH
            property real underDist: cosmos.underDist
        }
    }

    // ── tiny faint galaxies: smudgeCount points, all made in the vertex shader ──
    Model {
        visible: cosmos.galLevel > 0 && cosmos.smudgeCount > 0
        depthBias: 1e6
        scale: Qt.vector3d(0.985, 0.985, 0.985)
        geometry: pointBatchMesh                // the stars' points (one copy holds all of them)
        instancing: PointCopies { count: Math.ceil(cosmos.smudgeCount / cosmos.pointBatch) }
        materials: CustomMaterial {
            shadingMode: CustomMaterial.Unshaded
            cullMode: Material.NoCulling
            vertexShader: "cosmos-smudges.vert"
            fragmentShader: "cosmos-smudges.frag"
            sourceBlend: CustomMaterial.One
            destinationBlend: CustomMaterial.One
            depthDrawMode: Material.NeverDepthDraw
            property real gain: cosmos.galLevel * cosmos.faintGain
            property real smudgeCount: cosmos.smudgeCount
            property real pointBatch: cosmos.pointBatch
            property real smudgeLight: cosmos.smudgeLight
            property real smudgeSeed: cosmos.smudgeSeed
            property real zoom: cosmos.zoom
            property real hudDim: cosmos.hudDim
            property real hudSoft: cosmos.hudSoft
            property real aspect: cosmos.aspect
            property vector4d hz0: cosmos.zone(0)
            property vector4d hz1: cosmos.zone(1)
            property vector4d hz2: cosmos.zone(2)
            property vector4d hz3: cosmos.zone(3)
            property real underAmt: cosmos.underAmt
            property vector3d holo: cosmos.holo
            property vector3d planeN: cosmos.planeN
            property real planeH: cosmos.planeH
            property real underDist: cosmos.underDist
        }
    }

    // ── distant galaxies: a quad each, on the sphere, facing its middle ──
    Repeater3D {
        model: cosmos.galLevel > 0 ? cosmos.galaxies : []
        Node {
            id: gal
            required property var modelData
            readonly property var g: modelData
            readonly property vector3d dir: Qt.vector3d(g.dir[0], g.dir[1], g.dir[2]).normalized()
            position: dir.times(0.98)
            rotation: CosmosJs.facing(dir)
            Model {
                source: "#Rectangle"
                depthBias: 1e6
                // #Rectangle is 100 units across: the galaxy's radius (an angle) on a sphere of 0.98
                scale: Qt.vector3d(1, 1, 1).times(2 * 0.98 * Math.tan(gal.g.radius) / 100)
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    cullMode: Material.NoCulling
                    vertexShader: "cosmos-galaxy.vert"
                    fragmentShader: "cosmos-galaxy.frag"
                    sourceBlend: CustomMaterial.One
                    destinationBlend: CustomMaterial.One
                    depthDrawMode: Material.NeverDepthDraw
                    property vector4d shape: Qt.vector4d(gal.g.axis ?? 1, gal.g.angle ?? 0, gal.g.kind ?? 0, 0)
                    property vector4d look: Qt.vector4d(gal.g.light ?? 0.15, gal.g.arms ?? 2, gal.g.pitch ?? 0.35, gal.g.phase ?? 0)
                    property real gain: cosmos.galLevel * cosmos.faintGain
                    property real zoom: cosmos.zoom
                    property real hudDim: cosmos.hudDim
                    property real hudSoft: cosmos.hudSoft
                    property real aspect: cosmos.aspect
                    property vector4d hz0: cosmos.zone(0)
                    property vector4d hz1: cosmos.zone(1)
                    property vector4d hz2: cosmos.zone(2)
                    property vector4d hz3: cosmos.zone(3)
                    property real underAmt: cosmos.underAmt
                    property vector3d planeN: cosmos.planeN
                    property real planeH: cosmos.planeH
                    property real underDist: cosmos.underDist
                }
            }
        }
    }
    }
    }
}
