import QtQuick

// One line of a list in the control panel's internet and Bluetooth pages:
// glyph, name (elided), a small extra (lock, battery) and a note on the right
// that changes to what a click would do while the row is hovered.
Item {
    id: row
    property string glyph: ""
    property color glyphColor: Theme.dim2
    property string name: ""
    property string extra: ""            // after the name: lock mark, battery
    property color extraColor: Theme.dim2
    property string note: ""             // right edge: connected, saved, connecting…
    property string action: ""           // replaces the note while hovered
    property bool strong: false          // the connected one
    property bool disabled: false
    property string second: ""           // a second, separate action shown while hovered (forget)
    property color secondColor: Theme.dim2
    signal clicked()
    signal secondClicked()

    readonly property bool hot: hover.hovered && !disabled
    implicitHeight: 22
    opacity: disabled ? 0.45 : 1

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: 1
        border.color: row.hot ? Theme.cyan : "transparent"
    }
    NeonText {
        id: g
        x: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 18
        text: row.glyph
        color: row.strong ? Theme.cyan : row.glyphColor
        font.family: Theme.font
        font.pixelSize: 14
        glow: row.strong ? 0.6 : 0
    }
    NeonText {
        id: n
        x: 30
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, row.width - 30 - noteT.width - ex.width - 26 - (sec.visible ? sec.width + 14 : 0))
        clip: true
        text: row.name
        color: row.hot || row.strong ? Theme.fg : Theme.dim2
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        glow: row.strong ? 0.5 : 0
        horizontalAlignment: Text.AlignLeft
    }
    Text {
        id: ex
        x: n.x + n.width + 8
        anchors.verticalCenter: parent.verticalCenter
        text: row.extra
        color: row.extraColor
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }
    Text {
        id: noteT
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: row.hot && row.action !== "" ? row.action : row.note
        color: row.hot ? Theme.cyan : row.strong ? Theme.fg : Theme.sel
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
        font.letterSpacing: 0.5
    }
    HoverHandler { id: hover; enabled: !row.disabled; cursorShape: Qt.PointingHandCursor }
    TapHandler { enabled: !row.disabled; onTapped: row.clicked() }
    Text {   // above the row's own tap handler, so a click here is only the second action
        id: sec
        visible: row.hot && row.second !== ""
        anchors.right: noteT.left
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        text: row.second
        color: sh.hovered ? Theme.fg : row.secondColor
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
        font.letterSpacing: 0.5
        HoverHandler { id: sh }
        TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: row.secondClicked() }
    }
}
