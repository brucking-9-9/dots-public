// One body's trail as the creator drew it: a soft dot per trail point, instanced.
import QtQuick
import QtQuick3D

Model {
    id: dots
    property string assets
    property real texel: 32         // sprite edge in px: point.size is the scale of a 32 px image
    property real gain: 1.0         // opacity multiplier

    // per-slot cache, so only what changed is written (a full trail only moves)
    property var entries: []
    property var sizes: new Float64Array(0)
    property var alphas: new Float64Array(0)
    property string hex: ""
    property int used: 0

    // trail: one record of Sim.getTrails() (mutated in place between calls)
    function refresh(trail) {
        const entries = dots.entries, sizes = dots.sizes, alphas = dots.alphas;
        const pts = trail ? trail.points : [], n = Math.min(pts.length, entries.length);
        const recolor = trail && trail.colorHex !== hex;
        if (recolor) hex = trail.colorHex;
        const c = Qt.color(hex || "#ffffff"), k = texel / 100;
        for (let j = 0; j < n; j++) {
            const p = pts[j], e = entries[j];
            e.position = Qt.vector3d(p.x, p.y, p.z);
            if (sizes[j] !== p.size) { sizes[j] = p.size; e.scale = Qt.vector3d(p.size * k, p.size * k, 1); }
            if (recolor || alphas[j] !== p.alpha) { alphas[j] = p.alpha; e.color = Qt.rgba(c.r, c.g, c.b, p.alpha); }
        }
        for (let j = n; j < used; j++) { sizes[j] = 0; entries[j].scale = Qt.vector3d(0, 0, 0); }
        used = n;
    }

    source: "#Rectangle"
    instancing: DotPool { id: pool }
    Component.onCompleted: {
        const e = [];
        for (let i = 0; i < pool.instances.length; i++) e.push(pool.instances[i]);
        sizes = new Float64Array(e.length);
        alphas = new Float64Array(e.length).fill(-1);
        entries = e;
    }

    materials: CustomMaterial {
        shadingMode: CustomMaterial.Unshaded
        vertexShader: "dot.vert"
        fragmentShader: "dot.frag"
        sourceBlend: CustomMaterial.One
        destinationBlend: CustomMaterial.OneMinusSrcAlpha
        depthDrawMode: Material.NeverDepthDraw
        cullMode: Material.NoCulling
        property real gain: dots.gain
        property TextureInput dotTex: TextureInput {
            texture: Texture { source: dots.assets + "/textures/trail_dot.png"; generateMipmaps: true; mipFilter: Texture.Linear }
        }
    }
}
