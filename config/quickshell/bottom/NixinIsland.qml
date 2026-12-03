import QtQuick
import "services"

// nixin island (Bar.qml, left of the sys island; mini only, like the media
// island): what an apply would bring in (unapplied commits and changed or
// untracked files in the workspace, `nixin status` .pending, counted apart)
// and how many installed packages have a newer version (the daily
// `nixin outdated`), from services/Nixin.qml.
// Click: nixin-gui. Right-click: check both again now. Middle-click, when a
// switch is due ("!"): the bar's switch with its preview (SwitchHud). Only
// then: workspace commits need a pull into /etc/nixos and an outdated lock a
// flake update first, so a switch alone would show "nothing changes".
// Bar.qml keeps it up while Nixin.attention (anything but the all-clear line)
// and tucks it below the edge otherwise, hover brings it back.
//
//   <nix> <commit> 2  ±3  <pkg-up> 57  commits ("!" = switch due) and files (purple),
//                                      outdated (yellow when the kernel moves too)
//   <nix> <check>                      nothing pending, nothing outdated
Item {
    id: island
    readonly property bool hovered: hover.hovered
    implicitWidth: row.implicitWidth
    implicitHeight: Theme.panelH

    HoverHandler { id: hover }
    TapHandler { acceptedButtons: Qt.LeftButton; onTapped: Nixin.openGui() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: Nixin.refresh() }
    TapHandler {
        acceptedButtons: Qt.MiddleButton
        enabled: Nixin.switchDue && Switch.state === "idle"
        onTapped: Switch.start(false)
    }

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10

        NeonText {
            anchors.verticalCenter: parent.verticalCenter
            text: "\uf313"
            color: island.hovered ? Theme.fg : Theme.cyan
            font.family: Theme.font
            font.pixelSize: 16
            glow: island.hovered ? 0.9 : 0.4
        }
        NeonText {   // unapplied commits; "!" when the running system is not the authoritative build
            visible: Nixin.commits > 0 || Nixin.switchDue
            anchors.verticalCenter: parent.verticalCenter
            text: "\uf417 " + Nixin.commits + (Nixin.switchDue ? "!" : "")
            color: Theme.purple
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            glow: 0.6
        }
        NeonText {   // changed + untracked files in the workspace
            visible: Nixin.files > 0
            anchors.verticalCenter: parent.verticalCenter
            text: "\u00b1" + Nixin.files
            color: Theme.purple
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            glow: 0.6
        }
        NeonText {   // packages with a newer version
            visible: Nixin.outdated > 0
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{f03d5} " + Nixin.outdated
            color: Nixin.kernelTo !== "" ? Theme.yellow : Theme.dim2
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            glow: Nixin.kernelTo !== "" ? 0.5 : 0
        }
        NeonText {   // all clear
            visible: Nixin.commits === 0 && Nixin.files === 0 && !Nixin.switchDue && Nixin.outdated === 0
            anchors.verticalCenter: parent.verticalCenter
            text: "\uf00c"
            color: Theme.dim2
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            glow: 0
        }
        NeonText {   // a check failed (summary.json errors; the journal of nixin-outdated / nixin-status says why)
            visible: Nixin.errors.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: "\uf071"
            color: Theme.orange
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            glow: 0.5
        }
    }
}
