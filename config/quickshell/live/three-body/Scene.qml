pragma ComponentBehavior: Bound
// The 3D part of the scene. World units and axes are Wallpaper Engine's
// (right-handed, Y up, camera at z=6 looking down -Z, horizontal FOV 50).
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers
import QtQuick3D.Particles3D

View3D {
    id: view
    property string assets
    property var bodies: []        // as drawn: view-tilted (see viewTilt)
    property var rawBodies: []     // as the simulation gives them, before the view tilt
    // The camera looks down on the system by this many degrees: shell.qml applies
    // Rx(viewTilt) about the centre of mass to bodies and trails, the sky and the
    // orbit plane get the same turn here.
    property real viewTilt: 0
    property real fov: 50          // horizontal field of view, degrees (the creator's is 50)
    property real rotX: 0
    property real rotY: 0
    property real gjz: 0
    property real runtime: 0
    // depth aids, any of: "ribbon" "dots" "grid" (space separated); see shell.qml. Apparent
    // sizes are never adjusted by hand: the perspective camera alone makes near things larger.
    property string depth: ""
    // which bodies show their trail (cord and ground track): only the planet by default
    property var trailFor: [false, false, false, true]
    property var trails: []        // Sim.getTrails(): per body {color, colorHex, points:[{x,y,z,alpha,size}]} oldest first
    property int frame: 0          // bumps once per simulation step (trails are mutated in place)
    // The dive (SimDriver.qml dive(), the lock screen's way out): the camera leaves its
    // place and flies at the planet. At rest these are the fixed camera everything else
    // here was built around, and `dive` is 0.
    property vector3d camPos: Qt.vector3d(0, 0, 6)
    property real camYaw: 0        // degrees
    property real camPitch: 0
    property real camNear: 0.01
    property real dive: 0          // 0..1 of the dive
    function ramp(a, b, x) { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); }
    // what hangs on the planet (trail cord, ground track, drop beam) goes first: the cord is
    // as blue as the planet and lies on the way in
    readonly property real diveClear: ramp(0, 0.16, dive)
    // the planet's own light comes up as it grows, so the world that fills the view is a
    // lit blue one whichever side the camera arrives on
    readonly property real diveGlow: ramp(0.12, 0.6, dive)
    readonly property vector3d planetBase: Qt.vector3d(0.62 - 0.334 * diveGlow, 0.78 - 0.176 * diveGlow, 1.0)    // to #499aff
    // … and blue also under the orbit plane: the plane's tint on the planet goes as its light comes
    readonly property real planetUnder: 1 - diveGlow
    // A star the camera comes close to on its way in is let go: it shrinks away, its light and its beam with it,
    // between 10 and 2 of its radii from the camera, so the camera never cuts into a sun nor has one
    // fill the view on the way (the dive only; 1 = as it is)
    function diveNear(i) {
        if (dive <= 0 || i > 2 || bodies.length <= i) return 1;
        const r = radii[i], d = Math.hypot(bx(i) - camPos.x, by(i) - camPos.y, bz(i) - camPos.z);
        return ramp(2 * r, 10 * r, d);
    }
    // How much of a star's light falls under the HUD's text (hudZones, Hud.qml textZones: [x0, x1, y0, y1],
    // x in screen heights from the middle, y from the top), 0..1: its glare is turned down there, as the
    // satellite view does (SatelliteView.qml), so the text stays readable over a sun (at rest only)
    function hudCover(i) {
        if (dive > 0 || !hudZones || hudZones.length === 0 || i > 2 || bodies.length <= i) return 0;
        const d = camPos.z - bz(i);
        if (d <= 0.05) return 0;
        const k = (width / Math.max(1, height)) / (2 * Math.tan(fov / 2 * Math.PI / 180) * d);
        const x = bx(i) * k, y = 0.5 - by(i) * k, rad = Math.max(1e-4, 5 * radii[i] * k);
        let best = 0;
        for (let j = 0; j < hudZones.length; j++) {
            const z = hudZones[j], dx = Math.max(z[0] - x, 0, x - z[1]), dy = Math.max(z[2] - y, 0, y - z[3]);
            best = Math.max(best, 1 - ramp(0, 1, Math.hypot(dx, dy) / rad));
        }
        return best;
    }

    // radii (world units): the creator's are 0.03 / 0.023 / 0.016 / 0.01; shell.qml sets the
    // stars 1.6x larger so their shading has room to show. HDR colours: scene-spec section 6
    property var radii: [0.03, 0.023, 0.016, 0.01]
    readonly property var colors: [Qt.vector3d(0.95, 0.94, 0.88), Qt.vector3d(1.57, 1.07, 0.80),
                                   Qt.vector3d(1.84, 0.67, 0.39), Qt.vector3d(0.99, 1.48, 1.71)]
    // light colour of each star's halo and spikes (the creator's spike tint, pushed
    // towards each body's own colour)
    readonly property var tints: [Qt.vector3d(1.0, 0.86, 0.72), Qt.vector3d(1.0, 0.74, 0.58),
                                  Qt.vector3d(1.0, 0.50, 0.30), Qt.vector3d(0.62, 0.80, 1.0)]
    // each star turns about its own tilted axis (unit vectors in the simulation's frame;
    // radians per second: one turn in about 26, 37 and 20 s)
    readonly property var spinAxes: [Qt.vector3d(0.26, 0.93, 0.26), Qt.vector3d(-0.42, 0.87, 0.26), Qt.vector3d(0.17, 0.80, -0.57), Qt.vector3d(0, 1, 0)]
    readonly property var spinRates: [0.24, 0.17, 0.31, 0]
    // glow pulse: 4.6 s breathing between ~0.11 and ~0.94, all three stars in phase
    readonly property real pulse: {
        const s = 0.5 - 0.5 * Math.cos(1.37 * runtime);
        const p = Math.pow(s * s * (3 - 2 * s), 0.89);
        return 0.114 + 0.824 * p;
    }
    function bx(i) { return bodies.length > i ? bodies[i].x : 0; }
    function by(i) { return bodies.length > i ? bodies[i].y : 0; }
    function bz(i) { return bodies.length > i ? bodies[i].z : 0; }
    function rbx(i) { return rawBodies.length > i ? rawBodies[i].x : 0; }
    function rby(i) { return rawBodies.length > i ? rawBodies[i].y : 0; }
    function rbz(i) { return rawBodies.length > i ? rawBodies[i].z : 0; }

    readonly property bool ribbonOn: depth.indexOf("ribbon") >= 0
    readonly property bool dotsOn: depth.indexOf("dots") >= 0
    readonly property bool gridOn: depth.indexOf("grid") >= 0

    // "grid": the orbit plane is the simulation's y = 0 plane through the centre of
    // mass, turned like the bodies are: R = Ry(rotY) * Rx(gridPitch), normal = R * (0,1,0).
    // gridN is that normal before the view tilt (for the drop lines, which live inside
    // the tilted group), floorN after it (for the ground tracks, built in view space).
    readonly property real gridPitch: -rotX
    readonly property vector3d gridN: {
        const a = gridPitch * Math.PI / 180, b = rotY * Math.PI / 180;
        return Qt.vector3d(Math.sin(a) * Math.sin(b), Math.cos(a), Math.sin(a) * Math.cos(b));
    }
    readonly property vector3d floorN: {
        const t = viewTilt * Math.PI / 180, c = Math.cos(t), s = Math.sin(t);
        return Qt.vector3d(gridN.x, gridN.y * c - gridN.z * s, gridN.y * s + gridN.z * c);
    }
    // the projection's one colour (the desktop's neon cyan)
    readonly property color gridColor: "#00ffc8"
    readonly property vector3d holo: Qt.vector3d(gridColor.r, gridColor.g, gridColor.b)
    // Everything in the scene below the plane takes a light tint of the projection's hue
    // (0 without the grid): bodies, their light and trails, the beams, the light they
    // cast on the plane, the dust and the sky.
    readonly property real underAmt: gridOn ? 0.28 : 0
    readonly property real underDim: gridOn ? 0.2 : 0       // bodies are also this much dimmer there
    // per body: the two pale stars show any tint strongly, so they get much less of it
    readonly property var underScale: [0.35, 0.35, 1, 1]
    // Where a body that draws a trail went through the plane: up to four recent crossings
    // as {x, y on the plane's quad, t = runtime then}; grid.frag draws a ring spreading from each.
    property var crossings: [null, null, null, null]
    property var lastH: [0, 0, 0, 0]
    function noteCrossings() {
        const hs = [];
        let cs = null;
        for (let i = 0; i < 4; i++) {
            const h = planeH(i);
            hs.push(h);
            if (trailFor[i] && gjz < 0.5 && lastH[i] !== 0 && (h > 0) !== (lastH[i] > 0)) {
                const l = planeLocal(i);
                cs = (cs || crossings).slice(1);
                cs.push({ x: l.x, y: l.y, t: runtime });
            }
        }
        lastH = hs;
        if (cs) crossings = cs;
    }
    function crossing(k) {
        const c = crossings[k];
        return c ? Qt.vector3d(c.x, c.y, runtime - c.t) : Qt.vector3d(0, 0, 1e6);
    }
    // Eclipses. How much of body i's disc is hidden behind bodies nearer the camera, 0..1,
    // from the discs as the camera at (0, 0, 6) sees them.
    function lensFrac(r, R, d) {
        if (d >= r + R) return 0;
        if (d <= Math.abs(R - r)) return R >= r ? 1 : (R * R) / (r * r);
        const a = r * r * Math.acos((d * d + r * r - R * R) / (2 * d * r));
        const b = R * R * Math.acos((d * d + R * R - r * r) / (2 * d * R));
        const k = 0.5 * Math.sqrt((-d + r + R) * (d + r - R) * (d - r + R) * (d + r + R));
        return (a + b - k) / (Math.PI * r * r);
    }
    function covered(i) {
        const di = 6 - bz(i);
        if (di <= 0.1) return 0;
        const xi = bx(i) / di, yi = by(i) / di, ri = radii[i] / di;
        let c = 0;
        for (let j = 0; j < 4; j++) {
            const dj = 6 - bz(j);
            if (j === i || dj >= di || dj <= 0.1) continue;
            c = Math.max(c, lensFrac(ri, radii[j] / dj, Math.hypot(bx(j) / dj - xi, by(j) / dj - yi)));
        }
        return Math.min(1, c);
    }
    function underTint(c, amt) {
        const l = 0.3 * c.x + 0.6 * c.y + 0.1 * c.z;
        return c.times(1 - amt).plus(holo.times(l * 1.15 * amt));
    }
    // star i's light colour as it falls on the plane
    function lightTint(i) { return underTint(tints[i], underAmt * underScale[i] * Math.max(0, Math.min(1, (0.01 - planeH(i)) / 0.06))); }
    // the projection's size: gridRings rings gridStep apart (0.375 units = 2.5 AU), so its
    // rim is 1.5 units from the centre of mass
    readonly property real gridStep: 0.375
    readonly property int gridRings: 4
    readonly property real gridRadius: gridStep * gridRings
    readonly property real projectorDepth: 0.8       // the emitter sits this far under the plane's centre
    FontLoader { id: labelFont; source: view.assets + "/fonts/Rajdhani-Medium.otf" }
    // body i in the plane's own frame, as grid.frag wants it: where it stands over the
    // quad (x, y in world units from the centre) and how high (always positive)
    function planeLocal(i) {
        const a = gridPitch * Math.PI / 180, b = rotY * Math.PI / 180;
        const x = rbx(i), y = rby(i), z = rbz(i) - gjz;
        const x1 = x * Math.cos(b) - z * Math.sin(b), z1 = x * Math.sin(b) + z * Math.cos(b);
        const y2 = y * Math.cos(a) + z1 * Math.sin(a), z2 = -y * Math.sin(a) + z1 * Math.cos(a);
        return Qt.vector3d(x1, -z2, Math.abs(y2));
    }
    // 1 while body i stands over the projection, fading to 0 as its foot point passes the rim
    function overPlane(i) {
        const l = planeLocal(i), d = Math.hypot(l.x, l.y);
        const t = Math.max(0, Math.min(1, (d - 0.95 * gridRadius) / (0.2 * gridRadius)));
        return 1 - t * t * (3 - 2 * t);
    }
    // signed height of body i above the plane
    function planeH(i) { return rbx(i) * gridN.x + rby(i) * gridN.y + (rbz(i) - gjz) * gridN.z; }

    environment: ExtendedSceneEnvironment {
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

    // Trail points for the trail tubes and ground tracks: one float texel per point, the
    // four bodies side by side in one row. Each body's block holds its trail oldest
    // first, right-aligned (padded with the oldest point), and ends with the body itself.
    readonly property int trailLen: 400
    property var trailBuf: null
    function uploadTrails() {
        const N = trailLen, W = N + 1;
        if (!trailBuf) trailBuf = new Float32Array(4 * W * 4);
        const buf = trailBuf;
        for (let b = 0; b < 4; b++) {
            const pts = trails.length > b ? trails[b].points : [];
            const n = Math.min(pts.length, N), j0 = pts.length - n;
            const hx = bx(b), hy = by(b), hz = bz(b);
            const px = n > 0 ? pts[j0].x : hx, py = n > 0 ? pts[j0].y : hy, pz = n > 0 ? pts[j0].z : hz;
            let o = b * W * 4;
            for (let k = N - n; k > 0; k--, o += 4) { buf[o] = px; buf[o + 1] = py; buf[o + 2] = pz; }
            for (let j = j0; j < pts.length; j++, o += 4) { const p = pts[j]; buf[o] = p.x; buf[o + 1] = p.y; buf[o + 2] = p.z; }
            buf[o] = hx; buf[o + 1] = hy; buf[o + 2] = hz;
        }
        trailData.textureData = buf.buffer;
    }
    onFrameChanged: {
        if (ribbonOn || gridOn) uploadTrails();
        if (gridOn) noteCrossings();
    }
    Texture {
        id: trailPoints
        minFilter: Texture.Nearest; magFilter: Texture.Nearest; mipFilter: Texture.None
        generateMipmaps: false
        textureData: ProceduralTextureData {
            id: trailData
            width: 4 * (view.trailLen + 1); height: 1
            format: TextureData.RGBA32F
        }
    }
    // the strip the ground tracks share: UV0 = (point index, side), ribbon.vert does the rest
    ProceduralMesh {
        id: ribbonMesh
        Component.onCompleted: {
            const N = view.trailLen, pos = [], uv = [], idx = [];
            for (let k = 0; k <= N; k++) {
                // positions only give the mesh bounds that cover the scene
                const e = k === 0 ? -4 : (k === N ? 4 : 0);
                pos.push(Qt.vector3d(e, e, e), Qt.vector3d(e, e, e));
                uv.push(Qt.vector2d(k, 0), Qt.vector2d(k, 1));
                if (k < N) idx.push(2 * k, 2 * k + 1, 2 * k + 2, 2 * k + 1, 2 * k + 3, 2 * k + 2);
            }
            positions = pos; uv0s = uv; indexes = idx;
        }
    }

    // the tube all trails share: rings of tubeSides vertices, UV0 = (point index, side)
    readonly property int tubeSides: 8
    ProceduralMesh {
        id: tubeMesh
        Component.onCompleted: {
            const N = view.trailLen, M = view.tubeSides, pos = [], uv = [], idx = [];
            for (let k = 0; k <= N; k++) {
                const e = k === 0 ? -4 : (k === N ? 4 : 0);
                for (let s = 0; s < M; s++) {
                    pos.push(Qt.vector3d(e, e, e));
                    uv.push(Qt.vector2d(k, s));
                    if (k < N) {
                        const a = k * M + s, b = k * M + (s + 1) % M, c = a + M, d = b + M;
                        idx.push(a, c, b, b, c, d);
                    }
                }
            }
            positions = pos; uv0s = uv; indexes = idx;
        }
    }

    PerspectiveCamera {
        position: view.camPos
        eulerRotation: Qt.vector3d(view.camPitch, view.camYaw, 0)
        fieldOfView: view.fov
        fieldOfViewOrientation: PerspectiveCamera.Horizontal
        clipNear: view.camNear; clipFar: 200
    }

    // The sky (Cosmos.qml): infinitely far, centred on the camera, turning with the view (it lives in the
    // simulation's frame, as the bodies do). The creator's shell it replaces had two behaviours, kept:
    //   * the intro dolly: the sky shrinks from about 1.9x to 1x as gjz runs 50 -> 0 (the shell's
    //     apparent scale, R / (R + 6 - 0.4 gjz) with R = 7.2 (1 + 49 gjz / 50), over its value at rest),
    //     and only comes in once that wall is inside the far plane (gjz below about 28)
    //   * the under-plane tint (the sky below the orbit plane's horizon takes the projection's hue)
    // Picture.qml feeds the rest: the HUD's text zones (dark patches behind them), the login panel,
    // and quiet (the flicker waits through the lock-in lines, the dive and the panel).
    property var hudZones: []
    property bool skyQuiet: false
    property bool skyFlicker: true                  // the book's flicker at all (Picture.qml: on the lock only)
    property bool panelUp: false
    readonly property alias cosmos: cosmos
    readonly property real skyZoom: {
        const R = 7.2 * (1 + 49 * gjz / 50);
        return R / (R + 6 - 0.4 * gjz) / (7.2 / 13.2);
    }
    // How much bright stuff is in view, 0..1, for the sky's exposure: each star by its disc's size on
    // screen (a little at the first star's usual size, about 0.017 screen heights; all of it at 0.024,
    // as near as they come: the stars keep their distance, so the sky breathes with their small swings), less
    // what a nearer body hides of it, fading as it leaves the frame.
    readonly property real skyExposure: {
        const th = Math.tan(fov / 2 * Math.PI / 180), asp = width / Math.max(1, height);
        let e = 0;
        for (let i = 0; i < 3 && i < bodies.length; i++) {
            const d = camPos.z - bz(i);
            if (d <= 0.05) continue;
            const k = asp / (2 * th * d);                       // screen heights per world unit at that distance
            const r = radii[i] * k, x = Math.abs(bx(i) * k), y = Math.abs(by(i) * k);
            const out = Math.max(x - asp / 2, y - 0.5);         // how far past the frame's edge, screen heights
            e += ramp(0.015, 0.024, r) * (1 - ramp(r, r + 0.15, out)) * (1 - covered(i));
        }
        return Math.min(1, e);
    }
    // the sky steps on the simulation's tick, by wall time (so it never asks for a frame of its own)
    property bool skyTicks: true                    // false: whoever drives the scene ticks the sky itself (sheets)
    // on runtime, which moves on every step (also through the dive, when `frame` stands still)
    onRuntimeChanged: if (skyTicks) skyTick()
    property real skyT0: Date.now()
    property real skyLast: 0
    function skyTick() {
        const now = Date.now();
        cosmos.lockTime = (now - skyT0) / 1000;
        cosmos.tick(skyLast ? (now - skyLast) / 1000 : 0);
        skyLast = now;
    }
    Node {
        position: view.camPos
        eulerRotation.x: view.viewTilt
        Node {
            eulerRotation: Qt.vector3d(-view.rotX, view.rotY, 0)
            Cosmos {
                id: cosmos
                objectName: "cosmos"
                zoom: view.skyZoom
                fade: 1 - view.ramp(26, 30, view.gjz)
                underAmt: view.underAmt
                holo: view.holo
                planeN: view.floorN
                planeH: view.camPos.x * view.floorN.x + view.camPos.y * view.floorN.y + (view.camPos.z - view.gjz) * view.floorN.z
                zones: view.hudZones
                aspect: view.width / Math.max(1, view.height)
                exposure: view.skyExposure
                quiet: view.skyQuiet
                flickerOn: view.skyFlicker
                panelUp: view.panelUp
            }
        }
    }

    // "MAIN 0-1": the dust turns with the view and follows the intro dolly at 40 %
    Node {
    eulerRotation.x: view.viewTilt
    Node {
        eulerRotation: Qt.vector3d(-view.rotX, view.rotY, 0)
        z: 0.4 * view.gjz

        // dust: soft dots drifting around the system (objects 2097, 2084). This node's
        // frame is the orbit plane's (y = 0 is the plane) and the dust only drifts along x,
        // so it is emitted in two halves: above the plane in its own colour, below it with
        // the under-plane tint. Kept 1.5 units clear of the camera so no dot fills the view.
        ParticleSystem3D {
            SpriteParticle3D {
                id: dust
                sprite: Texture { source: view.assets + "/textures/particle_halo.png" }
                maxAmount: 170
                billboard: true
                blendMode: SpriteParticle3D.Screen
                color: "#f1deff"
                colorVariation: Qt.vector4d(0.15, 0.1, 0.05, 0.3)
                fadeInDuration: 1500; fadeOutDuration: 1500
                particleScale: 0.035
            }
            SpriteParticle3D {
                id: dustUnder
                sprite: Texture { source: view.assets + "/textures/particle_halo.png" }
                maxAmount: 170
                billboard: true
                blendMode: SpriteParticle3D.Screen
                color: {
                    const c = view.underTint(Qt.vector3d(0.945, 0.871, 1.0), view.underAmt);
                    return Qt.rgba(Math.min(1, c.x), Math.min(1, c.y), Math.min(1, c.z), 1);
                }
                colorVariation: Qt.vector4d(0.15, 0.1, 0.05, 0.3)
                fadeInDuration: 1500; fadeOutDuration: 1500
                particleScale: 0.035
            }
            ParticleEmitter3D {
                particle: dust
                y: 2.5
                shape: ParticleShape3D { type: ParticleShape3D.Cube; fill: true; extents: Qt.vector3d(5, 2.5, 4.5) }
                emitRate: 20; lifeSpan: 7500; lifeSpanVariation: 2500
                particleScale: 0.9; particleScaleVariation: 0.75
                velocity: VectorDirection3D { direction: Qt.vector3d(-0.0134, 0, 0) }
            }
            ParticleEmitter3D {
                particle: dustUnder
                y: -2.5
                shape: ParticleShape3D { type: ParticleShape3D.Cube; fill: true; extents: Qt.vector3d(5, 2.5, 4.5) }
                emitRate: 20; lifeSpan: 7500; lifeSpanVariation: 2500
                particleScale: 0.9; particleScaleVariation: 0.75
                velocity: VectorDirection3D { direction: Qt.vector3d(-0.0134, 0, 0) }
            }
        }
    }
    }

    // depth aid "grid": the orbit plane as a holographic projection (one quad, grid.frag),
    // with range labels lying on it and the projector's cone of light under it ...
    Repeater3D {
        model: view.gridOn ? 1 : 0
        Node {
            z: view.gjz
            eulerRotation.x: view.viewTilt
            Node {
            eulerRotation: Qt.vector3d(view.gridPitch, view.rotY, 0)
            Model {
                id: plane
                readonly property real extent: view.gridRadius + 0.2    // half edge, world units: the rim and its ticks
                source: "#Rectangle"
                eulerRotation.x: -90
                scale: Qt.vector3d(1, 1, 1).times(extent / 50)
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    vertexShader: "uv.vert"
                    fragmentShader: "grid.frag"
                    sourceBlend: CustomMaterial.One
                    destinationBlend: CustomMaterial.One
                    depthDrawMode: Material.NeverDepthDraw
                    cullMode: Material.NoCulling
                    property vector3d tint: view.holo
                    property real time: view.runtime
                    property real alpha: 0.36
                    property real extent: plane.extent
                    property real ringStep: view.gridStep
                    property real rings: view.gridRings
                    property real lineW: 0.007          // world units
                    property real spokeGain: 0.8
                    property real dashCount: 18         // dashes on the first ring; ring n has n times as many
                    property real dashDuty: 0.62
                    property real dashSpeed: 0.004      // turns per second of the first ring
                    property real dotStep: 0.075        // world units between the dots of a spoke
                    property real dotSize: 0.016
                    property real tickLen: 0.045
                    property real rimGain: 1.0
                    property real splitAmt: 0.012       // colour split of the rings at the rim, as a fraction of the radius
                    property real scanAmp: 0.3
                    property real scanFreq: 90
                    property real scanSpeed: 2.2
                    property real pingPeriod: 6         // seconds between pings
                    property real pingGain: 1.6
                    property real pingFill: 0.07
                    property real flicker: 0.07
                    property real glitch: 0.012         // chance per eighth of a second
                    property vector3d k0: view.crossing(0)
                    property vector3d k1: view.crossing(1)
                    property vector3d k2: view.crossing(2)
                    property vector3d k3: view.crossing(3)
                    property real crossLife: 4          // seconds a crossing ring lasts
                    property real crossGain: 1.5
                    // the creator's flat centre circle and outer arcs, redrawn on the plane:
                    // ring `hiRing` and the outermost ring are brighter (the first also wider)
                    property real hiRing: 1
                    property real hiGain: 1.6
                    property real outerGain: 0.7
                    // each star lights the plane under it: (x, y on the quad, height) and colour
                    property vector3d l0: view.planeLocal(0)
                    property vector3d l1: view.planeLocal(1)
                    property vector3d l2: view.planeLocal(2)
                    property vector3d c0: view.lightTint(0)
                    property vector3d c1: view.lightTint(1)
                    property vector3d c2: view.lightTint(2)
                    property real poolGain: 0.22
                    property real meshStep: 0.1         // world units between the mesh lines the light shows
                    property real meshGain: 2.6
                    property real floorGlow: 0.22       // how much of the light fills between the lines
                }
            }
            // range labels lying on the plane, twice around each ring (1 unit = 6.68 AU)
            Repeater3D {
                model: 8
                Node {
                    id: label
                    required property int index
                    readonly property real ringR: view.gridStep * (1 + index % 4)
                    readonly property real az: (index < 4 ? 20 : 200) * Math.PI / 180
                    x: (ringR + 0.045) * Math.cos(az); y: 0.002; z: -(ringR + 0.045) * Math.sin(az)
                    // tangent to the ring; turned round while on the near side so it reads upright
                    readonly property bool near: Math.sin(az + view.rotY * Math.PI / 180) < 0
                    eulerRotation: Qt.vector3d(-90, (index < 4 ? 20 : 200) - 90 + (near ? 180 : 0), 0)
                    scale: Qt.vector3d(0.0017, 0.0017, 0.0017)
                    Text {
                        anchors.centerIn: parent
                        text: (label.ringR * 6.68).toFixed(1) + " AU"
                        color: view.gridColor; opacity: 0.55
                        font.family: labelFont.name; font.pixelSize: 26; font.letterSpacing: 2
                    }
                }
            }
            // the projector: a faint cone of light from an emitter under the centre up to the rim
            Model {
                source: "#Cone"       // base at its origin, turned over: base on the plane, tip at the emitter
                eulerRotation.x: 180
                scale: Qt.vector3d(2 * view.gridRadius / 100, view.projectorDepth / 100, 2 * view.gridRadius / 100)
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    vertexShader: "cone.vert"
                    fragmentShader: "cone.frag"
                    sourceBlend: CustomMaterial.One
                    destinationBlend: CustomMaterial.One
                    depthDrawMode: Material.NeverDepthDraw
                    cullMode: Material.NoCulling
                    property vector3d tint: view.holo
                    property real time: view.runtime
                    property real gain: 0.12
                    property real camZ: 6
                }
            }
            // the emitter: a point of the plane's light under the centre (gone at the start of a dive, before
            // the camera can pass it)
            Model {
                source: "#Sphere"
                y: -view.projectorDepth
                scale: Qt.vector3d(1, 1, 1).times(0.016 / 50)
                visible: view.diveClear < 1
                materials: PrincipledMaterial {
                    baseColor: "black"
                    emissiveFactor: view.holo.times(2.4 * (1 - view.diveClear))
                }
            }
            }
        }
    }
    // ... and a drop line from each body down (or up) to that plane (positions
    // before the view tilt, inside a group that applies it about the centre of mass)
    Node {
    z: view.gjz
    eulerRotation.x: view.viewTilt
    Node {
    z: -view.gjz
    Repeater3D {
        model: view.gridOn ? 4 : 0
        Node {
            id: drop
            required property int index
            readonly property real h: view.planeH(index)
            readonly property real lineW: 0.006
            // midpoint of body and foot; local Y is the plane normal
            x: view.rbx(index) - view.gridN.x * h / 2
            y: view.rby(index) - view.gridN.y * h / 2
            z: view.rbz(index) - view.gridN.z * h / 2
            eulerRotation: Qt.vector3d(view.gridPitch, view.rotY, 0)
            Model {
                source: "#Cylinder"
                scale: Qt.vector3d(drop.lineW / 100, Math.abs(drop.h) / 100, drop.lineW / 100)
                // a dashed beam flowing from the body to the plane
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    vertexShader: "drop.vert"
                    fragmentShader: "drop.frag"
                    sourceBlend: CustomMaterial.One
                    destinationBlend: CustomMaterial.One
                    depthDrawMode: Material.NeverDepthDraw
                    cullMode: Material.NoCulling
                    property vector3d tint: view.tints[drop.index]
                    property real time: view.runtime
                    property real len: Math.abs(drop.h)
                    property real dir: drop.h >= 0 ? 1 : -1
                    property real dashLen: 0.05
                    property real duty: 0.6
                    property real flow: 1.2
                    // no beam once the body is past the rim (nor on the planet once the camera dives at it)
                    property real gain: 0.5 * view.overPlane(drop.index) * (drop.index === 3 ? 1 - view.diveClear : view.diveNear(drop.index))
                    property vector3d holo: view.holo
                    property real under: drop.h < 0 ? view.underAmt * view.underScale[drop.index] : 0
                }
            }
        }
    }
    }
    }
    // ... and each body's ground track: its trail flattened onto the plane, like a shadow
    Repeater3D {
        model: view.gridOn ? 4 : 0
        TrailRibbon {
            required property int index
            geometry: ribbonMesh; points: trailPoints; row: index; segs: view.trailLen
            visible: view.trailFor[index]
            tint: view.tints[index]
            width: 0.007; gain: 0.33 * (index === 3 ? 1 - view.diveClear : 1); fadePow: 1.2
            flatten: true; planeN: view.floorN; z0: view.gjz
        }
    }

    // depth aid "ribbon": each body's trail as a round cord in space. It leaves the
    // body at its centre (hidden inside the sphere until it comes out of the surface),
    // and where the path doubles back the nearer strand covers the farther one.
    Repeater3D {
        model: view.ribbonOn ? 8 : 0       // per body: the solid pass, then the light-only tail
        TrailTube {
            required property int index
            geometry: tubeMesh; points: trailPoints; row: index % 4; segs: view.trailLen; sides: view.tubeSides
            visible: view.trailFor[index % 4] && !(index % 4 === 3 && view.diveClear >= 1)
            tint: view.tints[index % 4]
            tail: index >= 4
            radius: 0.006 * (index % 4 === 3 ? 1 - view.diveClear : 1)
            gain: 1.25 * (index % 4 === 3 ? 1 - view.diveClear : 1)
            planeN: view.floorN; planeZ: view.gjz; holo: view.holo; underAmt: view.underAmt
            underDim: view.gridOn ? 0.5 : 0; underThin: view.gridOn ? 0.5 : 0
        }
    }
    // depth aid "dots": the creator's trail, one soft dot per trail point
    Repeater3D {
        model: view.dotsOn ? 4 : 0
        TrailDots {
            required property int index
            readonly property int tick: view.frame
            assets: view.assets
            onTickChanged: refresh(view.trails.length > index ? view.trails[index] : null)
        }
    }

    // bodies: positions come rotated and offset from the simulation ("MAIN 0-0" is identity)
    Repeater3D {
        model: 4
        Node {
            id: body
            required property int index
            x: view.bx(index); y: view.by(index); z: view.bz(index)
            readonly property real near: view.diveNear(index)
            visible: near > 0.002
            Model {
                source: "#Sphere"
                scale: Qt.vector3d(1, 1, 1).times(view.radii[body.index] / 50 * body.near)
                // body.frag: limb darkening on the stars, the planet lit by the three stars
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    vertexShader: "body.vert"
                    fragmentShader: "body.frag"
                    property real planet: body.index === 3 ? 1 : 0
                    property vector3d base: body.index === 3 ? view.planetBase : view.colors[body.index]
                    property vector3d limb: Qt.vector3d(0.52, 0.68, 0.84)   // darkening at the edge, red / green / blue
                    property real boost: 1.05
                    property real camZ: 6
                    property real ambient: body.index === 3 ? 0.05 + 0.9 * view.diveGlow : 0.05
                    property real power: 1.1
                    // how bright the stars can make the planet: close to one it burns out to white, which is
                    // how it looks at rest; diving at it, it stays the blue world (lit side a third brighter)
                    property real lightCap: body.index === 3 ? 2.5 - 1.25 * view.diveGlow : 2.5
                    // the star's surface: turning frame, granulation, spots, the other stars' light on it
                    property real time: view.runtime
                    property real yaw: view.rotY * Math.PI / 180
                    property real tilt: view.viewTilt * Math.PI / 180
                    property vector3d axis: view.spinAxes[body.index]
                    property real spin: view.spinRates[body.index]
                    property real seed: 3.7 + body.index * 7.3
                    property real grain: 0.2
                    property real spots: 0.4
                    property real crossLight: 0.07
                    property vector3d s0: Qt.vector3d(view.bx(0), view.by(0), view.bz(0))
                    property vector3d s1: Qt.vector3d(view.bx(1), view.by(1), view.bz(1))
                    property vector3d s2: Qt.vector3d(view.bx(2), view.by(2), view.bz(2))
                    property vector3d c0: view.tints[0]
                    property vector3d c1: view.tints[1]
                    property vector3d c2: view.tints[2]
                    property vector3d planeN: view.floorN
                    property real planeZ: view.gjz
                    property vector3d holo: view.holo
                    property real underAmt: view.underAmt * view.underScale[body.index] * (body.index === 3 ? view.planetUnder : 1)
                    property real underDim: view.underDim * (body.index === 3 ? view.planetUnder : 1)
                }
            }
            // star light: corona, halo and diffraction spikes from star.frag on a quad 0.45 of the
            // creator's glow quad (512 px * 0.13 * radius), which is all they reach; the
            // planet gets a small plain halo
            Model {
                source: "#Rectangle"
                scale: Qt.vector3d(1, 1, 1).times(512 * 0.13 * view.radii[body.index] / 100 * 0.45 * (body.index < 3 ? 1 : 0.5) * body.near)
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    vertexShader: "star.vert"
                    fragmentShader: "star.frag"
                    // adds its light and, through alpha, darkens a ring of whatever is behind
                    sourceBlend: CustomMaterial.One
                    destinationBlend: CustomMaterial.OneMinusSrcAlpha
                    depthDrawMode: Material.NeverDepthDraw
                    cullMode: Material.NoCulling
                    property vector3d tint: view.tints[body.index]
                    property real pulse: body.index < 3 ? 0.55 + 0.45 * view.pulse : 1
                    property real time: view.runtime
                    property real phase: body.index * 1.7
                    // eclipse: the light fades as a nearer body covers this one's disc
                    // … and under the HUD's text it is turned down (hudCover)
                    property real gain: (body.index < 3 ? 1.0 : 0.6) * (1 - 0.85 * view.covered(body.index)) * (1 - 0.6 * view.hudCover(body.index))
                    property real sep: body.index < 3 ? 0.62 : 0   // how dark the separation ring makes what is behind
                    property real coreSize: 0.044
                    property real haloSize: body.index < 3 ? 0.067 : 0.11
                    property real spike: body.index < 3 ? 0.14 : 0.0
                    // the disc's radius on this quad: radius / (half of 512 * 0.13 * radius * 0.45)
                    property real discR: body.index < 3 ? 1 / (0.5 * 512 * 0.13 * 0.45) : 2 / (0.5 * 512 * 0.13 * 0.45)
                    property real corona: body.index < 3 ? 1.0 : 0.0
                    property vector3d planeN: view.floorN
                    property real planeZ: view.gjz
                    property vector3d holo: view.holo
                    property real underAmt: view.underAmt * view.underScale[body.index]
                    property real underDim: view.underDim
                    property real spikeSharp: 85
                    property real spikeLen: 15
                }
            }
        }
    }
}
