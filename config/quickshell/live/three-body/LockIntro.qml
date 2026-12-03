// The lock coming on: a few lines typed in the middle of the black screen while the scene
// loads behind it, held dark, until it is ready to be seen.
//
//   > LINK  α-Cen-TR ........ OK          the compositor has confirmed the lock
//   > EPHEMERIS  3 bodies ...... OK       the simulation is loaded
//   > SKY  star field ...... OK           the picture (scene, sky, HUD) is built
//   > SYNC _                              waits until it draws at a steady pace, then it switches on
//
// LockSurface.qml loads this by name behind a Loader, tells it what is there (below) and
// listens for finished(). It imports QtQuick only, draws from what it is told and never
// touches the lock: if this file is missing or broken the lock starts without it, and
// the lock ends the animation by itself when finished() does not come (LockContext.qml).
//
// Each line is typed (charMs a character, dotMs a dot) and then ends with a word. The
// word comes when the thing it stands for is there, but never before the line is typed
// out, so it reads as typing, and never later than the line's wait after that, so a slow
// scene cannot stall it. With no scene on this lock (battery, switched off) the second line
// ends in STANDBY and that is all; a scene that failed ends its line in FAIL.
// The typing keeps its own clock, which moves at most maxStepMs per tick: the scene is built
// and first drawn while these lines run, and a frame that takes long (a shader compiled for
// the first time) only pauses the typing there, it never jumps it ahead.
// The clock starts with the first frame that shows this item (or startCapMs after it was
// made), once the font is there (or has failed); onScreen says the first character has been
// on the screen, which LockSurface.qml waits for before it lets the scene start loading.
import QtQuick

