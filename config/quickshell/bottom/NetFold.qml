import QtQuick

// A folded section of the internet page: one clickable line, title and a
// short value, that opens the section.
Item {
    id: fold
    property string title: ""
    property string value: ""
    property int labelW: 140
    signal clicked()
    height: 20
    Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: fh.hovered ? Theme.cyan : "transparent" }
    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: fold.title; color: fh.hovered ? Theme.cyan : Theme.dim2
        font.family: Theme.font; font.pixelSize: 9; font.letterSpacing: 1.5
    }
    Text {
        x: fold.labelW + 14; anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x - 24; elide: Text.ElideRight
        text: fold.value; color: fh.hovered ? Theme.fg : Theme.dim2
        font.family: Theme.font; font.pixelSize: Theme.fontSize - 1
    }
    Text {
        anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
        text: "\u{f0140}"; color: fh.hovered ? Theme.cyan : Theme.sel
        font.family: Theme.font; font.pixelSize: 13
    }
    HoverHandler { id: fh; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: fold.clicked() }
}
