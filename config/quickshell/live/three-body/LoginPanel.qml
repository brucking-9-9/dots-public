// The creator's login mock-up (hudspec.js, elements "login*") as the lock screen's real
// prompt: title, Account and Password rows with their icons and boxes, a caret, two
// small info lines, and the spinner while a password is being checked.
// Geometry is the mock-up's: dx = offset from the screen centre in screen heights,
// sy = fraction of the height, px = font px on a 1600 px high screen, sizes in screen heights.
// It draws only what it is given (it never sees the password, just how long it is) and
// imports nothing but QtQuick, so it works with no scene, no HUD and no assets: a missing
// font falls back to the system's, a missing icon or box to an outline.
//
// It comes and goes through show(origin) and hide(). The panel always settles in its
// place; the origin only says where it comes from, and hiding takes it back there:
//   "left" "right" "up" "down"   slides in from that edge of the screen while it fades in
//   a point (x, y in this item)  grows out of that point
//   "center"                     fades in where it stands
// fold() is the way it goes when the lock has been opened, wherever it came from: it
// folds shut around its own middle, top and bottom closing on a line, while it fades.
import QtQuick

Item {
    id: panel
    property string assets              // "file:///…": textures/ and fonts/ live under it ("" = none)
    property string title: "<Body,3>"
    property string account: ""
    property int typed: 0               // characters in the password field
    property bool caps: false           // caps lock is on: a tag beside the password box
    property string line1: ""           // first info line ("UCP :")
    property bool line1Strong: false    // … says something (not the mock-up's own text): drawn stronger
    property bool line1Alert: false     // … is a warning: full strength, warning colour
    property bool line1Ok: false        // … is the way out (Access granted): full strength, the HUD's cyan
    property string line2: ""           // second info line ("ETP :")
    property bool line2Strong: false
    property bool busy: false           // a password is being checked: spinner
    property bool blink: true           // the caret blinks (false: steady, nothing is redrawn)

    // ── coming and going ─────────────────────────────────────────────────
    property bool shown: false
    property var from: "center"         // where the current appearance came from
    property int inMs: 520
    property int outMs: 450
    property real reveal: shown ? 1 : 0 // 0 = away, 1 = settled
    property int foldMs: 0              // set by fold(): how long the folding takes
    Behavior on reveal { NumberAnimation { duration: panel.foldMs > 0 ? panel.foldMs : (panel.shown ? panel.inMs : panel.outMs) } }
    function show(origin) {
        // back in while still on its way out: it returns the way it was going
        if (!shown && reveal < 0.02) from = origin || "center";
        shown = true;
    }
    function hide(ms) {
        if (ms > 0) outMs = ms;
        shown = false;
    }
    function fold(ms) {
        if (reveal > 0) from = "fold";
        foldMs = ms > 0 ? ms : outMs;    // before `shown` changes, so the animation starts with it
        hide(ms);
    }
    // fast at the edge, gentle into place; leaving is the same path backwards
    readonly property real eased: 1 - Math.pow(1 - reveal, 3)
    readonly property real fade: reveal * reveal * (3 - 2 * reveal)
    readonly property bool fromPoint: typeof from !== "string" && from !== null && from !== undefined
    // start offsets that put the whole panel just outside the screen
    readonly property real startX: from === "left" ? -(width / 2 + 0.23 * u) : (from === "right" ? width / 2 + 0.23 * u : 0)
    readonly property real startY: from === "up" ? -0.92 * u : (from === "down" ? 0.75 * u : 0)
    readonly property real grow: fromPoint ? 0.12 + 0.88 * eased : 1
    // folding: the height closes ahead of the fade (the panel's rows run from 0.26 to 0.9 of the height)
    readonly property real shut: from === "fold" ? Math.max(0.02, reveal * reveal) : 1
    visible: reveal > 0
    opacity: from === "fold" ? Math.min(1, reveal * 2.5) : fade
    transform: [
        Scale {
            origin.x: panel.fromPoint ? panel.from.x : panel.width / 2
            origin.y: panel.fromPoint ? panel.from.y : (panel.from === "fold" ? 0.58 * panel.height : panel.height / 2)
            xScale: panel.grow; yScale: panel.grow * panel.shut
        },
        Translate { x: (1 - panel.eased) * panel.startX; y: (1 - panel.eased) * panel.startY }
    ]

    readonly property real u: height
    readonly property real k: height / 1600
    readonly property color ink: "#ffffff"
    readonly property color theme: "#97c3ff"
    readonly property color warn: "#ff0055"
    readonly property real fieldAlpha: 0.75

    FontLoader { id: rajdhani; source: panel.assets ? panel.assets + "/fonts/Rajdhani-Medium.otf" : "" }
    readonly property string face: rajdhani.status === FontLoader.Ready ? rajdhani.name : "sans-serif"
    // the usual system sans is a good deal wider than Rajdhani: set smaller, it keeps the rows' layout
    readonly property real faceScale: rajdhani.status === FontLoader.Ready ? 1 : 0.8

    component Label: Text {
        property real dx: 0
        property real sy: 0
        property real px: 40
        property string ha: "left"      // left | center | right
        property string va: "center"    // center | bottom
        readonly property real fpx: Math.max(1, px * panel.k * 1.12 * panel.faceScale)
        x: panel.width / 2 + dx * panel.u - (ha === "center" ? width / 2 : (ha === "right" ? width : 0))
        y: sy * panel.u - (va === "bottom" ? height : height / 2)
        color: panel.ink
        font.family: panel.face
        font.pixelSize: fpx
        font.letterSpacing: fpx * 0.04
        textFormat: Text.PlainText
    }
    component Icon: Item {
        id: icon
        property real dx: 0
        property real sy: 0
        property real size: 0.0634
        property string tex
        property bool round: false      // shape of the stand-in when the texture is missing
        readonly property bool loaded: img.status === Image.Ready
        x: panel.width / 2 + dx * panel.u - width / 2
        y: sy * panel.u - height / 2
        width: size * panel.u; height: width
        Image {
            id: img
            anchors.fill: parent
            source: panel.assets && icon.tex ? panel.assets + "/textures/" + icon.tex : ""
            smooth: true; mipmap: true
            visible: icon.loaded
        }
        Rectangle {
            visible: !icon.loaded
            anchors.centerIn: parent
            width: parent.width * 0.42; height: width
            radius: icon.round ? width / 2 : 0
            color: "transparent"
            border.color: panel.ink; border.width: Math.max(1, 2 * panel.k)
        }
    }
    component Box: Item {
        id: box
        property real sy: 0
        // right edge at dx 0.1906, 0.2163 x 0.0659 screen heights
        x: panel.width / 2 + 0.1906 * panel.u - width
        y: sy * panel.u - height / 2
        width: 0.2163 * panel.u; height: 0.0659 * panel.u
        Image {
            id: boxImg
            anchors.fill: parent
            source: panel.assets ? panel.assets + "/textures/load_box.png" : ""
            smooth: true; mipmap: true
            visible: status === Image.Ready
        }
        Rectangle {
            visible: boxImg.status !== Image.Ready
            anchors.fill: parent
            color: "transparent"
            border.color: Qt.rgba(1, 1, 1, 0.55); border.width: Math.max(1, panel.k)
        }
    }

    // ── title ────────────────────────────────────────────────────────────
    Label { dx: -0.0762; sy: 0.2808; px: 40.7; va: "bottom"; color: "#454545"; text: "/Vector" }
    Label { dx: 0; sy: 0.2999; px: 52.9; ha: "center"; text: panel.title }

    // ── checking: the creator's power icon inside the 12-step spinner ────
    Icon { dx: 0; sy: 0.5; size: 0.0732; tex: "load_power.png"; round: true; visible: panel.busy; opacity: 0.8 }
    Icon {
        id: spinner
        dx: 0; sy: 0.5; size: 0.1464; tex: "load_spinner.png"; round: true
        visible: panel.busy && loaded
        Timer { interval: 83; repeat: true; running: spinner.visible; onTriggered: spinner.rotation = (spinner.rotation + 30) % 360 }
    }

    // ── Account / Password ───────────────────────────────────────────────
    Item {
        anchors.fill: parent
        opacity: panel.fieldAlpha

        Icon { dx: -0.1906; sy: 0.6429; tex: "load_user.png"; round: true }
        Label { dx: -0.1525; sy: 0.6429; px: 40.7; text: "Account" }
        Box { sy: 0.6467 }
        Label {
            dx: -0.0076; sy: 0.6429; px: 36.6
            text: panel.account
            width: Math.min(implicitWidth, 0.185 * panel.u); elide: Text.ElideRight
        }

        Icon { dx: -0.1906; sy: 0.7192; tex: "load_lock.png" }
        Label { dx: -0.1525; sy: 0.7192; px: 40.7; text: "Password" }
        Box { sy: 0.723 }
        Label {
            id: stars
            dx: -0.0095; sy: 0.723; px: 36.6
            // one star per character; a long password keeps its tail in the box
            text: panel.typed > 0 ? Array(panel.typed + 1).join("* ").trim() : ""
            width: Math.min(implicitWidth, 0.172 * panel.u); elide: Text.ElideLeft
        }
        Label {
            id: caret
            sy: 0.7173; px: 36.6; ha: "center"
            x: stars.x + stars.width + (panel.typed > 0 ? 0.012 : 0.004) * panel.u - width / 2
            text: "|"
            property bool lit: true
            opacity: lit || !panel.blink ? 1 : 0
            Timer { interval: 400; repeat: true; running: panel.blink && panel.shown; onTriggered: caret.lit = !caret.lit }
        }
    }
    // caps lock on: a small "/CAPS" on the password box's top-right corner, set like the
    // title's "/Vector" tag, in the warning colour
    Label {
        dx: 0.1906; sy: 0.6935; px: 26; ha: "right"; va: "bottom"
        color: panel.warn
        text: "/CAPS"
        opacity: panel.caps ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }

    // ── the two info lines ───────────────────────────────────────────────
    Label { dx: -0.2096; sy: 0.8526; px: 32.5; va: "bottom"; color: panel.theme; text: "UCP :" }
    Label {
        dx: -0.1334; sy: 0.8526; px: 28.5; va: "bottom"
        text: panel.line1
        color: panel.line1Alert ? panel.warn : (panel.line1Ok ? "#00ffc8" : panel.ink)
        opacity: panel.line1Alert || panel.line1Ok ? 1 : (panel.line1Strong ? 0.6 : 0.2)
    }
    Label { dx: -0.2096; sy: 0.8907; px: 32.5; va: "bottom"; color: panel.theme; text: "ETP :" }
    Label {
        dx: -0.1334; sy: 0.8907; px: 28.5; va: "bottom"
        text: panel.line2
        opacity: panel.line2Strong ? 0.6 : 0.2
    }
}
