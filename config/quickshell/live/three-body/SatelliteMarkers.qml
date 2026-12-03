pragma ComponentBehavior: Bound
// The satellite view's sun markers, for one screen: each sun's letter (α β γ, as in the orbit
// view) and its distance from the planet in AU, on corner brackets around the sun where it is in
// the picture, or on a small arrow at the edge of the frame pointing to it when it is not.
// Positions come from the satellite camera's own projection (SatelliteRig.project) with this
// screen's aspect, so they sit where the scene draws the suns.
//
// THE LABELS ARE LAID OUT TOGETHER (layout()): a sun behind the planet has no marker (the limb
// hides it, fading as it covers the sun); every other label goes to the first free place among a
// few around its sun (right of the brackets, left, below, above) or along the edge next to its
// arrow, clear of the HUD's text groups (satellite.js hudZones) and of the labels placed before it;
// edge labels that would print over each other are stacked. Brackets over HUD text are drawn
// fainter. A label is faded only when no place is free.
//
// TRACKING (SatelliteRig.track): the tracked sun's brackets are longer and brighter, with "TRACKING"
// under its label; behind the planet it keeps a fainter marker where it is, so it can be seen (and
// clicked) all along. sunAt(x, y): the sun whose disc, brackets, label or edge arrow is at (x, y) (px
// in this item), -1 for none: what a click on this screen means (the lock: toggle tracking that sun);
// sunAt(x, y, true): only a sun drawn in the picture (disc, brackets, label; no edge arrow).
//
// THE LABELS' NUMBER: the distance in AU, or, while the HUD's distance rows show LIGHT (the light log's
// lightRows, LightLog.qml, toggled by the graph under the rows), each sun's share of the light on the
// planet in % (the same log and rounding as the rows: they always agree).
import QtQuick
import "satellite.js" as Sat

