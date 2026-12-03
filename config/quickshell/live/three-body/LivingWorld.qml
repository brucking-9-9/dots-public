// The planet as a living world: a globe with oceans, land, ice and cloud, lit by the three
// suns, that looks the way the scene says it is. Frozen over when the suns are far,
// temperate in between, its seas boiled off and its rock glowing after a close pass, with
// towns on the night side while the HUD reports a civilization.
//
// A drop-in for the planet's sphere: put it where the planet is (x, y, z in the scene's
// units), give it the planet's drawn `radius` and the suns' positions in the same
// coordinates. It works under any camera (the shader takes the camera from Qt Quick 3D)
// and brings its own material: world.vert / world.frag, compiled at run time, and a small
// noise texture made here. It is drawn blended (soft edge, a thin rim of air) and writes
// no depth: it sorts with the scene's other see-through things, nearest last.
//
// Inputs from the scene. World.lore(sim.hudShared, sim.hudState.cfg) gives the HUD's side of
// them in one object (temperature, hydrated, civilized, civCount, civAge, civCause, civLastAge):
//   temperature   degrees C, the HUD's without its +-10 swing (shared.temSteady)
//   hydrated      the HUD's state line says "Rehydration" (false: "Dehydration"), by the steady temperature
//   hudHydrated   the same, as the line itself shows it (the swung temperature): the city lights need both
//   civilized, civCount, civAge, civCause, civLastAge    the HUD's civilization log: one lives;
//                 which one it is; its age in years; how the last one ended and how long it lived
//   hudConfig     the HUD's config (sim.hudState.cfg): every threshold and the suns' luminosities
//   time          seconds of SIMULATED time: the planet turns, the clouds drift, the seasons and
//                 the surface follow the temperature on it, so all of that stands still in a
//                 pause and keeps up when the simulation runs fast
//   yaw, tilt     how the space it is drawn in is turned against the simulation's frame
//                 (Scene.qml: rotY and viewTilt, degrees), so that the ground stays fixed to
//                 the planet and does not slide when the orbit view's camera circles
// The four versions of the planet (habitable, burning, frozen, civilization) each have a
// marked block below and in world.js / world.frag: see world/CONTRACT.md.
import QtQuick
import QtQuick3D
import QtQuick3D.Helpers
import "world.js" as World
import "hud.js" as Hud

