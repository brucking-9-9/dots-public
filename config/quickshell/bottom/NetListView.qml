import QtQuick
import Quickshell.Networking
import "services"

// The Wi-Fi networks of the internet page (NetPage owns the state). Short
// form in the overview: four rows. `full` (the section is open): more rows,
// signal / band / security on each, a rescan chip, "forget" on saved networks
// (NetPage.forget wants a second click) and, dimmed at the end, the saved
// networks that are not in range, which can only be forgotten.
Column {
    id: view
    property var page
    property bool full: false
    spacing: 4

    readonly property var rows: full ? page.nets.concat(page.absent.map(n => ({ absentName: n }))) : page.nets

    Item {
        width: page.rowW; height: 22
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "NETWORKS" + (page.rescanning ? " · scanning…" : page.nets.length ? "" : " · looking…") + "  " + (view.full ? "\u{f0143}" : "\u{f0140}")
            color: hh.hovered ? Theme.cyan : Theme.dim2
            font.family: Theme.font; font.pixelSize: 9; font.letterSpacing: 1.5
            HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: page.toggle("nets") }
        }
        Row {
            anchors.right: parent.right
            spacing: 2
            Chip { visible: view.full; label: "wifi off"; mini: true; onClicked: { page.closePw(); Net.setWifi(false); } }
            Chip { visible: view.full; label: "rescan"; mini: true; selected: page.rescanning; onClicked: page.rescan() }
            Chip { label: "nmtui"; mini: true; onClicked: Niri.spawn(["kitty", "-e", "nmtui"]) }
            Chip { label: "settings"; mini: true; onClicked: Niri.spawn(["nm-connection-editor"]) }
        }
    }
    ListView {
        id: list
        width: page.rowW
        // the bar's layer surface is short: the page has to stay inside it
        height: Math.min(count, (view.full ? 6 : 4) - (page.pwNet ? 1 : 0)) * 22
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: view.rows
        delegate: PanelRow {
            id: d
            required property var modelData
            readonly property bool gone: modelData.absentName !== undefined   // saved, not in range
            readonly property var inf: gone ? null : page.info[modelData.name]
            readonly property string nm: gone ? modelData.absentName : modelData.name
            width: list.width
            opacity: gone ? 0.55 : 1
            glyph: gone ? "\u{f092f}" : page.bars(modelData)
            name: nm
            strong: !gone && modelData.connected
            extra: gone ? "" : (view.full ? Math.round(page.level(modelData) * 100) + "%" + (inf ? "  " + inf.band + "  " + inf.sec : "") + "  " : "")
                              + (page.isOpen(modelData) ? "" : "\u{f033e}")
            note: gone ? "saved, not in range"
                : modelData.stateChanging ? (modelData.state === ConnectionState.Disconnecting ? "leaving…" : "joining…")
                : modelData.connected ? "connected"
                : page.failName === modelData.name ? page.failText
                : modelData.known ? "saved" : ""
            action: gone || modelData.stateChanging ? ""
                : modelData.connected ? "leave"
                : page.needsLogin(modelData) && !modelData.known ? "nmtui"
                : modelData.known || page.isOpen(modelData) ? "join" : "password"
            second: view.full && (gone || modelData.known) ? (page.armed === nm ? "sure?" : "forget") : ""
            secondColor: page.armed === nm ? Theme.alert : Theme.dim2
            onClicked: if (!gone) page.pick(modelData)
            onSecondClicked: page.forget(nm, gone ? null : modelData)
            Connections {
                target: d.gone ? null : d.modelData
                function onConnectionFailed(reason) { page.failed(d.modelData, reason); }
            }
        }
    }
}
