import QtQuick

// One device on the lighting page's desk map: an outline that fills from the
// left as far as the light is turned up. Scroll or drag across it to set the
// level, click to pick it (its options show beside the map).
Item {
    id: tile
    property string title: ""
    property string value: ""
    property real level: 0           // 0..1
    property color tint: Theme.cyan
    property bool selected: false
    property bool off: false         // unreachable / cannot be set: greyed, no input
    property bool stacked: true      // title above the value; false = on one line
    signal picked()
    signal stepped(int notches)      // wheel
    signal dragged(real f)           // 0..1 across the tile

    readonly property bool hot: area.containsMouse && !off
    readonly property real lit: off ? 0 : Math.max(0, Math.min(1, level))
    opacity: off ? 0.45 : 1

    Rectangle {   // the light itself
        x: 1; y: 1
        width: (parent.width - 2) * tile.lit
        height: parent.height - 2
        color: tile.tint
        opacity: 0.10 + 0.22 * tile.lit
        Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    }
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: 1
        border.color: tile.selected || tile.hot ? tile.tint
            : Qt.rgba(Theme.sel.r + (tile.tint.r - Theme.sel.r) * tile.lit * 0.6,
                      Theme.sel.g + (tile.tint.g - Theme.sel.g) * tile.lit * 0.6,
                      Theme.sel.b + (tile.tint.b - Theme.sel.b) * tile.lit * 0.6, 1)
    }
    Rectangle {   // picked: a notch on the corner
        visible: tile.selected
        width: 5; height: 5
        color: tile.tint
    }

    Text {
        id: name
        x: 8
        y: tile.stacked ? 6 : (parent.height - height) / 2
        text: tile.title
        color: Theme.dim2
        font.family: Theme.font
        font.pixelSize: 9
        font.letterSpacing: 1.5
    }
    NeonText {
        x: tile.stacked ? 8 : parent.width - width - 8
        y: tile.stacked ? parent.height - height - 5 : (parent.height - height) / 2
        text: tile.value
        color: tile.off ? Theme.sel : Theme.fg
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        glow: tile.off ? 0 : 0.2 + 0.6 * tile.lit
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: !tile.off
        cursorShape: Qt.PointingHandCursor
        property real downX: 0
        property bool moved: false
        property real acc: 0
        onPressed: m => { downX = m.x; moved = false; }
        onPositionChanged: m => {
            if (!pressed) return;
            if (!moved && Math.abs(m.x - downX) < 5) return;
            moved = true;
            tile.dragged(Math.max(0, Math.min(1, m.x / width)));
        }
        onReleased: if (!moved) tile.picked()
        onWheel: w => {
            acc += w.angleDelta.y;
            const n = acc > 0 ? Math.floor(acc / 120) : Math.ceil(acc / 120);
            if (n !== 0) { acc -= n * 120; tile.stepped(n); }
        }
    }
}
