import QtQuick
import Quickshell
import Quickshell.Wayland
import "services"

// nixos-rebuild strip, one per screen: a thin panel that slides down from the
// top edge once sudo has authenticated (the Switch service sees the first log
// line), shows the latest build line, and slides back up 3 s after a good
// switch. A failed one stays until clicked; the click opens the full log.
// Hovering unfolds it to the last 10 lines. Only the strip itself takes
// input (the window is sized for the unfolded strip).
// A preview run (the bar's click) slides down with the user-side build, then
// stays unfolded on what the new system changes (kernel, services, packages)
// with Switch / Cancel chips; Switch goes on into sudo with that build.
PanelWindow {
    id: win
    required property var modelData
    screen: modelData

    readonly property int pad: 16   // glow room on the open sides
    readonly property bool active: Switch.state !== "idle"
    readonly property bool failed: Switch.state === "failed"
    property bool shown: false
    property real reveal: 0
    property int elapsed: 0
    readonly property bool previewing: Switch.state === "preview"
    readonly property bool more: (hover.hovered || previewing) && shown
    readonly property int lineH: Theme.fontSize + 5

    // unfolded rows under the header: the earlier log lines, newest first, or
    // what the preview changes (as many as the window has room for)
    readonly property var rows: previewing ? previewRows() : Switch.lines.slice(0, -1).reverse()
    function previewRows() {
        const p = Switch.preview;
        const r = [];
        if (p.kernel !== "") r.push({ t: "kernel " + p.kernel + " · reboot to run it", c: Theme.yellow });
        if (p.units > 0) r.push({ t: p.units + (p.units === 1 ? " service restarts · " : " services restart · ")
            + p.unitNames.map(u => u.replace(/\.service$/, "")).join(" "), c: Theme.purple });
        const room = 10 - r.length;
        const ch = p.changes.length > room ? p.changes.slice(0, room - 1) : p.changes;
        for (const l of ch) r.push({ t: l, c: Theme.dim2 });
        if (ch.length < p.changes.length) r.push({ t: "+ " + (p.changes.length - ch.length) + " more · the full list: cat $XDG_RUNTIME_DIR/nixos-switch/preview", c: Theme.dim });
        return r;
    }
    readonly property string summary: {
        const p = Switch.preview;
        if (p.same) return "nothing changes · this is the running system";
        const n = p.changes.length;
        return n + (n === 1 ? " package changes" : " packages change")
            + (p.size !== null ? " · " + (p.size >= 0 ? "+" : "") + p.size + " MiB" : "");
    }

    anchors { top: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    implicitWidth: 620 + 2 * pad
    implicitHeight: 26 + 10 * lineH + 12 + pad
    visible: shown
    WlrLayershell.namespace: "qs-switch"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region { item: body }

    onActiveChanged: {
        if (active) { shown = true; reveal = 1; }
        else reveal = 0;
    }
    Component.onCompleted: if (active) { shown = true; reveal = 1; }
    onRevealChanged: if (reveal === 0 && !active) shown = false
    Behavior on reveal { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

    Timer {   // good switch: hold the result, then slide away
        running: Switch.state === "ok"
        interval: 3000
        onTriggered: Switch.dismiss()
    }
    Timer {
        running: Switch.state === "running"
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: win.elapsed = Switch.startedAt > 0 ? Math.round((Date.now() - Switch.startedAt) / 1000) : 0
    }

    readonly property color tone: Switch.state === "ok" ? Theme.green : failed ? Theme.alert : Theme.cyan

    Item {
        id: body
        x: win.pad
        width: parent.width - 2 * win.pad
        height: win.more ? 26 + Math.max(1, win.rows.length) * win.lineH + 12 : 26
        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        clip: true
        HoverHandler { id: hover }
        // slides down from behind the top edge
        y: -height + win.reveal * height
        opacity: win.reveal

        HudPanel {   // flipped so the cut corners and trim face down, away from the edge
            anchors.fill: parent
            rotation: 180
            cutTL: true; cutTR: true; cutBL: false; cutBR: false
            cut: 8
            soft: false   // the halo layer doesn't follow the hover resize well
            fill: Qt.alpha(Theme.bg, 0.94)
            edge: win.tone
            edgeWidth: 1.2
            glow: 1.6
        }

        Item { id: head; width: parent.width; height: 26 }
        NeonText {
            id: icon
            x: 14
            anchors.verticalCenter: head.verticalCenter
            text: "\u{f1105}"
            color: win.tone
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 2
            glow: 0.6
            RotationAnimation on rotation {   // spins while building, settles upright after
                running: Switch.state === "running"
                loops: Animation.Infinite
                from: 0; to: 360
                duration: 2400
                onRunningChanged: if (!running) icon.rotation = 0
            }
        }
        Text {
            anchors.left: icon.right
            anchors.leftMargin: 10
            anchors.right: win.previewing ? chips.left : timeLabel.left
            anchors.rightMargin: 10
            anchors.verticalCenter: head.verticalCenter
            text: Switch.state === "ok" ? "switch ok"
                : win.failed ? "switch failed · " + Switch.line
                : win.previewing ? win.summary
                : Switch.phase === "build" ? "building · " + Switch.line
                : Switch.line !== "" ? Switch.line
                : Switch.phase === "switch" ? "sudo · waiting for Touch ID" : ""
            color: Switch.state === "running" ? Theme.dim2 : win.tone
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
            font.bold: Switch.state !== "running"
            elide: Text.ElideMiddle
        }
        Text {
            id: timeLabel
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: head.verticalCenter
            visible: !win.previewing
            text: win.failed ? "click for log" : win.elapsed + "s"
            color: Theme.dim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
        }

        Row {   // preview: Switch goes on into sudo with the build, Cancel ends the run clean
            id: chips
            visible: win.previewing
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: head.verticalCenter
            spacing: 6
            Repeater {
                model: [{ text: "switch", go: true }, { text: "cancel", go: false }]
                Rectangle {
                    id: chip
                    required property var modelData
                    readonly property color c: modelData.go ? Theme.cyan : Theme.dim2
                    width: chipTxt.implicitWidth + 16
                    height: 18
                    color: ch.hovered ? Qt.alpha(c, 0.18) : "transparent"
                    border.color: c
                    border.width: 1
                    Text {
                        id: chipTxt
                        anchors.centerIn: parent
                        text: chip.modelData.text
                        color: ch.hovered ? Theme.fg : chip.c
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                    }
                    HoverHandler { id: ch }
                    TapHandler { onTapped: chip.modelData.go ? Switch.go() : Switch.cancel() }
                }
            }
        }

        Column {   // earlier lines, newest first under the header (which shows the newest); or the preview
            x: 40
            y: 26
            width: parent.width - 54
            opacity: win.more ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            Repeater {
                model: win.rows
                Text {
                    required property var modelData
                    width: parent.width
                    height: win.lineH
                    verticalAlignment: Text.AlignVCenter
                    text: typeof modelData === "string" ? modelData : modelData.t
                    color: typeof modelData === "string" ? Theme.dim : modelData.c
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 2
                    elide: Text.ElideMiddle
                }
            }
        }

        TapHandler {
            enabled: win.failed
            onTapped: Switch.openLog()
        }
    }
}
