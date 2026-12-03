// The 2D HUD: every element of hudspec.js as a Text / Image / Rectangle, with
// text, opacity, colour, scale and angle coming from hud.js (root.hud[id]).
import QtQuick
import "hudspec.js" as Spec

Item {
    id: hud
    property string assets
    property var out: ({})         // hud.js stepPost() result, keyed by element id
    property int frame: 0          // bumps when `out` was refreshed (same object, new values)
    property var bodies: []        // Sim.getBodies(): world positions, camera at (0,0,6), horizontal FOV 50
    property var shared: ({})      // the simulation's shared object (planet-star distances d14/d24/d34)
    // spatial: the layout that goes with the tilted, moving camera. The log moves into
    // the left group, both side groups lean away in perspective, and the creator's flat
    // centre circle and arcs go (with the orbit grid on, it highlights rings instead).
    property bool spatial: false
    property real fov: 50          // the scene camera's horizontal field of view, degrees
    readonly property real tanHalf: Math.tan(fov / 2 * Math.PI / 180)
    property var radii: [0.03, 0.023, 0.016, 0.01]     // drawn radii of the bodies, world units
    // with the holographic orbit plane on, the marker of a body below it takes the plane's hue
    property bool underHue: false
    readonly property color holo: "#00ffc8"
    // the lock screen has its own login panel (LoginPanel.qml): the creator's mock-up, the
    // elements named login*, then stays hidden for good (two of them come back at every restart)
    property bool hideLogin: false
    // 0 hides the markers that follow the bodies (they are placed for the camera at rest:
    // Picture.qml takes them away the moment it leaves for the dive)
    property real markers: 1
    // The quiet HUD (HudMode.qml, through Picture.qml): restLevel for everything but the clock's time and the years
    // line, keepLevel for those two, bracketLevel for the brackets on the bodies (faint when quiet, not gone). The
    // black fade and what draws over it (overFrom on) are the scene's own, not the HUD's: never touched.
    property real restLevel: 1
    property real keepLevel: 1
    property real bracketLevel: 1
    readonly property var keepIds: [400, 345]                   // clock (the time), elapsedYears
    readonly property var overIds: Spec.elements.slice(Math.max(0, overFrom)).map(e => e.id)
    function levelOf(id) { return keepIds.indexOf(id) >= 0 ? keepLevel : (overIds.indexOf(id) >= 0 ? 1 : restLevel); }
    readonly property real panelAngle: 34      // degrees each side group is turned
    // In the spatial layout the side groups sit out at the screen's edges, clear of the
    // orbit plane: positions in screen heights from the centre (the edge is at +-edge).
    readonly property real edge: width / Math.max(1, height) / 2
    readonly property real leftDx: spatial ? -(edge - 0.18) : -0.4116       // the left group's axis
    readonly property real rowsDx: spatial ? edge - 0.30 : 0.3139           // where the distance rows start
    readonly property real rowsW: spatial ? 0.15 : 0.1976                   // their track length

    // stars are α β γ everywhere (labels on the bodies, distance rows); index 3 is the planet
    readonly property var names: ["α", "β", "γ", "planet"]
    readonly property var tints: ["#fff0d8", "#ffc39a", "#ff8a5c", "#9eccff"]
    readonly property color theme: "#97c3ff"
    // 0..1: follows the menu fade of the creator's α/β/γ labels (target alpha 0.4)
    readonly property real menuFade: { frame; const o = out[305]; return o && o.alpha !== undefined ? Math.min(1, o.alpha / 0.4) : 0; }
    // 0..1: the intro fade of the clock
    readonly property real introFade: { frame; const o = out[400]; return o && o.alpha !== undefined ? Math.min(1, o.alpha) : 0; }
    // the creator's bar tracks, fills and Greek labels are replaced by the rows below
    readonly property var replaced: [273, 278, 256, 266, 224, 242, 305, 303, 299].concat(spatial ? [2158, 2104, 223, 234] : [])   // + the audio wave's end ticks (no wave without audio)
    // left group: era, state, temperature label + value; the log lines join it when spatial
    readonly property var leftIds: [337, 323, 314, 220]
    readonly property var logIds: [1230, 1244, 1232, 1234, 1236, 1238, 1241]
    function inLeft(e) { return leftIds.indexOf(e.id) >= 0 || (spatial && logIds.indexOf(e.id) >= 0); }
    // a log line's place in the left group: under the temperature, smaller, cut to the group's width
    function place(e) {
        if (!spatial) return e;
        const i = logIds.indexOf(e.id);
        if (i >= 0) return Object.assign({}, e, { dx: leftDx, y: 0.838 + i * 0.0275, px: 25, maxW: 0.34 });
        return leftIds.indexOf(e.id) >= 0 ? Object.assign({}, e, { dx: e.dx + leftDx + 0.4116 }) : e;
    }
    // the black fade (449) and what follows it (loading, login) draw over everything else
    readonly property int overFrom: Spec.elements.findIndex(e => e.id === 449)

    readonly property real u: height            // one screen height
    readonly property real k: height / 1600     // font px in the spec are for a 1600 px high screen

    FontLoader { id: rajdhani; source: hud.assets + "/fonts/Rajdhani-Medium.otf" }
    FontLoader { id: fz; source: hud.assets + "/fonts/FZTieXHJW_Cu.ttf" }

    Component {
        id: elementC
        Item {
            id: el
            required property var modelData
            // hud.js mutates the same objects every frame, so each binding reads through
            // v(), which depends on hud.frame
            function v(key) { const o = hud.frame >= 0 ? hud.out[modelData.id] : null; return o ? o[key] : undefined; }
            readonly property real a: v("alpha") !== undefined ? v("alpha") : (modelData.alpha !== undefined ? modelData.alpha : 1)
            x: hud.width / 2 + modelData.dx * hud.u
            y: modelData.y * hud.u
            readonly property real level: hud.levelOf(modelData.id)
            readonly property Item body: shape.item     // what is drawn (the text), for clockAt()
            visible: modelData.on && a > 0.002 && level > 0.002 && v("visible") !== false && hud.replaced.indexOf(modelData.id) < 0
                     && !(hud.hideLogin && modelData.name.indexOf("login") === 0)
            opacity: Math.min(1, a * hud.liftOf(modelData.id, v("color"))) * level
            scale: typeof v("scale") === "number" ? v("scale") : 1
            rotation: v("angle") !== undefined ? -v("angle") : 0

            Loader {
                id: shape
                sourceComponent: el.modelData.kind === "text" ? textC : (el.modelData.full ? fullC : (el.modelData.tex ? imageC : rectC))
            }

            Component {
                id: textC
                Text {
                    readonly property var m: el.modelData
                    text: el.v("text") !== undefined ? el.v("text") : (m.text || "")
                    color: {
                        const c = el.v("color");    // hud.js colours are {x,y,z} in 0..1
                        const f = n => Math.min(1, Math.max(0, n));
                        return c && c.x !== undefined ? Qt.rgba(f(c.x), f(c.y), f(c.z), 1) : (c || m.color);
                    }
                    // the scene sets its body text in system Arial; Rajdhani (its own clock face)
                    // suits the instrument-panel look better, so everything uses it
                    font.family: m.font === "fz" ? fz.name : rajdhani.name
                    font.letterSpacing: m.font === "arial" ? px * 0.04 : 0
                    readonly property real px: Math.max(1, m.px * hud.k * (m.font === "arial" ? 1.12 : 1))
                    font.pixelSize: px
                    textFormat: Text.PlainText
                    width: m.maxW ? Math.min(implicitWidth, m.maxW * hud.u) : implicitWidth
                    elide: m.maxW ? Text.ElideRight : Text.ElideNone
                    transform: Scale { xScale: m.sx || 1; origin.x: m.ha === "center" ? width / 2 : (m.ha === "right" ? width : 0) }
                    x: m.ha === "center" ? -width / 2 : (m.ha === "right" ? -width : 0)
                    y: m.va === "bottom" ? -height : (m.va === "top" ? 0 : -height / 2)
                }
            }
            Component {
                id: rectC
                Rectangle {
                    readonly property var m: el.modelData
                    readonly property real sx: el.v("scaleX") !== undefined ? el.v("scaleX") : 1
                    color: m.color
                    width: m.w * hud.u * sx; height: Math.max(1, m.h * hud.u)
                    x: m.ha === "left" ? 0 : (m.ha === "right" ? -width : -width / 2)
                    y: -height / 2
                }
            }
            Component {
                id: imageC
                Image {
                    readonly property var m: el.modelData
                    source: hud.assets + "/textures/" + m.tex
                    width: m.w * hud.u; height: m.h * hud.u
                    smooth: true; mipmap: true
                    x: m.ha === "left" ? 0 : (m.ha === "right" ? -width : -width / 2)
                    y: -height / 2
                }
            }
            Component {
                id: fullC
                Rectangle { color: el.modelData.color; x: -hud.width; y: -hud.height; width: hud.width * 2; height: hud.height * 2 }
            }
        }
    }
    Repeater {
        id: lowRep
        model: Spec.elements.filter((e, i) => i < hud.overFrom && !hud.inLeft(e))
        delegate: elementC
    }
    // Is (x, y) (px in this item) on the clock (its time, weekday, date) or the years line, as they are drawn now:
    // the click that brings the buttons (Picture.qml). Not on what is faded out (quiet: only the time and the years).
    readonly property var clockIds: [400, 391, 387, 345]
    function clockAt(x, y) {
        const pad = 14 * k;
        for (let i = 0; i < lowRep.count; i++) {
            const it = lowRep.itemAt(i);
            if (!it || clockIds.indexOf(it.modelData.id) < 0 || !it.visible || it.opacity < 0.15 || !it.body) continue;
            const b = it.body, p = b.mapFromItem(hud, x, y);
            if (p.x >= -pad && p.x <= b.width + pad && p.y >= -pad && p.y <= b.height + pad) return true;
        }
        return false;
    }
    Item {
        anchors.fill: parent
        transform: Rotation {
            origin.x: hud.width / 2 + hud.leftDx * hud.u; origin.y: 0.75 * hud.u
            axis { x: 0; y: 1; z: 0 }
            angle: hud.spatial ? hud.panelAngle : 0
        }
        Repeater {
            model: Spec.elements.filter(e => hud.inLeft(e)).map(e => hud.place(e))
            delegate: elementC
        }
    }
    // The dimmest text lines, drawn brighter than the creator's alphas (hud.js, SimDriver's log alphas) so
    // they read against a starry sky: a factor on each element's opacity (capped at 1). The log keeps its
    // fade down the list, only lifted. Element ids: hudspec.js.
    readonly property var lift: ({ 400: 1.12,                        // clock (0.8)
                                   323: 1.6,                         // State (0.4): about the era line's brightness; see liftOf
                                   314: 1.7, 220: 1.7,               // Temperature label and value (0.5)
                                   387: 1.15,                        // the date (#97c3ff: keeps it clear of the band)
                                   1230: 2.6, 1244: 2.6, 1232: 2.6, 1234: 2.6, 1236: 2.6, 1238: 2.6, 1241: 2.6 })   // the log
    // The State line's colour follows the temperature (hud.js hydrationColor: bluish and darker when cold), so
    // its lift makes up for the colour's luminance: about the era line's brightness whatever the colour, up to
    // full opacity (when cold it then stays a little under, its colour being that dark).
    function liftOf(id, c) {
        const k = lift[id] || 1;
        if (id !== 323 || !c || c.x === undefined) return k;
        const l = 0.2126 * Math.pow(c.x, 2.2) + 0.7152 * Math.pow(c.y, 2.2) + 0.0722 * Math.pow(c.z, 2.2);
        return k * Math.pow(1 / Math.max(0.05, l), 1 / 2.2);
    }
    // Where the HUD's text sits, [x0, x1, y0, y1] (x in screen heights from the centre, y in screen heights
    // from the top), for whatever is drawn behind it and wants to keep it readable (Cosmos.qml darkens the
    // sky there). Unlike `zones` (the markers'), they cover the text as drawn: the temperature value runs
    // further right than the left group's axis, the log lines further down.
    readonly property var textZones: _withGraph(spatial
        ? [[-0.24, 0.24, 0.02, 0.20], [-edge, leftDx + 0.34, 0.58, 0.97], [rowsDx - 0.06, edge, 0.58, 0.79], [-0.17, 0.17, 0.925, 1.0]]
        : baseZones)
    // with the LIGHT graph (wherever there is a light log, the wallpaper too) the rows' zone (the third) reaches
    // down over it, as far as it is drawn under the side group's lean (graphBottom); else the zones are as they were
    function _withGraph(zs) {
        if (light === null || !(graphBottom > 0)) return zs;
        const out = zs.slice(), z = zs[2];
        out[2] = [z[0], z[1], z[2], Math.max(z[3], graphBottom + 0.012)];
        return out;
    }

    // The text zones as far as their text is drawn (the quiet HUD): each shrunk about its centre by its group's level
    // (the clock's and the years' by keepLevel, the side groups' by restLevel), gone at 0. For the dark patches the sky
    // lays behind the text (Picture.qml): a hidden HUD leaves no patches, a quiet one only the clock's and the years'.
    readonly property var drawnZones: _drawn(textZones, keepLevel, restLevel)
    function _drawn(zs, keep, rest) {
        const out = [];
        for (let i = 0; i < zs.length; i++) {
            const z = zs[i], l = (i === 0 || i === 3) ? keep : rest;
            if (l >= 0.999) { out.push(z); continue; }
            if (l < 0.01) { out.push([0, 0, -9, -9]); continue; }
            const cx = (z[0] + z[1]) / 2, cy = (z[2] + z[3]) / 2;
            out.push([cx + (z[0] - cx) * l, cx + (z[1] - cx) * l, cy + (z[2] - cy) * l, cy + (z[3] - cy) * l]);
        }
        return out;
    }

    // ── markers that follow the bodies ───────────────────────────────────
    // Corner brackets around each body with its letter (α β γ, P for the planet) and
    // [x,y,z] at the top-right corner, in the HUD blue. A marker fades out while
    // its body is close to another one or sits over other HUD text.
    // HUD text areas as [x0, x1, y0, y1], x in screen heights from the centre, y in screen heights
    readonly property var baseZones: spatial
        ? [[-0.22, 0.22, 0.0, 0.20], [-edge, leftDx + 0.2, 0.57, 0.97], [rowsDx - 0.06, edge, 0.57, 0.80], [-0.14, 0.14, 0.93, 1.0]]
        : [[-0.50, 0.50, 0.0, 0.40], [-0.66, -0.20, 0.57, 0.80], [0.26, 0.66, 0.57, 0.80], [-0.20, 0.20, 0.92, 1.0]]
    readonly property var zones: _withGraph(baseZones)
    // more of the same for the markers to keep off (Picture.qml: the time strip)
    property var extraZones: []
    readonly property var markerZones: extraZones && extraZones.length > 0 ? zones.concat(extraZones) : zones
    function screenX(b) { return width / 2 + b.x * (width / 2) / hud.tanHalf / Math.max(0.5, 6 - b.z); }
    function screenY(b) { return height / 2 - b.y * (width / 2) / hud.tanHalf / Math.max(0.5, 6 - b.z); }

    Repeater {
        model: 4
        Item {
            id: tag
            required property int index
            readonly property var b: hud.bodies.length > index ? hud.bodies[index] : null
            // true perspective: size = 1 at the centre of mass (6 units from the camera) and
            // in proportion to 1 / distance elsewhere, like the body itself
            readonly property real ds: b && b.d !== undefined ? Math.max(0.4, Math.min(3, 6 / Math.max(0.5, 6 - b.d))) : 1
            // bracket half-size: clear of the body's disc (px per world unit at the centre of mass)
            readonly property real disc: hud.radii[index] * (hud.width / 2) / hud.tanHalf / 6
            readonly property real half: Math.max((index < 3 ? 24 : 16) * hud.k, disc + 10 * hud.k) * ds
            readonly property real arm: (index < 3 ? 9 : 6) * hud.k * ds
            // under the plane: the HUD blue shifted a little towards the plane's hue
            readonly property color ink: hud.underHue && b && b.h < 0 ? Qt.tint(hud.theme, Qt.rgba(hud.holo.r, hud.holo.g, hud.holo.b, 0.45)) : hud.theme
            x: b ? hud.screenX(b) : 0
            y: b ? hud.screenY(b) : 0
            z: b && b.d !== undefined ? b.d : 0     // nearer bodies' markers on top
            // The label (letter and coordinates) goes on the right of the brackets, or on the left where the
            // right one would sit on HUD text and the left one would not
            function labelHits(left) {
                const l = (x - half - (left ? 170 * hud.k : 0) - hud.width / 2) / hud.u, r = (x + half + (left ? 0 : 170 * hud.k) - hud.width / 2) / hud.u;
                const top = (y - half - 16 * hud.k) / hud.u, bot = (y + half) / hud.u;
                for (const z of hud.markerZones) if (r > z[0] && l < z[1] && bot > z[2] && top < z[3]) return true;
                return false;
            }
            readonly property bool labelLeft: b !== null && labelHits(false) && !labelHits(true)
            // 1 = clear, 0 = crowded: a body nearer the camera within ~3 bracket widths, or the
            // marker (brackets + letter + coordinates) overlapping a HUD text area on both sides. Only
            // nearer bodies count, so where two bodies pass the one in front keeps its marker.
            readonly property real clear: {
                if (!b) return 0;
                let near = 1e9;
                for (let i = 0; i < hud.bodies.length; i++) {
                    if (i === index || hud.bodies[i].d < b.d) continue;
                    near = Math.min(near, Math.hypot(hud.screenX(hud.bodies[i]) - x, hud.screenY(hud.bodies[i]) - y));
                }
                const t = Math.min(1, Math.max(0, (near - 70 * hud.k) / (70 * hud.k)));
                if (labelHits(labelLeft)) return 0;
                return t * t * (3 - 2 * t);
            }
            visible: opacity > 0.01
            opacity: hud.introFade * shown * hud.markers
            property real shown: clear
            Behavior on shown { NumberAnimation { duration: 500; easing.type: Easing.InOutQuad } }

            Repeater {
                model: 4   // corners: bit 0 = right, bit 1 = bottom
                Item {
                    required property int index
                    readonly property int sx: index & 1 ? 1 : -1
                    readonly property int sy: index & 2 ? 1 : -1
                    x: sx * tag.half; y: sy * tag.half
                    Rectangle { x: sx > 0 ? -width : 0; y: -height / 2; width: tag.arm; height: Math.max(1, hud.k); color: tag.ink; opacity: 0.45 * hud.bracketLevel }
                    Rectangle { x: -width / 2; y: sy > 0 ? -height : 0; width: Math.max(1, hud.k); height: tag.arm; color: tag.ink; opacity: 0.45 * hud.bracketLevel }
                }
            }
            Text {
                id: letter
                x: tag.labelLeft ? -tag.half - 7 * hud.k - (width + 8 * hud.k + coords.width) : tag.half + 7 * hud.k
                y: -tag.half - height / 2
                text: tag.index < 3 ? hud.names[tag.index] : "P"
                color: tag.ink; opacity: 0.6 * hud.restLevel
                font.family: tag.index < 3 ? "Iosevka NF" : rajdhani.name
                font.weight: Font.Light
                font.pixelSize: (tag.index < 3 ? 28 : 20) * hud.k * tag.ds
            }
            Text {
                id: coords
                x: letter.x + letter.width + 8 * hud.k
                anchors.verticalCenter: letter.verticalCenter
                text: tag.b ? "[" + tag.b.sx.toFixed(2) + "," + tag.b.sy.toFixed(2) + "," + tag.b.sz.toFixed(2) + "]" : ""
                color: tag.ink; opacity: 0.32 * hud.restLevel
                font.family: rajdhani.name; font.pixelSize: 17 * hud.k * tag.ds; font.letterSpacing: 1 * hud.k
            }
        }
    }

    // ── planet-star distance rows (γ β α, as in the creator's layout) ─────
    // name in the star's colour, a hairline track with ticks, the distance as a
    // marker on it and in AU beside it (1 unit = 1e12 m = 6.68 AU)
    // For whoever makes them click targets (Picture.qml, the lock's satellite view): distanceRowAt(x, y) is the
    // sun (0 α, 1 β, 2 γ) whose row is under a point of this item, or -1 (the whole row, name to readout,
    // padded a little); distanceRows() their rectangles; trackedSun marks one row, quietly.
    property int trackedSun: -1
    // ── the LIGHT graph and the rows' DIST / LIGHT views ──────────────────
    // The light log (LightLog.qml, through Picture.qml: every picture, the wallpaper too; null: no graph, the rows as
    // always). Under the rows, leaning with them: a caption "DIST · LIGHT" (the rows' view, the one shown bright) and the
    // light on the planet over the last minutes, scaled to the brightest moment shown (graphTop, at least graphFloor
    // suns, so a dark stretch is not blown up), a faint line where 1 sun falls, and the total now in the readout column.
    // Two looks (graphStyle):
    //   "humps" (the default): each sun's light its own soft, translucent curve from the baseline in its colour, laid
    //       over each other like the components of a three-part mixture, and the total as a faint blue line over them.
    //       Smoothed for the drawing only (a Gaussian over the slots, graphSigma world seconds; the log stays raw), so a
    //       close pass of a second or two reads as a hump, not a spike. Log scale, graphDecades under the top.
    //   "stack": each sun's part stacked in its colour (α at the bottom, as the rows go γ β α down), the total on a log
    //       scale, graphStackDecades under the top, not smoothed (the first look, now scaled to the window).
    // graphLog false: a linear scale from 0 to the top instead (for comparing; flatter is the log).
    // A click on it (Picture.qml graphAt, the lock's click handler; not on the wallpaper, which takes no input) switches
    // the rows: DIST shows the distance in AU as before, LIGHT each sun's share of the light on the planet (the marker on
    // a 0-100 % track, the ticks every 10 %).
    property var light: null
    readonly property bool lightView: light !== null && light.lightRows === true
    property string graphStyle: "humps"
    property bool graphLog: true
    readonly property real graphFloor: 1           // suns: the top never goes under this
    readonly property real graphDecades: 2          // humps: the plot spans top / 100 .. top
    readonly property real graphStackDecades: 3     // stack: top / 1000 .. top (the first look's span)
    readonly property real graphSigma: 3            // humps: the smoothing's width, slots (world seconds)
    property real graphTop: graphFloor              // the scale's top as last drawn (suns)
    readonly property real capY: 0.787          // the caption's centre line (screen heights from the top)
    readonly property real plotY0: 0.798        // the plot, top and bottom
    readonly property real plotY1: 0.836
    // the graph as drawn, for whoever makes it a click target: is (x, y) (px in this item) on it; its rectangle
    function lightGraphAt(x, y) {
        if (light === null || !lightGraph.visible || lightGraph.opacity < 0.3) return false;
        const p = lightGraph.mapFromItem(hud, x, y), b = lightGraph.box;
        return p.x >= b.x0 && p.x <= b.x1 && p.y >= b.y0 && p.y <= b.y1;
    }
    function lightGraphRect() {
        const b = lightGraph.box, c = [lightGraph.mapToItem(hud, b.x0, b.y0), lightGraph.mapToItem(hud, b.x1, b.y0),
                                       lightGraph.mapToItem(hud, b.x0, b.y1), lightGraph.mapToItem(hud, b.x1, b.y1)];
        let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
        for (let i = 0; i < 4; i++) { x0 = Math.min(x0, c[i].x); x1 = Math.max(x1, c[i].x); y0 = Math.min(y0, c[i].y); y1 = Math.max(y1, c[i].y); }
        return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
    }
    // its lowest point on screen (screen heights from the top), for the zones; read again when the layout changes
    readonly property real graphBottom: { width; height; spatial; rowsLean.angle; lightGraph.box; if (light === null || height <= 0) return 0; const r = lightGraphRect(); return (r.y + r.h) / height; }
    function _rowBox(it) {
        const pad = 10 * k, hh = 17 * k + pad;
        return { x0: it.nameX - pad, x1: it.readoutRight + pad, y0: -hh, y1: hh };
    }
    function distanceRowAt(x, y) {
        for (let i = 0; i < distRows.count; i++) {
            const it = distRows.itemAt(i);
            if (!it || !it.visible) continue;
            const p = it.mapFromItem(hud, x, y), b = _rowBox(it);
            if (p.x >= b.x0 && p.x <= b.x1 && p.y >= b.y0 && p.y <= b.y1) return it.modelData.star;
        }
        return -1;
    }
    function distanceRows() {
        const out = [];
        for (let i = 0; i < distRows.count; i++) {
            const it = distRows.itemAt(i);
            if (!it || !it.visible) continue;
            const b = _rowBox(it), c = [it.mapToItem(hud, b.x0, b.y0), it.mapToItem(hud, b.x1, b.y0), it.mapToItem(hud, b.x0, b.y1), it.mapToItem(hud, b.x1, b.y1)];
            const xs = c.map(q => q.x), ys = c.map(q => q.y), x0 = Math.min(...xs), y0 = Math.min(...ys);
            out.push({ sun: it.modelData.star, x: x0, y: y0, w: Math.max(...xs) - x0, h: Math.max(...ys) - y0 });
        }
        return out;
    }
    Item {
        anchors.fill: parent
        transform: Rotation {
            id: rowsLean
            origin.x: hud.width / 2 + (hud.rowsDx + hud.rowsW / 2) * hud.u; origin.y: 0.69 * hud.u
            axis { x: 0; y: 1; z: 0 }
            angle: hud.spatial ? -hud.panelAngle : 0
        }
        Repeater {
            id: distRows
            model: [{ star: 2, y: 0.6201, fill: 278, d: "d34" }, { star: 1, y: 0.6887, fill: 266, d: "d24" }, { star: 0, y: 0.7573, fill: 242, d: "d14" }]
            Item {
                id: row
                required property var modelData
                readonly property real nameX: rowName.x
                readonly property real readoutRight: rowAu.x + rowAu.width
                // this row's sun is the tracked one (hud.trackedSun): a little stronger, a hairline under its name
                property real on: modelData.star === hud.trackedSun ? 1 : 0
                Behavior on on { NumberAnimation { duration: 200 } }
                readonly property real trackW: hud.rowsW * hud.u
                readonly property real frac: hud.lightView ? share : distFrac
                readonly property real distFrac: { hud.frame; const o = hud.out[modelData.fill]; return o && o.scaleX !== undefined ? Math.min(1, o.scaleX / 0.75) : 0; }
                // (LIGHT) this sun's share of the light on the planet now, 0..1
                readonly property real share: { hud.frame; if (!hud.lightView) return 0; const v = hud.light.share(modelData.star); return isFinite(v) ? Math.min(1, Math.max(0, v)) : 0; }
                readonly property real dist: { hud.frame; const v = hud.shared[modelData.d]; return typeof v === "number" ? v : 0; }
                readonly property color tint: hud.tints[modelData.star]
                x: hud.width / 2 + hud.rowsDx * hud.u
                y: modelData.y * hud.u
                visible: opacity > 0.01
                opacity: hud.menuFade * hud.restLevel

                Text {
                    id: rowName
                    anchors.verticalCenter: parent.verticalCenter
                    x: -44 * hud.k
                    text: hud.names[row.modelData.star]
                    color: row.tint; opacity: 0.85 + 0.15 * row.on
                    font.family: "Iosevka NF"; font.weight: Font.Light; font.pixelSize: 34 * hud.k
                }
                Rectangle {
                    visible: row.on > 0
                    x: rowName.x; y: 21 * hud.k; width: rowName.width; height: Math.max(1, hud.k)
                    color: row.tint; opacity: 0.7 * row.on
                }
                Rectangle { width: row.trackW; height: Math.max(1, hud.k); y: -height / 2; color: hud.theme; opacity: 0.22 + 0.28 * row.on }
                Repeater {
                    model: 11
                    Rectangle {
                        required property int index
                        x: row.trackW * index / 10; y: -height / 2
                        width: Math.max(1, hud.k); height: (index % 5 === 0 ? 12 : 6) * hud.k
                        color: hud.theme; opacity: 0.3 + 0.25 * row.on
                    }
                }
                Rectangle { width: row.trackW * row.frac; height: Math.max(1.5, 2.5 * hud.k); y: -height / 2; color: row.tint; opacity: 0.8 }
                Rectangle {
                    x: row.trackW * row.frac - width / 2; y: -height / 2
                    width: Math.max(2, 3 * hud.k); height: 20 * hud.k; radius: width / 2
                    color: row.tint
                }
                Text {
                    id: rowAu
                    anchors.verticalCenter: parent.verticalCenter
                    x: row.trackW + 22 * hud.k
                    text: hud.lightView ? Math.round(row.share * 100) + " %" : (row.dist * 6.68).toFixed(1) + " AU"
                    color: hud.theme; opacity: 0.7 + 0.3 * row.on
                    font.family: rajdhani.name; font.pixelSize: 30 * hud.k; font.letterSpacing: 1.5 * hud.k
                }
            }
        }
        // the LIGHT graph (see `light` above): in the rows' own coordinates, x 0 at the start of their tracks
        Item {
            id: lightGraph
            x: hud.width / 2 + hud.rowsDx * hud.u
            y: 0
            readonly property real trackW: hud.rowsW * hud.u
            readonly property real py0: hud.plotY0 * hud.u
            readonly property real py1: hud.plotY1 * hud.u
            // the click target: caption to plot, name column to readout, padded a little. A fixed size: it must not
            // follow the readout's text, which changes every frame (the zones hang on it, and the sky and the markers on them)
            // (its top stays clear of the α row's click box, Hud._rowBox: a click on that row's bottom edge tracks α)
            readonly property var box: ({ x0: -44 * hud.k - 10 * hud.k, x1: trackW + 22 * hud.k + 100 * hud.k + 10 * hud.k,
                                          y0: hud.capY * hud.u - 14 * hud.k - 6 * hud.k, y1: py1 + 8 * hud.k })
            visible: hud.light !== null && opacity > 0.01
            opacity: hud.menuFade * hud.restLevel
            // the total now (suns), once per logged slot (one world second), not every frame
            readonly property real totalNow: { hud.light !== null ? hud.light.serial : 0; if (hud.light === null) return NaN; return hud.light.total(); }

            // caption: DIST · LIGHT, the rows' view bright
            Row {
                x: -44 * hud.k
                y: hud.capY * hud.u - height / 2
                spacing: 8 * hud.k
                component Cap: Text {
                    color: hud.theme
                    font.family: rajdhani.name; font.pixelSize: 20 * hud.k; font.letterSpacing: 4 * hud.k
                    textFormat: Text.PlainText
                }
                Cap { text: "DIST"; opacity: hud.lightView ? 0.38 : 0.85 }
                Cap { text: "·"; opacity: 0.38 }
                Cap { text: "LIGHT"; opacity: hud.lightView ? 0.85 : 0.38 }
            }
            // the plot: baseline, time ticks (every 30 s of world time, longer each minute); the 1-sun line is the canvas's
            // (it moves with the scale)
            Rectangle { y: lightGraph.py1 - height; width: lightGraph.trackW; height: Math.max(1, hud.k); color: hud.theme; opacity: 0.22 }
            Repeater {
                model: hud.light !== null ? Math.floor(hud.light.size * hud.light.every / 30) + 1 : 0
                Rectangle {
                    required property int index
                    // (from the right: now at the right end, older to the left)
                    x: lightGraph.trackW * (1 - index * 30 / (hud.light.size * hud.light.every)) - width / 2
                    width: Math.max(1, hud.k); height: (index % 2 === 0 ? 10 : 5) * hud.k
                    y: lightGraph.py1 - height
                    color: hud.theme; opacity: 0.3
                }
            }
            Canvas {
                id: plot
                x: 0; y: lightGraph.py0
                width: Math.ceil(lightGraph.trackW); height: Math.ceil(lightGraph.py1 - lightGraph.py0)
                renderTarget: Canvas.Image
                antialiasing: true
                // a repaint only for a new slot, and only while it is drawn (a skipped one is done when it shows again)
                readonly property int serial: hud.light !== null ? hud.light.serial : 0
                readonly property bool drawn: lightGraph.visible
                property bool dirty: true
                property int paints: 0
                onSerialChanged: { if (drawn) requestPaint(); else dirty = true; }
                onDrawnChanged: if (drawn && dirty) requestPaint()
                onWidthChanged: { if (drawn) requestPaint(); else dirty = true; }
                onHeightChanged: { if (drawn) requestPaint(); else dirty = true; }
                readonly property string look: hud.graphStyle + (hud.graphLog ? "/log" : "/lin")
                onLookChanged: { if (drawn) requestPaint(); else dirty = true; }
                onPaint: {
                    dirty = false; paints++;
                    const c = getContext("2d"), L = hud.light, W = width, H = height;
                    c.reset();
                    if (!L || L.count < 1 || W <= 0 || H <= 0) return;
                    const n = L.count, span = Math.max(1, L.size - 1), stack = hud.graphStyle === "stack";
                    // the slots, oldest first: each sun's light (suns), and their x (now at the right end)
                    const raw = [[], [], []], xs = [];
                    for (let k = 0; k < n; k++) {
                        const f = L.at(k);
                        for (let i = 0; i < 3; i++) raw[i].push(f[i] > 0 ? f[i] : 0);
                        xs.push(W * (1 - (n - 1 - k) / span));
                    }
                    // humps: smoothed in linear light (a Gaussian, cut at both ends of the window and weighted again
                    // there, so the newest slot is not pulled down); stack: as logged
                    let f3 = raw;
                    if (!stack) {
                        const s = hud.graphSigma, R = Math.ceil(3 * s), w = [];
                        for (let j = -R; j <= R; j++) w.push(Math.exp(-j * j / (2 * s * s)));
                        f3 = [[], [], []];
                        for (let k = 0; k < n; k++) {
                            let a0 = 0, a1 = 0, a2 = 0, ws = 0;
                            for (let j = Math.max(-R, -k); j <= Math.min(R, n - 1 - k); j++) {
                                const q = w[j + R]; ws += q;
                                a0 += q * raw[0][k + j]; a1 += q * raw[1][k + j]; a2 += q * raw[2][k + j];
                            }
                            f3[0].push(a0 / ws); f3[1].push(a1 / ws); f3[2].push(a2 / ws);
                        }
                    }
                    const tot = [];
                    let top = hud.graphFloor;
                    for (let k = 0; k < n; k++) { const t = f3[0][k] + f3[1][k] + f3[2][k]; tot.push(t); if (t > top) top = t; }
                    hud.graphTop = top;
                    // height (px from the baseline) of a light v on this scale
                    const dec = stack ? hud.graphStackDecades : hud.graphDecades;
                    const lnTop = Math.log(top), lnRng = dec * Math.LN10;
                    const h = v => !(v > 0) ? 0 : H * Math.min(1, Math.max(0, hud.graphLog ? 1 - (lnTop - Math.log(v)) / lnRng : v / top));
                    const lw = Math.max(1, 1.3 * hud.k);
                    // the 1-sun line, where it falls (none at the very bottom: under the scale)
                    const one = h(1);
                    if (one > 0.5) {
                        c.beginPath(); c.moveTo(0, H - one); c.lineTo(W, H - one);
                        c.globalAlpha = 0.16; c.strokeStyle = hud.theme; c.lineWidth = Math.max(1, hud.k); c.stroke();
                    }
                    // a path along the tops ys, closed down along `under` (an array of y, or the baseline)
                    function area(ys, under) {
                        c.beginPath();
                        c.moveTo(xs[0], ys[0]);
                        for (let k = 1; k < n; k++) c.lineTo(xs[k], ys[k]);
                        if (n === 1) c.lineTo(xs[0] - 1, ys[0]);
                        for (let k = n - 1; k >= 0; k--) c.lineTo(xs[k], under ? under[k] : H);
                        if (n === 1) c.lineTo(xs[0] - 1, under ? under[0] : H);
                        c.closePath();
                    }
                    function line(ys) {
                        c.beginPath();
                        c.moveTo(xs[0], ys[0]);
                        for (let k = 1; k < n; k++) c.lineTo(xs[k], ys[k]);
                        if (n === 1) c.lineTo(xs[0] - 1, ys[0]);
                    }
                    if (stack) {
                        // the three stacked tops (α, α+β, α+β+γ), px from the top: the total's height split by the shares
                        const tops = [[], [], []];
                        for (let k = 0; k < n; k++) {
                            const t = tot[k], ht = h(t);
                            let cum = 0;
                            for (let i = 0; i < 3; i++) { cum += t > 0 ? f3[i][k] / t : 0; tops[i].push(H - ht * cum); }
                        }
                        for (let i = 0; i < 3; i++) {
                            area(tops[i], i > 0 ? tops[i - 1] : null);
                            c.globalAlpha = 0.16; c.fillStyle = hud.tints[i]; c.fill();
                            line(tops[i]);
                            c.globalAlpha = 0.85; c.strokeStyle = hud.tints[i]; c.lineWidth = lw; c.stroke();
                        }
                        return;
                    }
                    // humps: γ, β, then α over them (each from the baseline, see-through), then the total
                    for (let i = 2; i >= 0; i--) {
                        const ys = [];
                        for (let k = 0; k < n; k++) ys.push(H - h(f3[i][k]));
                        area(ys, null);
                        c.globalAlpha = 0.2; c.fillStyle = hud.tints[i]; c.fill();
                        line(ys);
                        c.globalAlpha = 0.9; c.strokeStyle = hud.tints[i]; c.lineWidth = lw; c.stroke();
                    }
                    const yt = [];
                    for (let k = 0; k < n; k++) yt.push(H - h(tot[k]));
                    line(yt);
                    c.globalAlpha = 0.5; c.strokeStyle = hud.theme; c.lineWidth = Math.max(1, hud.k); c.stroke();
                }
            }
            // the total now, in suns (1 = the solar constant), in the readout column
            Row {
                x: lightGraph.trackW + 22 * hud.k
                y: (lightGraph.py0 + lightGraph.py1) / 2 - height / 2
                spacing: 5 * hud.k
                Text {
                    id: totalText
                    anchors.verticalCenter: parent.verticalCenter
                    text: isFinite(lightGraph.totalNow) ? (lightGraph.totalNow < 10 ? lightGraph.totalNow.toFixed(2) : lightGraph.totalNow.toFixed(1)) : "-"
                    color: hud.theme; opacity: 0.7
                    font.family: rajdhani.name; font.pixelSize: 26 * hud.k; font.letterSpacing: 1.5 * hud.k
                }
                Text {
                    id: sunMark
                    anchors.verticalCenter: parent.verticalCenter
                    text: "\u2609"         // ☉: suns, 1 = the solar constant
                    color: hud.theme; opacity: 0.6
                    font.family: "Iosevka NF"; font.weight: Font.Light; font.pixelSize: 24 * hud.k
                }
            }
        }
    }

    Repeater {
        model: Spec.elements.filter((e, i) => i >= hud.overFrom && !hud.inLeft(e))
        delegate: elementC
    }
}
