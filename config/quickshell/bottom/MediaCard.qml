import QtQuick
import Quickshell
import Quickshell.Io
import "services"

// Expanded player, raised above the panel while the island or the card is
// hovered: cover art, title/artist, an oscilloscope seek bar (click to seek)
// and text transport buttons. The heading row carries eye/moon chips for
// mbp13's music card calm mode while mbp13 is connected. Spacing follows
// ControlPanel: 18 px sides, 12 px top/bottom, dim letter-spaced headings.
Item {
    id: card
    readonly property var player: Media.player
    readonly property bool hovered: hover.hovered
    readonly property bool calmShown: calm !== null && player !== null && player.isPlaying
    property bool open: false
    width: 360
    height: body.implicitHeight + 2 * 12
    opacity: open ? 1 : 0
    visible: opacity > 0 && player !== null
    Behavior on opacity { NumberAnimation { duration: 180 } }

    HoverHandler { id: hover }

    // keep position moving while visible (Quickshell only pushes it on seeks)
    Timer {
        interval: 250
        repeat: true
        running: card.open && card.player !== null && card.player.isPlaying
        onTriggered: card.player.positionChanged()
    }

    // mbp13's music card calm mode, from companion-feed's calm.sock while the
    // card is open: one JSON line on connect and on each change ({"mode":
    // "auto"|"awake"|"calm", "calm": <calm right now>}, {} = mbp13 not
    // reporting), and mode lines back. No polling, no process per click.
    property var calm: null
    Socket {
        id: calmSock
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/companion/calm.sock"
        connected: card.open
        parser: SplitParser {
            onRead: data => {
                try {
                    const s = JSON.parse(data);
                    card.calm = s.mode ? s : null;
                } catch (e) {}
            }
        }
        onConnectedChanged: if (!connected) card.calm = null
    }
    // eye: keep the card awake; moon: calm now. A lit button goes back to auto.
    function setCalm(name) {
        if (!calmSock.connected) return;
        const m = card.calm && card.calm.mode === name ? "auto" : name;
        calmSock.write(m + "\n");
        calmSock.flush();
        card.calm = Object.assign({}, card.calm, { mode: m });   // until mbp13 confirms
    }

    HudPanel {
        anchors.fill: parent
        cutTL: true; cutTR: false; cutBL: false; cutBR: true
        cut: 10
        edge: Theme.cyan
        glow: 10
    }
    Rectangle {   // pink underglow, like the mockup's box-shadow
        anchors.fill: parent
        z: -1
        color: "transparent"
        border.color: Qt.rgba(1, 0, 0.33, 0.25)
        border.width: 1
    }

    Column {
        id: body
        x: 18; y: 12
        width: parent.width - 2 * 18
        spacing: 8

        Item {   // heading: player | mbp13 calm chips
            width: parent.width
            height: 18
            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.dim2
                font.family: Theme.font
                font.pixelSize: 9
                font.letterSpacing: 1.5   // ControlPanel's Heading
                text: "NOW PLAYING" + (card.player && card.player.identity ? " · " + card.player.identity.toLowerCase() : "")
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                visible: card.calmShown
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    rightPadding: 4
                    color: Theme.dim2
                    font.family: Theme.font
                    font.pixelSize: 9
                    font.letterSpacing: 1.5
                    text: "MBP13"
                }
                Repeater {
                    model: ["awake", "calm"]
                    Chip {
                        required property string modelData
                        mini: true
                        label: modelData === "awake" ? "\uf06e" : "\uf186"
                        selected: card.calm !== null && card.calm.mode === modelData
                        // moon half-lit: auto mode has made the card calm by itself
                        running: modelData === "calm" && card.calm !== null
                            && card.calm.mode === "auto" && card.calm.calm === true
                        onClicked: card.setCalm(modelData)
                    }
                }
            }
        }

        Row {
            width: parent.width
            spacing: 12

            Rectangle {   // art (gradient fallback when no cover)
                width: 64; height: 64
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.pink }
                    GradientStop { position: 0.45; color: "#3a0021" }
                    GradientStop { position: 1; color: Theme.cyan }
                }
                Image {
                    anchors.fill: parent
                    source: card.player ? card.player.trackArtUrl : ""
                    sourceSize: Qt.size(128, 128)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: status === Image.Ready
                }
            }

            Column {
                width: parent.width - 64 - 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Text {
                    width: parent.width
                    text: card.player ? card.player.trackTitle : ""
                    textFormat: Text.PlainText
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 1
                    font.bold: true
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    text: card.player
                        ? card.player.trackArtist + (card.player.trackAlbum ? " · " + card.player.trackAlbum : "")
                        : ""
                    textFormat: Text.PlainText
                    color: Theme.purple
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                    elide: Text.ElideRight
                }
            }
        }

        // oscilloscope seek bar
        Canvas {
            id: scope
            width: parent.width
            height: 44
            readonly property real frac: card.player && card.player.length > 0
                ? Math.min(1, card.player.position / card.player.length) : 0
            property var zoneW: [1 / 3, 1 / 3, 1 / 3]   // smoothed section widths
            // The JS paint runs on the GUI thread; Threaded rasterises the
            // command list on the render thread instead.
            renderStrategy: Canvas.Threaded

            // Paint only while the card is open (closed it is invisible, but cava
            // frames and position ticks used to request a paint 30x a second),
            // and at most every 66 ms (~15 fps): cava sends ~30 frames a second.
            property bool pending: false
            function kick() {
                if (!card.open) return;
                if (throttle.running) { pending = true; return; }
                requestPaint();
                throttle.start();
            }
            Timer {
                id: throttle
                interval: 66
                onTriggered: if (scope.pending) { scope.pending = false; scope.requestPaint(); restart(); }
            }
            Connections {
                target: Media
                enabled: card.open
                function onLevelsChanged() { scope.kick(); }
            }
            Connections {
                target: card.player
                enabled: card.open
                function onPositionChanged() { scope.kick(); }
            }
            Connections {   // fresh frame as soon as the card opens
                target: card
                function onOpenChanged() { scope.kick(); }
            }
            onFracChanged: kick()

            onPaint: {
                const ctx = getContext("2d");
                const w = width, h = height, mid = h / 2;
                ctx.reset();
                ctx.clearRect(0, 0, w, h);
                ctx.strokeStyle = Theme.sel;
                ctx.lineWidth = 1;
                ctx.beginPath(); ctx.moveTo(0, mid); ctx.lineTo(w, mid); ctx.stroke();

                // After Effects "Audio Spectrum" look: one flat line, frequency
                // left to right (cava's 72 bars are log-spaced 50 Hz-10 kHz), a
                // dense zigzag whose height is that frequency's level. Squaring
                // the level keeps quiet bands flat so loud ones read as bursts.
                // Bass | mids | treble sections get wider while they're loud.
                const lv = Media.levels, n = lv.length;
                const level = f => {   // bar value at fractional index f, 0..1
                    const i = Math.floor(f), k = f - i;
                    return (lv[i] * (1 - k) + lv[Math.min(n - 1, i + 1)] * k) / 100;
                };
                const zones = [
                    // cava bars [a, b) (72 bars: 250 Hz ~ bar 22, 4 kHz ~ bar 60),
                    // zigzag wavelength px, line width
                    { a: 0,  b: 22, wl: 6,   lw: 1.8 },   // bass
                    { a: 22, b: 60, wl: 4.5, lw: 1.4 },   // mids
                    { a: 60, b: 72, wl: 3,   lw: 1.1 },   // treble
                ];
                // width follows loudness: weight = 1 + 2 * section energy, eased
                const weights = zones.map(z => {
                    if (!n) return 1;
                    let s = 0;
                    for (let i = z.a; i < Math.min(z.b, n); i++) s += lv[i];
                    return 1 + 2 * s / ((Math.min(z.b, n) - z.a) * 100);
                });
                const total = weights.reduce((a, b) => a + b, 0);
                zoneW = zoneW.map((v, i) => v + (weights[i] / total - v) * 0.25);
                const headX = frac * w;
                let x0 = 0, phase = 0;
                zones.forEach((z, zi) => {
                    const zw = zoneW[zi] * w;
                    const last = Math.min(z.b, n) - 1;
                    z.pts = [];
                    // 2 px steps where the zigzag is wide enough (bass, 6 px
                    // wavelength); finer ones would alias, so they stay at 1 px
                    const step = Math.max(1, Math.floor(z.wl / 3));
                    for (let dx = 0; dx <= zw; dx += step) {
                        const u = dx / zw;
                        const e = n ? level(z.a + u * (last - z.a)) : 0.05;
                        phase += step * 2 * Math.PI / z.wl;
                        z.pts.push([x0 + dx, mid + Math.sin(phase) * e * e * (mid - 1)]);
                    }
                    x0 += zw;
                });
                // played part: filled under the wave
                ctx.save();
                ctx.beginPath(); ctx.rect(0, 0, headX, h); ctx.clip();
                ctx.fillStyle = Qt.rgba(0, 1, 0.78, 0.25);
                ctx.beginPath(); ctx.moveTo(0, mid);
                for (const z of zones) for (const p of z.pts) ctx.lineTo(p[0], p[1]);
                ctx.lineTo(w, mid); ctx.closePath(); ctx.fill();
                ctx.restore();
                // traces
                ctx.strokeStyle = Theme.cyan;
                let prev = null;   // start each section where the last one ended
                for (const z of zones) {
                    ctx.lineWidth = z.lw;
                    ctx.beginPath();
                    if (prev) ctx.moveTo(prev[0], prev[1]);
                    z.pts.forEach((p, i) => i || prev ? ctx.lineTo(p[0], p[1]) : ctx.moveTo(p[0], p[1]));
                    ctx.stroke();
                    prev = z.pts[z.pts.length - 1];
                }
                // head
                ctx.strokeStyle = Theme.pink;
                ctx.lineWidth = 1.5;
                ctx.beginPath(); ctx.moveTo(headX, 0); ctx.lineTo(headX, h); ctx.stroke();
            }

            TapHandler {
                onTapped: (pt, button) => {
                    const p = card.player;
                    if (p && p.canSeek && p.length > 0) p.position = pt.position.x / scope.width * p.length;
                }
            }
        }

        Item {   // time (left) + transport (right)
            width: parent.width
            height: 18
            NeonText {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: card.player ? Media.fmt(card.player.position) + " / " + Media.fmt(card.player.length) : ""
                color: Theme.yellow
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
                font.letterSpacing: 0.5
                glow: 0.6
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Repeater {
                    // op strings, not closures: JS functions do not survive the
                    // JS array → QVariant conversion a Repeater model goes through
                    model: ["prev", "toggle", "next", "shuffle"]
                    Text {
                        required property string modelData
                        readonly property bool on: modelData === "shuffle" && card.player ? card.player.shuffle : false
                        // greyed when the player can't do it (shuffle is unsupported on some; next/prev at the ends)
                        readonly property bool can: {
                            const p = card.player;
                            if (!p) return false;
                            switch (modelData) {
                            case "prev":    return p.canGoPrevious;
                            case "next":    return p.canGoNext;
                            case "shuffle": return p.shuffleSupported;
                            default:        return p.canTogglePlaying;
                            }
                        }
                        text: modelData === "prev" ? "[⏮]"
                            : modelData === "next" ? "[⏭]"
                            : modelData === "shuffle" ? "[⇄]"
                            : (card.player && card.player.isPlaying ? "[⏸]" : "[⏵]")
                        color: !can ? Theme.sel : on ? Theme.yellow : (bh.hovered ? Theme.fg : Theme.cyan)
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                        HoverHandler { id: bh }
                        TapHandler {
                            onTapped: {
                                const p = card.player;
                                if (!p || !can) return;
                                if (modelData === "prev") p.previous();
                                else if (modelData === "next") p.next();
                                else if (modelData === "shuffle") p.shuffle = !p.shuffle;
                                else p.togglePlaying();
                            }
                        }
                    }
                }
            }
        }
    }
}
