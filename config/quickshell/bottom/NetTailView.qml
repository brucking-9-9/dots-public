import QtQuick
import "services"

// The tailnet section of the internet page, opened (NetPage owns the state
// and polls `tailscale status --json`). This machine's name and address, the
// other devices, on/off and the exit node. Changes go through
// NetPage.tailnet → `tailnet-set`, which asks sudo (Touch ID) each time.
Column {
    id: view
    property var page
    spacing: 4
    readonly property bool on: page.tsState === "Running"

    function ago(iso) {
        const t = Date.parse(iso);
        if (!t || t < 1e11) return "";
        const m = Math.max(0, Math.round((Date.now() - t) / 60000));
        return m < 60 ? m + " min ago" : m < 2880 ? Math.round(m / 60) + " h ago" : Math.round(m / 1440) + " d ago";
    }

    Item {
        width: page.rowW; height: 22
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "TAILNET · " + (view.on ? "on" : page.tsState === "" ? "—" : "off") + "  \u{f0143}"
            color: hh.hovered ? Theme.cyan : Theme.dim2
            font.family: Theme.font; font.pixelSize: 9; font.letterSpacing: 1.5
            HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: page.toggle("tail") }
        }
        Text {
            x: page.labelW + 14
            anchors.verticalCenter: parent.verticalCenter
            text: page.tsBusy !== "" ? page.tsBusy : page.tsError !== "" ? page.tsError : page.tsSelf + "  " + page.tsIp
            color: page.tsBusy !== "" ? Theme.yellow : page.tsError !== "" ? Theme.alert : Theme.dim2
            width: parent.width - x - chips.width - 8; elide: Text.ElideRight
            font.family: Theme.font; font.pixelSize: Theme.fontSize - 1
        }
        Row {
            id: chips
            anchors.right: parent.right
            spacing: 2
            Chip { visible: page.tsExit !== ""; label: "no exit node"; mini: true; disabled: page.tsBusy !== ""; onClicked: page.tailnet(["exit", ""]) }
            Chip { label: "on"; mini: true; selected: view.on; disabled: page.tsBusy !== "" || page.tsState === ""; onClicked: if (!view.on) page.tailnet(["up"]) }
            Chip { label: "off"; mini: true; selected: !view.on && page.tsState !== ""; disabled: page.tsBusy !== "" || page.tsState === ""; onClicked: if (view.on) page.tailnet(["down"]) }
        }
    }
    ListView {
        id: list
        width: page.rowW
        height: Math.min(Math.max(count, 1), 5) * 22
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: page.tsPeers
        delegate: PanelRow {
            required property var modelData
            readonly property bool canExit: view.on && modelData.option && modelData.online && page.tsBusy === ""
            width: list.width
            opacity: modelData.online ? 1 : 0.55
            glyph: /android|ios/i.test(modelData.os) ? "\u{f011c}" : "\u{f0322}"
            name: modelData.name
            strong: modelData.exit
            extra: modelData.ip + (modelData.online && view.on ? (modelData.direct ? "  direct" : modelData.relay !== "" ? "  relay " + modelData.relay : "") : "")
            note: modelData.exit ? "exit node" : modelData.online ? "online" : (view.ago(modelData.seen) || "offline")
            action: modelData.exit ? "stop using" : canExit ? "use as exit node" : ""
            onClicked: { if (modelData.exit) page.tailnet(["exit", ""]); else if (canExit) page.tailnet(["exit", modelData.name]); }
        }
    }
    Text {
        text: "each change asks for Touch ID · the school-wifi hook sets the exit node again on its own"
        color: Theme.sel
        font.family: Theme.font; font.pixelSize: 9
    }
}
