import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import "services"

// The current connection of the internet page, opened: addresses and radio
// details on the left, a traffic graph of the last minute and reachability
// checks on the right. One bash round every 5 s (nmcli for the addresses and
// the access point, a ping to the gateway and one to 1.1.1.1) and the
// interface's byte counters once a second, all only while `live`.
Column {
    id: view
    property var page
    property bool live: false
    spacing: 4

    property var kv: ({})            // ip4, ip6, gw, dns, mac, bssid, chan, rate, sec
    property real pingGw: -1         // ms, -1 = no answer
    property real pingNet: -1
    property var down: []            // bytes/s, newest last, up to 60
    property var up: []
    property real rx0: -1
    property real tx0: -1
    property real rxTotal: 0
    property real txTotal: 0
    readonly property real peak: Math.max(1024, Math.max.apply(null, down.concat(up).concat([0])))

    onLiveChanged: { if (live) { rx0 = -1; down = []; up = []; probe.running = true; Networking.checkConnectivity(); } }

    Process {
        id: probe
        command: ["bash", "-c", `
i=$1; p=${page.sw}
echo @dev; nmcli -t -f GENERAL.HWADDR,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS device show "$i" 2>/dev/null
echo @ap; nmcli -t -f ACTIVE,BSSID,CHAN,RATE,SECURITY device wifi list --rescan no 2>/dev/null
gw=$(nmcli -g IP4.GATEWAY device show "$i" 2>/dev/null)
echo @gw; [ -n "$gw" ] && "$p"ping -n -c1 -W1 "$gw" 2>/dev/null
echo @net; "$p"ping -n -c1 -W1 1.1.1.1 2>/dev/null
:`, "probe", Net.iface]
        stdout: StdioCollector {
            onStreamFinished: {
                const o = { dns: [], ip6: [] }; let sec = "", gw = -1, net = -1;
                for (const line of text.split("\n")) {
                    if (line[0] === "@") { sec = line; continue; }
                    if (sec === "@dev") {
                        const f = view.page.fields(line), k = f[0], v = f.slice(1).join(":");
                        if (k === "GENERAL.HWADDR") o.mac = v;
                        else if (k.startsWith("IP4.ADDRESS") && !o.ip4) o.ip4 = v;
                        else if (k === "IP4.GATEWAY") o.gw = v;
                        else if (k.startsWith("IP4.DNS")) o.dns.push(v);
                        else if (k.startsWith("IP6.ADDRESS")) o.ip6.push(v);
                    } else if (sec === "@ap") {
                        const f = view.page.fields(line);
                        if (f[0] === "yes") { o.bssid = f[1]; o.chan = f[2]; o.rate = f[3]; o.sec = f[4] || "open"; }
                    } else {
                        const m = /time=([0-9.]+) ?ms/.exec(line);
                        if (m) { if (sec === "@gw") gw = parseFloat(m[1]); else net = parseFloat(m[1]); }
                    }
                }
                view.kv = o; view.pingGw = gw; view.pingNet = net;
            }
        }
    }
    Timer { interval: 5000; running: view.live; repeat: true; onTriggered: probe.running = true }

    FileView { id: rxF; path: "/sys/class/net/" + (Net.iface || "lo") + "/statistics/rx_bytes"; blockLoading: true; printErrors: false }
    FileView { id: txF; path: "/sys/class/net/" + (Net.iface || "lo") + "/statistics/tx_bytes"; blockLoading: true; printErrors: false }
    Timer {
        interval: 1000; running: view.live; repeat: true; triggeredOnStart: true
        onTriggered: {
            rxF.reload(); txF.reload();
            const rx = parseFloat(rxF.text()) || 0, tx = parseFloat(txF.text()) || 0;
            if (view.rx0 >= 0 && rx >= view.rx0 && tx >= view.tx0) {
                view.down = view.down.concat([rx - view.rx0]).slice(-60);
                view.up = view.up.concat([tx - view.tx0]).slice(-60);
            }
            view.rx0 = rx; view.tx0 = tx; view.rxTotal = rx; view.txTotal = tx;
        }
    }

    Item {
        width: page.rowW; height: 22
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "INTERNET · " + (Net.wired ? "wired" : Net.wifi ? "wifi" : Net.up ? Net.iface : "offline") + "  \u{f0143}"
            color: hh.hovered ? Theme.cyan : Theme.dim2
            font.family: Theme.font; font.pixelSize: 9; font.letterSpacing: 1.5
            HoverHandler { id: hh; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: page.toggle("wifi") }
        }
        NeonText {
            x: page.labelW + 14
            anchors.verticalCenter: parent.verticalCenter
            text: Net.wifi ? Net.essid : Net.up ? Net.iface : "—"
            color: Net.up ? Theme.fg : Theme.sel
            font.family: Theme.font; font.pixelSize: Theme.fontSize
            glow: Net.up ? 0.4 : 0
        }
        Row {
            anchors.right: parent.right
            spacing: 2
            Chip {
                visible: Net.wifi && Net.wifiNetwork !== null
                label: "leave"; mini: true
                onClicked: { Net.wifiNetwork.disconnect(); page.expanded = ""; }
            }
        }
    }
    Row {
        spacing: 16
        Column {   // addresses + radio
            id: colA   // not `left`/`right`: inside an Item those names are its anchor lines
            spacing: 1
            readonly property real vw: page.rowW * 0.45 - 64
            NetLine { vw: colA.vw; k: "IP"; v: view.kv.ip4 || "—" }
            NetLine { vw: colA.vw; k: "IPV6"; v: (view.kv.ip6 || []).find(a => !a.startsWith("fe80")) || (view.kv.ip6 || [])[0] || "—" }
            NetLine { vw: colA.vw; k: "GATEWAY"; v: view.kv.gw || "—" }
            NetLine { vw: colA.vw; k: "DNS"; v: (view.kv.dns || []).join("  ") || "—" }
            NetLine { vw: colA.vw; k: "MAC"; v: view.kv.mac || "—" }
            NetLine { visible: Net.wifi; vw: colA.vw; k: "SIGNAL"; v: Net.dbm + " dBm  " + Net.strengthDbm + "%" }
            NetLine { visible: Net.wifi; vw: colA.vw; k: "BAND"; v: Net.freqGHz.toFixed(1) + " GHz  ch " + (view.kv.chan || "?") }
            NetLine { visible: Net.wifi; vw: colA.vw; k: "RATE"; v: (view.kv.rate || "—") + "  " + (view.kv.sec || "") }
            NetLine { visible: Net.wifi; vw: colA.vw; k: "AP"; v: view.kv.bssid || "—" }
            NetLine { visible: Net.wired; vw: colA.vw; k: "LINK"; v: Net.device && Net.device.linkSpeed ? Net.device.linkSpeed + " Mb/s" : "—" }
        }
        Column {   // traffic + checks
            id: colB
            spacing: 3
            readonly property real w: page.rowW - colA.width - 16
            Item {   // last 60 s: download bars with the upload as a pink tick on each
                width: colB.w; height: 44
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.sel }
                Row {
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    spacing: 1
                    Repeater {
                        model: view.down.length
                        Item {
                            required property int index
                            width: Math.max(1, (colB.w - 59) / 60); height: 43
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: Math.max(2, 42 * view.down[index] / view.peak)
                                color: Theme.cyan; opacity: 0.35 + 0.65 * index / 59
                            }
                            Rectangle {
                                y: 42 - Math.min(42, 42 * view.up[index] / view.peak)
                                width: parent.width; height: 2
                                color: Theme.pink
                                visible: view.up[index] > 0
                            }
                        }
                    }
                }
                Text {
                    text: "peak " + Net.pow(view.peak, "B/s")
                    color: Theme.sel; font.family: Theme.font; font.pixelSize: 9
                }
            }
            NetLine {
                vw: colB.w - 64; k: "NOW"
                v: "\u{f063} " + Net.pow(view.down.length ? view.down[view.down.length - 1] : 0, "B/s") + "  \u{f062} " + Net.pow(view.up.length ? view.up[view.up.length - 1] : 0, "B/s")
            }
            NetLine { vw: colB.w - 64; k: "TOTAL"; v: "\u{f063} " + Net.pow(view.rxTotal, "B") + "  \u{f062} " + Net.pow(view.txTotal, "B") }
            NetLine {
                readonly property int cn: Networking.connectivity
                vw: colB.w - 64; k: "INTERNET"
                v: cn === NetworkConnectivity.Full ? "reachable" : cn === NetworkConnectivity.Portal ? "login page" : cn === NetworkConnectivity.Limited ? "limited"
                 : cn === NetworkConnectivity.None ? "none" : (view.pingNet >= 0 ? "reachable" : "unknown")
                c: cn === NetworkConnectivity.Full || (cn === NetworkConnectivity.Unknown && view.pingNet >= 0) ? Theme.fg : Theme.yellow
            }
            NetLine {
                vw: colB.w - 64; k: "PING"
                v: "gw " + (view.pingGw >= 0 ? view.pingGw.toFixed(1) : "—") + "  net " + (view.pingNet >= 0 ? view.pingNet.toFixed(1) : "—") + " ms"
                c: view.pingNet >= 0 ? Theme.fg : Theme.yellow
            }
        }
    }
}
