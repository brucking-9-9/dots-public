import QtQuick
import Quickshell.Services.Pipewire
import "services"

// One PipeWire node on the control panel's sound page: a device or an app's
// stream. Glyph (click mutes), name, a volume line (drag or scroll, 0-100 %)
// and the percent. Devices can be clicked by name to become the default; the
// default one is `strong`. The row binds its own node: without a tracker the
// volume neither reads nor writes.
Item {
    id: row
    property var node: null
    property string name: ""
    property string glyph: "\u{f057e}"
    property string mutedGlyph: "\u{f0581}"
    property bool strong: false          // the default device
    property bool pickable: false        // clicking the name makes it the default
    property color tint: Theme.cyan
    signal picked()

    PwObjectTracker { objects: row.node ? [row.node] : [] }
    readonly property bool ok: node !== null && node.audio !== null
    readonly property bool muted: ok && node.audio.muted
    readonly property real vol: ok ? Math.max(0, Math.min(1, node.audio.volume)) : 0
    function set(f) { if (ok) node.audio.volume = Math.max(0, Math.min(1, f)); }

    readonly property int nameW: 150
    implicitHeight: 22
    opacity: ok ? 1 : 0.45

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: 1
        border.color: nameHover.hovered && row.pickable && !row.strong ? Theme.cyan : "transparent"
    }
    NeonText {
        x: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 18
        text: row.muted ? row.mutedGlyph : row.glyph
        color: row.muted ? Theme.alert : glyphHover.hovered ? Theme.fg : row.strong ? row.tint : Theme.dim2
        font.family: Theme.font
        font.pixelSize: 14
        glow: row.strong && !row.muted ? 0.6 : 0
        HoverHandler { id: glyphHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: if (row.ok) row.node.audio.muted = !row.node.audio.muted }
    }
    Item {
        x: 30
        width: row.nameW
        height: parent.height
        clip: true
        NeonText {
            anchors.verticalCenter: parent.verticalCenter
            text: row.name
            color: row.strong || nameHover.hovered ? Theme.fg : Theme.dim2
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            glow: row.strong ? 0.5 : 0
        }
        HoverHandler { id: nameHover; enabled: row.pickable; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: row.pickable; onTapped: row.picked() }
    }
    Item {   // volume line
        id: bar
        x: 30 + row.nameW + 12
        width: row.width - x - 50
        height: parent.height
        opacity: row.muted ? 0.4 : 1
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 2
            color: Theme.sel
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(2, parent.width * row.vol); height: 2
            color: row.strong ? row.tint : Theme.dim2
        }
        Rectangle {
            visible: row.strong
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(2, parent.width * row.vol); height: 8; radius: 4
            color: row.tint
            opacity: 0.18
        }
        Rectangle {   // tick handle
            x: Math.round(parent.width * row.vol) - 1
            anchors.verticalCenter: parent.verticalCenter
            width: 2; height: ma.pressed || ma.containsMouse ? 14 : 10
            color: ma.containsMouse ? Theme.fg : row.strong ? row.tint : Theme.dim2
            Behavior on height { NumberAnimation { duration: 120 } }
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            enabled: row.ok
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: mouse => row.set(mouse.x / width)
            onPositionChanged: mouse => { if (pressed) row.set(mouse.x / width); }
        }
    }
    Text {
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: !row.ok ? "—" : row.muted ? "mute" : Math.round(row.vol * 100) + "%"
        color: row.muted ? Theme.alert : row.strong ? Theme.fg : Theme.dim2
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
        font.letterSpacing: 0.5
    }
    // scroll anywhere on the row: 5 % a notch, snapped to the 5 % grid
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real acc: 0
        onWheel: ev => {
            acc += Audio.wheelNotches(ev);
            const n = acc > 0 ? Math.floor(acc) : Math.ceil(acc);
            if (n === 0) return;
            acc -= n;
            row.set(Math.round(row.vol * 20 + n) / 20);
        }
    }
}
