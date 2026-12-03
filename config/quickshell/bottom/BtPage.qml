import QtQuick
import Quickshell
import Quickshell.Bluetooth
import "services"

// The control panel's Bluetooth page: the radio, the paired devices (a click
// connects or disconnects; battery when the device reports one) and, while
// scanning, the devices nearby. The on/off chips run the same toggle_bluetooth
// script the top bar's icon used to (it also pauses music playing through a
// Bluetooth speaker and brings the preferred device back on power-on).
//
// Pairing from here only works for devices that need no code: nothing on this
// laptop answers BlueZ's passkey requests, so a keyboard that wants a number
// typed still goes through bluetoothctl. No "forget" here on purpose.
Column {
    id: page
    property bool active: false      // panel open and on this page
    property int labelW: 140
    property int barW: 180
    property real rowW: labelW + barW + 100   // list rows; the panel passes its other pages' width
    spacing: 10

    component Heading: Text {
        color: Theme.dim2
        font.family: Theme.font
        font.pixelSize: 9
        font.letterSpacing: 1.5
    }

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: adapter !== null && adapter.enabled
    readonly property bool scanning: on && adapter.discovering
    readonly property var paired: Bluetooth.devices.values.filter(d => d.paired || d.connected)
        .sort((a, b) => (b.connected ? 1 : 0) - (a.connected ? 1 : 0) || (a.name < b.name ? -1 : 1))
    readonly property var nearby: !scanning ? [] : Bluetooth.devices.values.filter(d => !d.paired && !d.connected && d.deviceName !== "")
        .sort((a, b) => a.name < b.name ? -1 : 1)
    property var pairDev: null       // device being paired from the nearby list
    property string failAddr: ""     // last one whose pairing did not go through

    function glyphOf(d) {
        const i = d.icon || "";
        return /headset|headphone|audio/.test(i) ? "\u{f02cb}" : /keyboard/.test(i) ? "\u{f030c}"
             : /mouse/.test(i) ? "\u{f037d}" : /phone/.test(i) ? "\u{f011c}" : /computer/.test(i) ? "\u{f0322}"
             : /gaming/.test(i) ? "\u{f0297}" : "\u{f00af}";
    }
    function toggle() { Niri.spawn([Quickshell.env("HOME") + "/.local/bin/toggle_bluetooth"]); }   // ~/.local/bin is not on niri's PATH
    function scan(want) {
        if (!adapter || !on) return;
        adapter.discovering = want;
        if (want) scanStop.restart(); else scanStop.stop();
    }
    function pair(d) { failAddr = ""; pairDev = d; d.pair(); }

    onActiveChanged: if (!active && scanning) scan(false)
    Component.onDestruction: if (scanning) adapter.discovering = false
    Timer { id: scanStop; interval: 30000; onTriggered: page.scan(false) }
    Connections {
        target: page.pairDev
        function onPairedChanged() {
            const d = page.pairDev;
            if (d && d.paired) { d.trusted = true; d.connect(); page.pairDev = null; }
        }
        function onPairingChanged() {
            const d = page.pairDev;
            if (d && !d.pairing && !d.paired) { page.failAddr = d.address; page.pairDev = null; }
        }
    }

    Grid {
        columns: 3
        columnSpacing: 14
        rowSpacing: 10
        verticalItemAlignment: Grid.AlignVCenter

        Column {
            width: page.labelW
            spacing: 2
            Heading { text: "BLUETOOTH · " + (page.adapter === null ? "none" : page.on ? "on" : "off") }
            Text {
                readonly property int n: page.paired.filter(d => d.connected).length
                text: !page.on ? "radio off" : n + " connected"
                color: Theme.sel
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }
        }
        Row {
            width: page.barW
            spacing: 2
            Chip { label: "on"; mini: true; selected: page.on; disabled: page.adapter === null; onClicked: if (!page.on) page.toggle() }
            Chip { label: "off"; mini: true; selected: !page.on; disabled: page.adapter === null; onClicked: if (page.on) page.toggle() }
        }
        Item { width: 1; height: 1 }
    }

    Column {
        spacing: 4
        Item {
            width: page.rowW; height: 22
            Heading { anchors.verticalCenter: parent.verticalCenter; text: "DEVICES" + (page.paired.length ? "" : " \u00b7 none paired") }
            Row {
                anchors.right: parent.right
                spacing: 2
                Chip { label: page.scanning ? "scanning…" : "scan"; mini: true; selected: page.scanning; disabled: !page.on; onClicked: page.scan(!page.scanning) }
                Chip { label: "bluetoothctl"; mini: true; onClicked: Niri.spawn(["kitty", "-e", "bluetoothctl"]) }
            }
        }
        ListView {
            id: list
            width: page.rowW
            height: Math.min(count, page.scanning || page.failAddr !== "" ? 2 : 5) * 22   // the bar's layer surface is 300 px tall
            clip: true
            interactive: true
            boundsBehavior: Flickable.StopAtBounds
            model: page.paired
            delegate: PanelRow {
                required property var modelData
                readonly property bool busy: modelData.state === BluetoothDeviceState.Connecting || modelData.state === BluetoothDeviceState.Disconnecting
                readonly property int pct: modelData.batteryAvailable ? Math.round(modelData.battery * 100) : -1
                width: list.width
                disabled: !page.on
                glyph: page.glyphOf(modelData)
                name: modelData.name
                strong: modelData.connected
                extra: modelData.connected && pct >= 0 ? "\u{f0079} " + pct + "%" : ""
                extraColor: pct >= 0 && pct <= 15 ? Theme.alert : pct >= 0 && pct <= 30 ? Theme.yellow : Theme.dim2
                note: modelData.state === BluetoothDeviceState.Connecting ? "connecting…"
                    : modelData.state === BluetoothDeviceState.Disconnecting ? "leaving…"
                    : modelData.connected ? "connected" : ""
                action: busy ? "" : modelData.connected ? "disconnect" : "connect"
                onClicked: { if (busy) return; if (modelData.connected) modelData.disconnect(); else modelData.connect(); }
            }
        }
    }

    Column {
        visible: page.scanning || page.failAddr !== ""
        spacing: 4
        Heading {
            text: "NEARBY" + (page.failAddr !== "" ? " \u00b7 pairing did not finish: a device that asks for a code needs bluetoothctl"
                              : page.nearby.length ? "" : page.scanning ? " \u00b7 looking\u2026" : "")
            color: page.failAddr !== "" ? Theme.yellow : Theme.dim2
        }
        ListView {
            id: near
            width: page.rowW
            height: Math.min(count, 3) * 22
            clip: true
            interactive: true
            boundsBehavior: Flickable.StopAtBounds
            model: page.nearby
            delegate: PanelRow {
                required property var modelData
                width: near.width
                glyph: page.glyphOf(modelData)
                name: modelData.name
                note: modelData.pairing ? "pairing…" : page.failAddr === modelData.address ? "needs a code" : ""
                action: modelData.pairing ? "cancel" : "pair"
                onClicked: modelData.pairing ? modelData.cancelPair() : page.pair(modelData)
            }
        }
    }
}