Node {
    id: world

    property real radius: 0.01                      // as drawn, in the parent's units
    // the suns: three {x, y, z} in the same coordinates as this node's position (vector3d or
    // plain objects; Scene.qml's `bodies` fits as it is, the fourth entry is ignored)
    property var suns: []
    property int frame: 0                           // bump it when the suns (or this node) were moved without `suns` being assigned anew
    // the colour of each sun's light on the ground: between the scene's star colours and white
    property var sunTints: [Qt.vector3d(1.0, 0.96, 0.90), Qt.vector3d(1.0, 0.80, 0.62), Qt.vector3d(1.0, 0.60, 0.40)]
    property var sunRadii: [0.048, 0.037, 0.026]    // drawn radii: a nearer, larger sun has a softer day/night line
    property var hudConfig: Hud.defaultConfig()
    property real temperature: -20
    property bool hydrated: true
    property bool hudHydrated: true                 // what the HUD's state line itself shows (World.lore().hudHydrated)
    property bool civilized: false
    property int civCount: 1
    property real civAge: 0
    property string civCause: ""
    property real civLastAge: 0
    property real time: 0
    property real yaw: 0
    property real tilt: 0
    property real dayLength: 60                     // seconds of `time` for one turn of the planet
    property real axisLean: 23                      // degrees its axis leans from the simulation's +y (towards +x); fixed in space
    property real seed: 4.2                         // another number, another geography
    property real airDepth: 0.5                     // 0 = no air at all, 1 = the full rim (never a thick halo)
    property real rimGain: 1.6                      // how bright the horizon band is
    property real airGlow: 1                        // the airglow line on the night limb (0: whoever draws the air draws it, SatelliteAir.qml)
    property real rimHeight: 0.010                  // its scale height above the ground, planet radii
    property real reliefDepth: 0.02                 // the terrain's relief: planet radii per unit of height (world.frag, WGeo.nb)
    // how well the night side can be made out (1 = cloud and ice clearly; 0 = black)
    property real nightGlow: 0.5
    // the seasons (world.js, "the seasons"): > 0 northern summer, < 0 southern; the south has -season.
    // It follows the suns on `time` with this lag. seasonHold: it stays as set (tests, sheets).
    property real seasonSeconds: 3
    property bool seasonHold: false
    property real season: 0
    readonly property var axis: World.axisOf(axisLean)
    property var seasonState: ({ season: 0, fresh: true })
    function seasonFollow(dt) {
        if (seasonHold) return;
        const dirs = [0, 1, 2].map(i => World.toSim(lit.dir[i], yaw, tilt));
        World.seasonStep(seasonState, World.seasonInstant(dirs, lit.fluxes, axis), dt, seasonSeconds);
        season = seasonState.season;
    }

    // ── the climate: what the surface is like now (world.js says what each weight means) ──
    // It follows the temperature on `time`. climate holds every weight (world.js PACE keys);
    // climateRev bumps whenever they changed, for bindings that read them.
    property var climate: World.newClimate()
    property int climateRev: 0
    property real lastTime: 0
    function follow() {
        let dt = time - lastTime;
        lastTime = time;
        if (Math.abs(dt) > 60) dt = -1;             // a jump in time: be there at once
        seasonFollow(dt);
        const ctx = World.context(hudConfig, {
            hydrated: hydrated, hudHydrated: hudHydrated, civilized: civilized, civCount: civCount, civAge: civAge, civCause: civCause,
            civLastAge: civLastAge, season: season, flux: lit.flux
        });
        World.advance(climate, temperature, ctx, dt);
        climateRev++;
    }
    onTimeChanged: follow()
    // a new system (the simulation restarted): the surface and the seasons are at once what the scene says
    function reset() { climate.fresh = true; seasonState.fresh = true; follow(); }
    Component.onCompleted: { lastTime = time; follow(); }
    function weight(key) { return climateRev >= 0 ? climate[key] : 0; }
    // the shared composites (read-only for others)
    readonly property real sea: weight("sea")
    readonly property real cloud: weight("cloud")
    readonly property var sunlight: lit            // world.js light(): per sun direction, strength, width and flux; .flux, .exposure

    // ==== HABITABLE begin ====
    readonly property real life: weight("life")
    readonly property real capMelt: weight("capMelt")
    readonly property real habTemp: weight("habTemp")
    // ==== HABITABLE end ====
    // ==== BURNING begin ====
    readonly property real burnt: weight("burnt")
    readonly property real lava: weight("lava")
    readonly property real burnHot: weight("burnHot")
    readonly property real burnSteam: weight("burnSteam")
    readonly property real burnScar: weight("burnScar") || 0         // memories (world.js burningStep): set from the first follow() on
    readonly property real burnFlow: weight("burnFlow") || 0
    // ==== BURNING end ====
    // ==== FROZEN begin ====
    readonly property real frost: weight("frost")
    readonly property real frozenDeep: weight("frozenDeep")
    readonly property real frozenMelt: weight("frozenMelt")
    // how the ice looks at night: 0 = black, 0.2 = near black (default: as a photo from orbit), 1 = a faint glow in
    // the starlight, 2 or more = moonlit
    property real frozenNight: 0.2
    // far, weak suns on a frozen world: their light on the ice made colder, blue-white instead of the orange suns'
    // beige (an artistic choice, not physics): 0 = as the suns are (default; the shared farWash already softens
    // them), 0.6 = a little bluer, 1.3 = clearly cold
    property real frozenColdLight: 0
    // ==== FROZEN end ====
    // ==== CIVILIZATION begin ====
    readonly property real lights: weight("lights")
    readonly property real civCold: weight("civCold")
    readonly property real civGrow: weight("civGrow")              // world.js: the memories behind the lights
    readonly property real civRelit: weight("civRelit")
    readonly property int civShown: weight("civShown")
    readonly property int civMode: weight("civMode")
    readonly property int civStar: weight("civStar")
    readonly property bool civOn: weight("civOn") > 0
    readonly property real civBoom: weight("civBoom")              // the death's flare: seconds since the death, -1 none
    readonly property int civBoomMode: weight("civBoomMode")
    readonly property int civBoomStar: weight("civBoomStar")
    // the wave's order by how it ended: weights of bands across a star, latitude, cluster by cluster, region by region
    function civOrderOf(mode) {
        return [Qt.vector4d(0, 0, 0.3, 0.7), Qt.vector4d(0.8, 0, 0.2, 0), Qt.vector4d(0, 0.8, 0.2, 0),
                Qt.vector4d(0.85, 0, 0.15, 0), Qt.vector4d(0, 0, 1, 0)][Math.max(0, Math.min(4, mode))];
    }
    // the star it came from: that star, or the brightest
    function civDirOf(star) {
        const L = lit;
        let i = star;
        if (i < 0 || i > 2) i = L.gain[0] >= L.gain[1] && L.gain[0] >= L.gain[2] ? 0 : (L.gain[1] >= L.gain[2] ? 1 : 2);
        return sunDir(i);
    }
    // ==== CIVILIZATION end ====

    readonly property var lit: World.light(world.scenePosition, world.suns, world.hudConfig, world.sunRadii, world.frame)
    // the suns' brightness-weighted direction, in the space the planet is drawn in (the material takes it in the
    // planet's own frame, lMainS; it is not a uniform itself)
    readonly property vector3d lMain: {
        const L = world.lit; let x = 0, y = 0, z = 0;
        for (let i = 0; i < 3; i++) { const w = L.gain[i] * (0.3 * world.sunTints[i].x + 0.6 * world.sunTints[i].y + 0.1 * world.sunTints[i].z); x += L.dir[i].x * w; y += L.dir[i].y * w; z += L.dir[i].z * w; }
        const l = Math.sqrt(x * x + y * y + z * z);
        return l > 1e-9 ? Qt.vector3d(x / l, y / l, z / l) : Qt.vector3d(0, 1, 0);
    }
    function sunDir(i) { const d = lit.dir[i]; return Qt.vector3d(d.x, d.y, d.z); }
    function sunGain(i) { return sunTints[i].times(lit.gain[i]); }
    readonly property matrix4x4 surface: {
        const m = World.surfaceFrame(yaw * Math.PI / 180, tilt * Math.PI / 180, axisLean * Math.PI / 180, 2 * Math.PI * time / Math.max(1, dayLength));
        return Qt.matrix4x4(m[0][0], m[0][1], m[0][2], 0, m[1][0], m[1][1], m[1][2], 0, m[2][0], m[2][1], m[2][2], 0, 0, 0, 0, 1);
    }

    Texture {
        id: noise
        minFilter: Texture.Linear; magFilter: Texture.Linear; mipFilter: Texture.None
        tilingModeHorizontal: Texture.Repeat; tilingModeVertical: Texture.Repeat
        generateMipmaps: false
        textureData: ProceduralTextureData {
            id: noiseData
            width: 128; height: 128; format: TextureData.RGBA8
            Component.onCompleted: noiseData.textureData = World.noiseBytes(128, 20240613)
        }
    }

    Model {
        id: globe
        readonly property real proxy: 1.1           // the stand-in sphere, in planet radii: room for the rim of air
        source: "#Sphere"
        scale: Qt.vector3d(1, 1, 1).times(world.radius * proxy / 50)
        castsShadows: false; receivesShadows: false
        materials: CustomMaterial {
            shadingMode: CustomMaterial.Unshaded
            vertexShader: "world.vert"
            fragmentShader: "world.frag"
            sourceBlend: CustomMaterial.One
            destinationBlend: CustomMaterial.OneMinusSrcAlpha
            depthDrawMode: Material.NeverDepthDraw
            cullMode: Material.FrontFaceCulling     // the far side of the stand-in: still there with the camera inside it
            property real proxy: globe.proxy
            property TextureInput noiseTex: TextureInput { texture: noise }
            property matrix4x4 surf: world.surface
            property vector3d seed: Qt.vector3d(world.seed, world.seed * 1.7 + 1.3, world.seed * 0.6 - 2.1)
            // the suns: direction, colour times strength, and (sine of half their width)^2 for the day/night line
            property vector3d l0: world.sunDir(0)
            property vector3d l1: world.sunDir(1)
            property vector3d l2: world.sunDir(2)
            property vector3d k0: world.sunGain(0)
            property vector3d k1: world.sunGain(1)
            property vector3d k2: world.sunGain(2)
            property vector3d soft: {
                const w = world.lit.width, f = i => { const e = 0.5 * w[i] + 0.035; return e * e; };
                return Qt.vector3d(f(0), f(1), f(2));
            }
            property vector3d sky: Qt.vector3d(0.10, 0.13, 0.20).times(world.nightGlow)     // starlight: the night side is never black
            // far, weak suns: how much their light's colour is washed towards white on the planet (not on the rim): none
            // from the HUD's 0.8 solar constants up (the usual distance), 0.6 from 0.2 down (three flying stars)
            property real farWash: 0.6 * (1 - World.ramp(0.2, 0.8, world.lit.flux))
            // the shared composites
            property real level: 0.18 + 0.32 * world.sea                    // sea level on the height scale 0..1
            property real cloudAt: 0.80 - 0.50 * world.cloud                // the noise value cloud starts at
            // ==== HABITABLE begin ====
            property real life: world.life
            // sine of the latitude the polar caps reach down to (above 1.4: none): 0.86 at the middle of the stable range (where
            // FROZEN's sheets start), rising fast above it (about 0.97 at 15 C: near the poles only), 1.54 at stableHigh + 10
            property real capLine: 0.86 + 0.68 * Math.pow(world.capMelt, 0.8)
            property real drift: world.time * 0.011                         // how far the clouds have drifted
            // how warm the climate is: 0 at the middle of the stable range, 1 where the seas start to boil (world.js)
            property real habTemp: World.habitableWarmth(world.habTemp, world.hudConfig)
            // the land's colours by warmth (across) and wetness (up): habitable-biomes.png, made by habitable-biomes.py
            property TextureInput habBiomes: TextureInput {
                texture: Texture {
                    source: "habitable-biomes.png"
                    minFilter: Texture.Linear; magFilter: Texture.Linear; mipFilter: Texture.None; generateMipmaps: false
                    tilingModeHorizontal: Texture.ClampToEdge; tilingModeVertical: Texture.ClampToEdge
                }
            }
            // the water over the shelves: turquoise, greener in the heat
            property vector3d habShallow: {
                const t = World.ramp(0.4, 0.9, habTemp);
                return Qt.vector3d(0.05 + 0.03 * t, 0.20 - 0.02 * t, 0.23 - 0.11 * t);
            }
            // the weather's turn about the axis against the ground (cos, sin): once in about 17 minutes of the world's time
            property vector2d habSpin: {
                const a = (world.time * 0.006) % (2 * Math.PI);
                return Qt.vector2d(Math.cos(a), Math.sin(a));
            }
            // how ordered the weather is (1: belts and fronts; in the heat it breaks up into a finer haze), and the
            // cloud octaves' weights for it (coarse, middle, fine; and the offset that keeps the mean at 0.5)
            property real habWx: 1 - World.ramp(0.55, 1.0, habTemp)
            property real habEdge: 0.14 + 0.22 * (1 - habWx)                // how soft the clouds' edges are: a haze in the heat
            // what is left of the weather's order in the deep cold (world.js habitableCold: 1 down to the flying-star cold,
            // 0 at the cold that ends a civilization): the storms and the finest cloud octave go with it
            readonly property real habColdOrder: World.habitableCold(world.habTemp, world.hudConfig)
            // how strong the storms are: as ordered as the weather, and gone in the deep cold (the frozen world's thin sky)
            property real habStorms: habWx * habColdOrder
            property vector4d habCloud: {
                const a = 0.46 * habWx, b = 0.42 - 0.10 * habWx, c = (0.47 - 0.25 * habWx) * habColdOrder;
                return Qt.vector4d(a, b, c, 0.5 - 0.5 * (a + b));
            }
            // ==== HABITABLE end ====
            // ==== BURNING begin ====
            // (world.burnt and world.lava reach the shader only through burnScar, burnFlow and burnMolten below)
            property real burnHot: world.burnHot
            property real burnSteam: world.burnSteam
            property real burnScar: world.burnScar
            property real burnFlow: world.burnFlow
            property real burnDry: 1 - world.sea                            // how much of the sea is gone
            // the dark fissures and the fine crack network: they follow the scorch as it is now (burnt), not its memory,
            // so after a pass they go first, within about a second, while the scorch itself fades over several
            property real burnVein: Math.min(1, Math.max(0, (world.burnt - 0.45) * 2.5))
            // the molten stage's numbers for this frame, worked out here once rather than on every pixel (world.frag):
            // x, y: the glow's strength and heat scale (1 while it flows, even faintly; dimmer and redder as lava falls
            // below its extent burnFlow, which lets go slower); z, w and burnMolten2.x: the heat of the rifts, cracks and finer
            // cracks at this extent; burnMolten2.y, z: the level the pools rise to and their fade-in; w: the halo's
            property vector4d burnMolten: {
                const e = Math.max(world.burnFlow, 1e-3), c = x => Math.min(1, Math.max(0, x));
                const hot = c(world.lava / e);
                return Qt.vector4d(hot * hot, 0.5 + 0.5 * hot, (0.45 + 0.55 * e) * c(e * 40), 0.72 * c(e * 3.7 - 0.3));
            }
            property vector4d burnMolten2: {
                const e = world.burnFlow, c = x => Math.min(1, Math.max(0, x));
                return Qt.vector4d(0.58 * c(e * 2.86 - 0.57), 0.22 + 0.29 * c(e * 1.33 - 0.33), c(e * 4 - 0.8), e * e);
            }
            // ==== BURNING end ====
            // ==== FROZEN begin ====
            property real frost: world.frost                                // 0 = no more ice than the caps (world.js)
            // sine of the latitude the ice reaches down to: the caps' 0.86 with the first frost, all of it (-0.5)
            // frozen over; with no frost at all well back of the poles (the caps are then HABITABLE's alone)
            property real sheetLine: 0.86 - 1.36 * world.frost + 1.2 * (1 - World.ramp(0, 0.02, world.frost))
            property real frozenDeep: world.frozenDeep
            property real frozenMelt: world.frozenMelt                      // the thaw just after a warming (world.js)
            property real frozenSummer: 1 - World.ramp(0.02, 0.04, world.frost)     // a mild cold's summer thaws too (ponds): gone by the HUD's dry limit
            // snow on the flats beyond the sheets: none while the HUD says Rehydration, all of it a little past its dry
            // limit (frost is 0.04 at the limit, world.js)
            property real frozenSnow: World.ramp(0.04, 0.09, world.frost)
            property real frozenNight: world.frozenNight
            // the cold light's strength here: the chosen strength, on a frozen world (frost), under weak suns (the HUD's
            // flux in solar constants: none from 0.8 up, the usual distance; all of it from 0.2 down, three flying stars)
            property real frozenColdLight: world.frozenColdLight * world.frost * (1 - World.ramp(0.2, 0.8, world.lit.flux))
            property real frozenPackTone: 0.62 - 0.1 * world.frozenDeep     // the thick pack's tone: harder, greyer in the deep freeze
            // ==== FROZEN end ====
            // ==== CIVILIZATION begin ====
            property real lights: world.lights
            property vector2d civSpread: Qt.vector2d(world.civGrow, world.civRelit)
            // each civilization its own pattern: which octaves of the settlement field are turned upside down, and its regions
            property vector4d civSeed: {
                const n = world.civShown, b = (n * 5 + 3) % 8;
                return Qt.vector4d(b & 1, (b >> 1) & 1, (b >> 2) & 1, ((n * 0.618034) % 1) * 0.3 - 0.15);
            }
            // the wave's order by how the lights went out (world.js civilizationStep), and the death's flare front's
            property vector4d civOrder: world.civOrderOf(world.civMode)
            property vector3d civDir: world.civDirOf(world.civStar)
            property real civBoom: world.civBoom
            property vector4d civBoomOrder: world.civOrderOf(world.civBoomMode)
            property vector3d civBoomDir: world.civDirOf(world.civBoomStar)
            property vector3d civBoomTint: world.civBoomMode === 2 ? Qt.vector3d(0.42, 0.62, 1.0) : Qt.vector3d(0.55, 0.95, 1.0)
            property real civRate: 1 / (World.CIVILIZATION_PACE.lights[1] * Math.LN2)
            property real civCold: world.civCold
            // ==== CIVILIZATION end ====
            // the air: the horizon band in the HUD's blue (#97c3ff), the same in every era (shared)
            property real air: world.airDepth
            property vector3d rimCol: Qt.vector3d(0x97 / 255, 0xc3 / 255, 1.0)
            property real rimGain: world.rimGain
            property real airGlow: world.airGlow
            property real rimHeight: world.rimHeight
            property real reliefDepth: world.reliefDepth
            // the suns' brightness-weighted direction, for the relief's shading: in the planet's own turning frame
            property vector3d lMainS: world.surface.times(world.lMain)
            // shared inputs every version may read
            property real season: world.season                              // > 0 northern summer (WGeo.season per point)
            property real worldTime: world.time                             // the world's (simulated) seconds
        }
    }
}
