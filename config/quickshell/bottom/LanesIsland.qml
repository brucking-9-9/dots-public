import QtQuick
import "services"

// Lanes island (Bar.qml, left of the Extra island; mini only, like it):
// how many review/feature branches on mbp13 have commits ready to apply, from
// mbp13's agents board over the companion link (services/Lanes.qml). The
// morning glance before opening any report; the board's Ready section on
// mbp13 has the report text. Hover: the lane names. Right-click: read again.
// Bar.qml keeps it up while Lanes.attention (a lane ready, or commits without
// a report) and tucks it below the edge otherwise, hover brings it back.
//
//   <branch> 6 ready  +1                ready (cyan), with commits but no report yet (purple)
//   <branch> <check>                    nothing to apply (tucked below the edge until hovered)
//   ... config-mbp13 4 · nixin 4 · ...  hovered: the ready lanes and their commits
Item {
    id: island
    readonly property bool hovered: hover.hovered
    implicitWidth: row.implicitWidth
    implicitHeight: Theme.panelH

    HoverHandler { id: hover }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: Lanes.refresh() }

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10

        NeonText {
            anchors.verticalCenter: parent.verticalCenter
            text: "\ue725"
            color: island.hovered ? Theme.fg : Lanes.ready.length ? Theme.cyan : Theme.dim2
            font.family: Theme.font
            font.pixelSize: 16
            glow: island.hovered ? 0.9 : Lanes.ready.length ? 0.4 : 0
        }
        NeonText {   // branches with commits and a report
            visible: Lanes.ready.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: Lanes.ready.length + " ready"
            color: Theme.cyan
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            glow: 0.6
        }
        NeonText {   // commits, report not written yet
            visible: Lanes.commits > 0
            anchors.verticalCenter: parent.verticalCenter
            text: "+" + Lanes.commits
            color: Theme.purple
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            glow: 0.4
        }
        NeonText {   // nothing to apply
            visible: Lanes.idle
            anchors.verticalCenter: parent.verticalCenter
            text: "\uf00c"
            color: Theme.dim2
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            glow: 0
        }
        NeonText {   // hovered: which ones
            visible: island.hovered && Lanes.ready.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: Lanes.ready.slice(0, 4).map(e => e.name + " " + e.commits).join("  \u00b7  ")
                + (Lanes.ready.length > 4 ? "  +" + (Lanes.ready.length - 4) : "")
            color: Theme.dim2
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            glow: 0
        }
    }
}