Item {
    id: intro
    property string assets: ""          // "file:///…" with fonts/ ("" or missing: the system's monospace)
    property string scene: "on"         // "on": expected, "off": not on this lock, "failed"
    property bool simOk: false          // the simulation is loaded
    property bool sceneLoaded: false    // the picture is built (on every screen)
    property bool pictureOk: false      // the picture draws at a steady pace (on every screen)
    property bool granted: false        // the lock was opened while this was still typing
    readonly property bool onScreen: shownFrame
    signal finished()

    // ms (of the typing's own clock, see above)
    property int startMs: 20            // black before the first character
    property int startCapMs: 300        // the first frame and the font at the latest
    property int maxStepMs: 50          // the most the clock moves in one tick
    property int charMs: 10
    property int dotMs: 16
    readonly property real pace: scene === "on" ? 1 : 0.7      // with nothing to wait for it is typed faster
    property int wordMs: 70             // a word stands this long before the next line starts
    property int endMs: 160             // … and the last one this long (it is read) before the lines go
    property int syncMs: 120            // the caret after SYNC blinks at least this long
    property int waitMs: 2000           // the simulation at the latest
    property int skyWaitMs: 4000        // the picture built at the latest
    property int syncWaitMs: 4500       // the picture steady at the latest

    readonly property var lines: [
        { text: "> LINK  α-Cen-TR ", dots: 8 },
        { text: "> EPHEMERIS  3 bodies ", dots: 6 },
        { text: "> SKY  star field ", dots: 6 },
        { text: "> SYNC ", dots: 0 }
    ]
    // The word that ends line i, `waited` ms after it was typed out: null = not yet.
    // end: nothing follows this line.
    function verdict(i, waited) {
        if (i === 0) return { word: "OK", kind: "ok", end: false };
        if (scene === "failed") return { word: "FAIL", kind: "bad", end: true };
        if (scene === "off") return { word: "STANDBY", kind: "dim", end: true };
        if (i === 1) {
            if (simOk) return { word: "OK", kind: "ok", end: false };
            return waited >= waitMs ? { word: "LATE", kind: "dim", end: true } : null;
        }
        if (i === 2) {
            if (sceneLoaded) return { word: "OK", kind: "ok", end: false };
            return waited >= skyWaitMs ? { word: "LATE", kind: "dim", end: true } : null;
        }
        if (pictureOk) return waited >= syncMs ? { word: "", kind: "ok", end: true } : null;
        return waited >= syncWaitMs ? { word: "LATE", kind: "dim", end: true } : null;
    }

    // ── state ────────────────────────────────────────────────────────────
    property real vnow: 0               // the typing's clock
    property real lastReal: 0
    property real t0: 0                 // when the current line was started (typing clock)
    property real wordAt: 0             // when its word came (0: not yet)
    property bool last: false           // nothing follows the current line
    property int line: 0
    property var typed: ["", "", "", ""]
    property var words: ["", "", "", ""]
    property var kinds: ["", "", "", ""]
    property bool caretOn: true
    property bool over: false           // the lines are done
    property bool framed: false         // a frame of this item is on the screen
    property bool shownFrame: false     // … one with a character in it
    property bool capped: false
    readonly property bool started: (framed || capped) && (rajdhani.status !== FontLoader.Loading || capped)
    Connections {
        target: intro.Window.window
        enabled: !intro.shownFrame
        function onFrameSwapped() {
            if (intro.typed[0].length > 0) intro.shownFrame = true;
            intro.framed = true;
        }
    }
    Timer { interval: intro.startCapMs; running: !intro.capped; onTriggered: intro.capped = true }

    function cut(s: string, n: int): string { return s.substring(0, n); }
    function tick() {
        const real = Date.now();
        caretOn = real % 420 < 250;
        if (over || granted || !started) { lastReal = real; return; }
        vnow += lastReal ? Math.min(maxStepMs, Math.max(0, real - lastReal)) : 0;
        lastReal = real;
        const now = vnow;
        if (t0 === 0) t0 = now + startMs;
        const el = now - t0;
        if (el < 0) return;
        const l = lines[line];
        const cm = charMs * pace, dm = dotMs * pace;
        const nText = l.text.length, typedMs = nText * cm + l.dots * dm;
        const n = el < nText * cm ? Math.floor(el / cm) + 1 : nText + Math.min(l.dots, Math.floor((el - nText * cm) / dm));
        const full = l.text + ".".repeat(l.dots);
        if (typed[line].length !== n) { const t = typed.slice(); t[line] = cut(full, n); typed = t; }
        if (wordAt === 0) {
            if (el < typedMs) return;
            const v = verdict(line, el - typedMs);
            if (!v) return;
            const w = words.slice(), k = kinds.slice();
            w[line] = v.word; k[line] = v.kind;
            words = w; kinds = k;
            last = v.end || line === lines.length - 1;
            wordAt = now;
        } else if (now - wordAt >= (last ? (words[line] === "" ? 0 : endMs) : wordMs)) {
            // the lines go in the frame the picture's switch-on begins: no black between the two
            if (last) { over = true; finished(); }
            else { line++; t0 = now; wordAt = 0; }
        }
    }
    Timer { interval: 16; repeat: true; running: !intro.over; onTriggered: intro.tick() }

    // ── drawing ──────────────────────────────────────────────────────────
    readonly property real k: height / 1600
    readonly property color ink: "#97c3ff"
    readonly property color ok: "#00ffc8"
    readonly property color bad: "#ff0055"
    FontLoader { id: rajdhani; source: intro.assets ? intro.assets + "/fonts/Rajdhani-Medium.otf" : "" }
    readonly property bool faceOk: rajdhani.status === FontLoader.Ready
    readonly property string face: faceOk ? rajdhani.name : "monospace"
    readonly property real px: Math.max(11, 40 * k * (faceOk ? 1 : 0.82))

    component Line: Text {
        color: intro.ink
        font.family: intro.face
        font.pixelSize: intro.px
        font.letterSpacing: intro.px * 0.06
        textFormat: Text.PlainText
    }
    // the widest the block gets, so that it stands still while it is typed
    Line { id: widest; visible: false; text: intro.lines[1].text + ".".repeat(intro.lines[1].dots) + " STANDBY" }

    Column {
        anchors.verticalCenter: parent.verticalCenter
        x: Math.round((parent.width - widest.implicitWidth) / 2)
        spacing: intro.px * 0.42
        visible: !intro.over

        Repeater {
            model: intro.lines.length
            Row {
                id: row
                required property int index
                readonly property bool current: index === intro.line
                visible: index <= intro.line && intro.typed[index] !== ""
                spacing: intro.px * 0.3
                Line { text: intro.typed[row.index]; opacity: 0.9 }
                Line {
                    visible: text !== ""
                    text: intro.words[row.index]
                    readonly property string kind: intro.kinds[row.index]
                    color: kind === "ok" ? intro.ok : (kind === "bad" ? intro.bad : intro.ink)
                    opacity: kind === "dim" ? 0.55 : 1
                }
                Line { text: "_"; opacity: row.current && intro.caretOn && !intro.granted ? 0.9 : 0 }
            }
        }
        Line { visible: intro.granted; text: "> ACCESS GRANTED"; color: intro.ok }
    }
}
