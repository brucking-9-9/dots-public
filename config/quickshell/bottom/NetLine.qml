import QtQuick

// A "KEY  value" line in the internet page's connection details.
Row {
    id: line
    property string k: ""
    property string v: ""
    property color c: Theme.fg
    property real vw: 150
    spacing: 6
    Text { width: 58; text: line.k; color: Theme.dim2; font.family: Theme.font; font.pixelSize: 9; font.letterSpacing: 1; anchors.baseline: val.baseline }
    Text { id: val; width: line.vw; elide: Text.ElideMiddle; text: line.v; color: line.c; font.family: Theme.font; font.pixelSize: Theme.fontSize - 1 }
}