Item {
    id: marks
    property var rig: null                          // SatelliteRig
    property var bodies: rig ? rig.bodies : []      // what the rig was given: four {x, y, z} (read again after every tick of the rig)
    property var radii: [0.048, 0.037, 0.026, 0.01] // drawn radii
    property string assets
    property real fade: 1                           // overall opacity (the HUD's intro fade)
    // the quiet HUD (HudMode.qml): the labels go with the rest of the HUD, the brackets and edge arrows stay, faint.
    // A faded label is not a click target (sunAt); the faint brackets and arrows still are
    property real labelLevel: 1
    property real bracketLevel: 1
    property real inset: 0.92                       // edge arrows sit this far out from the centre (1 = on the screen edge)
    property var light: null                        // the light log (LightLog.qml), or null: the labels read AU
    readonly property bool lightView: light !== null && light.lightRows === true
    readonly property real aspect: width / Math.max(1, height)
    // the HUD's text groups to keep clear of: Hud.qml's textZones when the owner binds them (by default a copy)
    property var zones: Sat.hudZones(aspect)
    readonly property var names: ["α", "β", "γ"]
    readonly property var tints: ["#fff0d8", "#ffc39a", "#ff8a5c"]
    readonly property color theme: "#97c3ff"
    readonly property real k: height / 1600         // sizes are for a 1600 px high screen, like the HUD's
    readonly property var pose: rig ? rig.pose : null

    // what sun i's marker shows: { inside, show, behindLimb, overHud, moved } (tests)
    function report(i) {
        const m = layout[i];
        return m ? { inside: m.inside, show: m.show * m.labelShow, behindLimb: m.limb, overHud: 1 - m.labelShow, moved: m.place } : null;
    }

    // the sun under (x, y), px in this item: its disc or brackets, its label, its edge arrow; -1: none
    function sunAt(x, y, drawnOnly) {
        let best = -1, bestD = 1e9;
        for (let i = 0; i < 3; i++) {
            const m = layout[i];
            if (!m || m.show * fade < 0.3 || (drawnOnly === true && !m.inside)) continue;
            let d = 1e9;
            if (m.inside) {
                // (capped: a sun on a close pass fills the frame, and a click out on its disc is the panel's)
                const r = Math.min(Math.max(m.half, 30 * k) + 12 * k, 0.12 * height);
                const dc = Math.hypot(x - m.cx, y - m.cy);
                if (dc <= r) d = dc;
            } else {
                const da = Math.hypot(x - m.ax, y - m.ay);
                if (da <= 36 * k) d = da;
            }
            const pad = 8 * k;
            if (d > 1e8 && m.labelShow * labelLevel >= 0.3 && x >= m.lx - pad && x <= m.lx + m.w + pad && y >= m.ly - pad && y <= m.ly + m.h + pad)
                d = Math.hypot(x - (m.lx + m.w / 2), y - (m.ly + m.h / 2));
            if (d < bestD) { bestD = d; best = i; }
        }
        return best;
    }

    // ── the layout: every marker's place, in px ─────────────────────────
    function labelSize(text, edge) {             // estimated: Iosevka letter, then the Rajdhani distance
        const lk = (edge ? 24 : 28) * k, dk = (edge ? 21 : 24) * k;
        return { w: 0.62 * lk + (edge ? 8 : 9) * k + text.length * (0.52 * dk + 1.5 * k), h: 1.2 * lk };
    }
    function zoneRects() {
        const W = width, H = height;
        return zones.map(z => ({ x0: W / 2 + z[0] * H, x1: W / 2 + z[1] * H, y0: z[2] * H, y1: z[3] * H }));
    }
    function overlap(a, b) {                     // the area two rects share, px^2
        const w = Math.min(a.x1, b.x1) - Math.max(a.x0, b.x0), h = Math.min(a.y1, b.y1) - Math.max(a.y0, b.y0);
        return w > 0 && h > 0 ? w * h : 0;
    }
    function cost(r, taken, zr) {                // how bad a label rect is: over text, over another label, off screen
        let c = 0;
        for (const z of zr) c += overlap(r, z) * 4;
        for (const t of taken) c += overlap(r, t) * 6;
        const off = Math.max(0, -r.x0) + Math.max(0, r.x1 - width) + Math.max(0, -r.y0) + Math.max(0, r.y1 - height);
        return c + off * (r.y1 - r.y0) * 8;
    }
    // sun i's share of the light now, as the rows write it (Hud.qml rowAu)
    function _pct(i) {
        const v = light.share(i);
        return Math.round((isFinite(v) ? Math.min(1, Math.max(0, v)) : 0) * 100) + " %";
    }
    readonly property var layout: {
        const out = [null, null, null];
        if (!pose || !bodies || bodies.length < 4 || width < 1) return out;
        const W = width, H = height, zr = zoneRects(), taken = [], P = bodies[3], lv = lightView;
        // in-picture markers first (their labels have the fewest places), then the edge arrows
        const order = [0, 1, 2].map(i => ({ i: i, p: rig.project(bodies[i], aspect, inset) }))
                               .sort((a, b) => (a.p && !a.p.out ? 0 : 1) - (b.p && !b.p.out ? 0 : 1));
        for (const o of order) {
            const i = o.i, p = o.p, b = bodies[i];
            if (!p) continue;
            const dist = Math.hypot(b.x - P.x, b.y - P.y, b.z - P.z);
            const text = lv ? _pct(i) : (dist * 6.68).toFixed(dist < 0.15 ? 2 : 1) + " AU";
            const limb = rig.hidden(i, radii[i]);
            const inside = !p.out;
            const tracked = rig.tracking === i;
            const m = { inside: inside, text: text, limb: limb, show: tracked ? Math.max(1 - limb, 0.55) : 1 - limb, labelShow: 1, place: 0, cx: 0, cy: 0, half: 0, framed: false, tracked: tracked, w: 0, h: 0,
                        bracketShow: 1, lx: 0, ly: 0, ax: 0, ay: 0, ang: p.ang };
            const sz = labelSize(text, !inside);
            if (tracked) sz.h += 20 * k;                                      // room for "TRACKING" under it
            m.w = sz.w; m.h = sz.h;
            let cands;
            if (inside) {
                m.cx = p.x * W; m.cy = p.y * H;
                const disc = p.behind ? 0 : radii[i] * p.scale * H;
                m.half = Math.max(24 * k, disc + 10 * k);
                m.framed = m.half < 0.42 * H;
                const h = m.framed ? m.half : 0, g = 7 * k;
                const top = m.framed ? m.cy - h - sz.h / 2 : m.cy - sz.h / 2;
                cands = [[m.cx + (m.framed ? h + g : 14 * k), top],             // right of the brackets (the usual place)
                         [m.cx - h - g - sz.w, top],                            // left
                         [m.cx - sz.w / 2, m.cy + h + g],                       // below
                         [m.cx - sz.w / 2, m.cy - h - g - sz.h]];               // above
                // and, for a sun behind HUD text, just outside that text group, beside the sun
                for (const z of zr) {
                    if (m.cx + m.half < z.x0 || m.cx - m.half > z.x1 || m.cy + m.half < z.y0 || m.cy - m.half > z.y1) continue;
                    cands.push([m.cx - sz.w / 2, z.y1 + g], [m.cx - sz.w / 2, z.y0 - g - sz.h], [z.x0 - g - sz.w, m.cy - sz.h / 2], [z.x1 + g, m.cy - sz.h / 2]);
                }
                const br = { x0: m.cx - m.half, x1: m.cx + m.half, y0: m.cy - m.half, y1: m.cy + m.half };
                let over = 0;
                for (const z of zr) over = Math.max(over, overlap(br, z) / Math.max(1, (br.x1 - br.x0) * (br.y1 - br.y0)));
                m.bracketShow = 1 - 0.6 * Math.min(1, over * 2);
            } else {
                m.ax = p.ex * W; m.ay = p.ey * H;
                const ux = Math.cos(p.ang), uy = -Math.sin(p.ang);
                const x = m.ax - ux * 30 * k - (ux > 0.3 ? sz.w : (ux < -0.3 ? 0 : sz.w / 2));
                const y = m.ay - uy * 30 * k - (uy > 0.3 ? sz.h : (uy < -0.3 ? 0 : sz.h / 2));
                // stacked along the edge, nearest first
                const along = Math.abs(ux) >= Math.abs(uy) ? [0, 1] : [1, 0];
                const step = along[0] === 0 ? sz.h + 4 * k : sz.w + 10 * k;
                cands = [[x, y]];
                for (let s = 1; s <= 3; s++) for (const sg of [1, -1]) cands.push(along[0] === 0 ? [x, y + sg * s * step] : [x + sg * s * step, y]);
            }
            let best = 0, bestC = 1e30;
            for (let c = 0; c < cands.length; c++) {
                const r = { x0: cands[c][0], y0: cands[c][1], x1: cands[c][0] + sz.w, y1: cands[c][1] + sz.h };
                const near = m.inside ? Math.hypot(r.x0 + sz.w / 2 - m.cx, r.y0 + sz.h / 2 - m.cy) : 0;
                // (and not over its own sun: a big one on a close pass)
                const own = m.inside ? overlap(r, { x0: m.cx - m.half, x1: m.cx + m.half, y0: m.cy - m.half, y1: m.cy + m.half }) * 6 : 0;
                const v = cost(r, taken, zr) + own + c * 0.5 + near * 4;        // ties go to the usual place, then the nearest
                if (v < bestC) { bestC = v; best = c; }
            }
            m.lx = cands[best][0]; m.ly = cands[best][1]; m.place = best;
            const r = { x0: m.lx, y0: m.ly, x1: m.lx + sz.w, y1: m.ly + sz.h };
            let zo = 0;
            for (const z of zr) zo += overlap(r, z);
            m.labelShow = 1 - Math.min(1, zo / Math.max(1, sz.w * sz.h) * 2);      // faded only when no free place was found
            if (m.show > 0.01) taken.push(r);
            out[i] = m;
        }
        return out;
    }

    FontLoader { id: rajdhani; source: marks.assets + "/fonts/Rajdhani-Medium.otf" }

    Repeater {
        id: tags
        model: 3
        Item {
            id: tag
            required property int index
            readonly property var m: marks.layout[index]
            visible: m !== null && marks.fade * m.show > 0.01
            opacity: m ? marks.fade * m.show : 0

            // in the picture: brackets
            Item {
                visible: tag.m !== null && tag.m.inside && tag.m.framed
                x: tag.m ? tag.m.cx : 0
                y: tag.m ? tag.m.cy : 0
                opacity: (tag.m ? tag.m.bracketShow : 1) * marks.bracketLevel
                Repeater {
                    model: 4                       // corners: bit 0 = right, bit 1 = bottom
                    Item {
                        id: corner
                        required property int index
                        readonly property int sx: index & 1 ? 1 : -1
                        readonly property int sy: index & 2 ? 1 : -1
                        readonly property bool tr: tag.m !== null && tag.m.tracked
                        readonly property real arm: (tr ? 16 : 9) * marks.k
                        readonly property real th: Math.max(1, (tr ? 2 : 1) * marks.k)
                        readonly property real lit: tr ? 0.95 : 0.55
                        x: sx * (tag.m ? tag.m.half + (tr ? 4 * marks.k : 0) : 0); y: sy * (tag.m ? tag.m.half + (tr ? 4 * marks.k : 0) : 0)
                        Rectangle { x: corner.sx > 0 ? -width : 0; y: -height / 2; width: corner.arm; height: corner.th; color: marks.theme; opacity: corner.lit }
                        Rectangle { x: -width / 2; y: corner.sy > 0 ? -height : 0; width: corner.th; height: corner.arm; color: marks.theme; opacity: corner.lit }
                    }
                }
            }
            // out of the picture: an arrow at the edge, pointing at it
            Item {
                visible: tag.m !== null && !tag.m.inside
                x: tag.m ? tag.m.ax : 0
                y: tag.m ? tag.m.ay : 0
                rotation: tag.m ? -tag.m.ang * 180 / Math.PI : 0
                opacity: marks.bracketLevel
                Rectangle { x: -width; y: -height / 2; width: (tag.m && tag.m.tracked ? 22 : 15) * marks.k; height: Math.max(1.5, 2 * marks.k); rotation: 32; transformOrigin: Item.Right; color: tag.m && tag.m.tracked ? marks.theme : marks.tints[tag.index]; opacity: 0.85; antialiasing: true }
                Rectangle { x: -width; y: -height / 2; width: (tag.m && tag.m.tracked ? 22 : 15) * marks.k; height: Math.max(1.5, 2 * marks.k); rotation: -32; transformOrigin: Item.Right; color: tag.m && tag.m.tracked ? marks.theme : marks.tints[tag.index]; opacity: 0.85; antialiasing: true }
            }
            // the label, where layout() put it
            Row {
                x: tag.m ? tag.m.lx : 0
                y: tag.m ? tag.m.ly : 0
                opacity: (tag.m ? tag.m.labelShow : 1) * marks.labelLevel
                readonly property bool edge: tag.m !== null && !tag.m.inside
                spacing: (edge ? 8 : 9) * marks.k
                Text {
                    text: marks.names[tag.index]
                    color: marks.tints[tag.index]; opacity: parent.edge ? 0.8 : 0.85
                    font.family: "Iosevka NF"; font.weight: Font.Light; font.pixelSize: (parent.edge ? 24 : 28) * marks.k
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: tag.m ? tag.m.text : ""
                    color: marks.theme; opacity: parent.edge ? 0.55 : 0.7
                    font.family: rajdhani.name; font.pixelSize: (parent.edge ? 21 : 24) * marks.k; font.letterSpacing: 1.5 * marks.k
                }
            }
            // the tracked sun: "TRACKING" under its label (behind the planet: "TRACKING · BEHIND")
            Text {
                visible: tag.m !== null && tag.m.tracked
                x: tag.m ? tag.m.lx + 2 * marks.k : 0
                y: tag.m ? tag.m.ly + tag.m.h - 19 * marks.k : 0
                opacity: tag.m ? 0.8 * tag.m.labelShow * marks.labelLevel : 0
                text: tag.m && tag.m.limb > 0.5 ? "TRACKING · BEHIND" : "TRACKING"
                color: marks.theme
                font.family: rajdhani.name; font.pixelSize: 15 * marks.k; font.letterSpacing: 3 * marks.k
            }
        }
    }
}
