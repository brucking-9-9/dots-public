import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import "services"

// The control panel's internet page. Three sections: the current connection,
// the tailnet and the Wi-Fi networks in range. The overview shows all three
// in short form; a click on a section's heading opens it over the whole page
// (`expanded`) and folds the other two to one line each, Esc or another click
// goes back:
//   wifi  NetWifiView   addresses, radio, a traffic graph, reachability checks
//   tail  NetTailView   the tailnet's devices, on/off and the exit node
//                       (through `tailnet-set`, which asks sudo: Touch ID)
//   nets  NetListView   the same list as the overview with more rows and
//                       details, rescan, forget (two clicks), saved networks
//                       that are out of range
// A click on a network joins a saved or open one and leaves the connected
// one; a new network with a password opens a field under the list; anything
// with a login (enterprise) goes to nmtui.
//
// Everything here is sampled only while it is on screen. Scanning takes the
// radio off its channel, so the scanner runs only while this page is showing
// (`active`); the list is rebuilt on a slow timer and re-ordered only when
// the set of networks changes (rows keep their place under the pointer). The
// detail samplers (nmcli, ping, byte counters) run only inside their view.
// Tools the bar unit's PATH lacks are called from /run/current-system/sw/bin.
Column {
    id: page
    property bool active: false      // panel open and on this page
    property int labelW: 140
    property int barW: 180
    property real rowW: labelW + barW + 100   // list rows; the panel passes its other pages' width
    signal wantKeys()                // the password field needs typing
    signal doneKeys()                // give the keyboard back to the bar
    spacing: 8

    property string expanded: ""     // "" overview | wifi | tail | nets
    function toggle(s) { expanded = expanded === s ? "" : s; }
    // Esc: one level at a time; false = nothing left to close here
    function back() {
        if (pwNet) { closePw(); return true; }
        if (expanded !== "") { expanded = ""; return true; }
        return false;
    }
    readonly property string sw: "/run/current-system/sw/bin/"

    component Heading: Text {
        color: Theme.dim2
        font.family: Theme.font
        font.pixelSize: 9
        font.letterSpacing: 1.5
    }
    // ── wifi networks ──────────────────────────────────────────────────────
    readonly property var wifiDev: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property bool wifiOn: Networking.wifiEnabled
    property var nets: []            // [WifiNetwork], connected → saved → strongest
    property var pwNet: null         // network the password field is for
    property string failName: ""     // last network that refused, and why
    property string failText: ""
    property var info: ({})          // name → { band, sec } from nmcli (nets view)
    property var absent: []          // saved Wi-Fi profiles that are not in range (nets view)
    property string armed: ""        // network whose "forget" was clicked once
    property bool rescanning: false

    function needsLogin(n) {
        const s = n.security;
        return s === WifiSecurityType.Wpa2Eap || s === WifiSecurityType.WpaEap || s === WifiSecurityType.Wpa3SuiteB192
            || s === WifiSecurityType.DynamicWep || s === WifiSecurityType.Leap;
    }
    function isOpen(n) { return n.security === WifiSecurityType.Open || n.security === WifiSecurityType.Owe; }
    function level(n) { return Math.max(0, Math.min(1, n.signalStrength > 1 ? n.signalStrength / 100 : n.signalStrength)); }
    function bars(n) {
        const l = level(n);
        return l >= 0.75 ? "\u{f0928}" : l >= 0.5 ? "\u{f0925}" : l >= 0.25 ? "\u{f0922}" : "\u{f091f}";
    }
    function rebuild() {
        if (!wifiDev || !wifiOn) { nets = []; return; }
        const best = {};
        for (const n of wifiDev.networks.values) {
            if (!n.name) continue;
            const o = best[n.name];
            if (!o || (n.connected && !o.connected) || (n.connected === o.connected && level(n) > level(o))) best[n.name] = n;
        }
        const rank = n => n.connected ? 0 : n.known ? 1 : 2;
        const list = Object.values(best).sort((a, b) => rank(a) - rank(b) || level(b) - level(a));
        const key = l => l.map(n => rank(n) + n.name).join("\n");
        // same networks in the same groups: keep the order the rows already have
        if (list.length === nets.length && key(list.slice().sort((a, b) => a.name < b.name ? -1 : 1))
                                           === key(nets.slice().sort((a, b) => a.name < b.name ? -1 : 1))) return;
        nets = list;
        rescanning = false;
    }
    function pick(n) {
        failName = "";
        if (n.connected) { n.disconnect(); return; }
        if (needsLogin(n) && !n.known) { Niri.spawn(["kitty", "-e", "nmtui", "connect"]); return; }
        if (n.known || isOpen(n)) { closePw(); n.connect(); return; }
        openPw(n);
    }
    function openPw(n) { pwNet = n; pw.text = ""; wantKeys(); pw.forceActiveFocus(); }
    function closePw() { if (!pwNet) return; pwNet = null; pw.text = ""; doneKeys(); }
    function join() {
        if (!pwNet || pw.text.length < 8) return;
        const n = pwNet;
        failName = "";
        n.connectWithPsk(pw.text);
        closePw();
    }
    function failed(n, reason) {
        failName = n.name;
        const secret = reason === ConnectionFailReason.NoSecrets || reason === ConnectionFailReason.WifiAuthTimeout
                    || reason === ConnectionFailReason.WifiClientFailed;
        failText = secret ? "wrong password?" : reason === ConnectionFailReason.WifiNetworkLost ? "out of range" : "failed";
        if (secret && !isOpen(n) && !needsLogin(n) && active) openPw(n);   // a saved password can be stale too
    }
    // forget needs two clicks within 3 s: it cannot be undone. `net` is a
    // WifiNetwork in range, or null for a saved profile that is not
    function forget(name, net) {
        if (armed !== name) { armed = name; disarm.restart(); return; }
        armed = "";
        if (net) net.forget(); else Quickshell.execDetached(["nmcli", "connection", "delete", "id", name]);
        detail.running = true;
    }
    Timer { id: disarm; interval: 3000; onTriggered: page.armed = "" }
    function rescan() {
        rescanning = true; rescanDone.restart();
        Quickshell.execDetached(["nmcli", "device", "wifi", "rescan"]);
    }
    Timer { id: rescanDone; interval: 5000; onTriggered: { page.rescanning = false; page.rebuild(); } }

    // nmcli's terse output: fields split on ":" with "\:" inside values
    function fields(line) {
        const out = []; let cur = "";
        for (let i = 0; i < line.length; i++) {
            const c = line[i];
            if (c === "\\" && i + 1 < line.length) { cur += line[++i]; }
            else if (c === ":") { out.push(cur); cur = ""; }
            else cur += c;
        }
        out.push(cur);
        return out;
    }
    function band(mhz) { return mhz >= 5925 ? "6G" : mhz >= 4900 ? "5G" : mhz > 0 ? "2.4G" : ""; }

    onActiveChanged: {
        if (wifiDev) wifiDev.scannerEnabled = active;
        if (active) { rebuild(); ts.running = true; } else { closePw(); expanded = ""; armed = ""; }
    }
    onExpandedChanged: {
        armed = "";
        if (expanded === "nets") detail.running = true;
        if (expanded === "tail") ts.running = true;
    }
    onWifiDevChanged: if (wifiDev) wifiDev.scannerEnabled = active
    onWifiOnChanged: rebuild()
    Component.onDestruction: if (wifiDev) wifiDev.scannerEnabled = false
    Timer { interval: 2000; running: page.active; repeat: true; onTriggered: page.rebuild() }

    // band + security per network, and the saved profiles: nets view only
    Process {
        id: detail
        command: ["bash", "-c", "nmcli -t -f IN-USE,SSID,FREQ,SECURITY device wifi list --rescan no; echo @saved; nmcli -t -f NAME,TYPE connection show"]
        stdout: StdioCollector {
            onStreamFinished: {
                const inf = {}, saved = []; let s = false;
                for (const line of text.split("\n")) {
                    if (line === "@saved") { s = true; continue; }
                    if (!line) continue;
                    const f = page.fields(line);
                    if (s) { if (f[1] === "802-11-wireless") saved.push(f[0]); }
                    // one row per access point: the one in use wins, else the first (strongest)
                    else if (f[1] && (!inf[f[1]] || f[0] === "*")) inf[f[1]] = { band: page.band(parseInt(f[2]) || 0), sec: f[3] || "open" };
                }
                page.info = inf;
                const here = {}; for (const n of page.nets) here[n.name] = true;
                page.absent = saved.filter(n => !here[n]).sort();
            }
        }
    }
    Timer { interval: 4000; running: page.active && page.expanded === "nets"; repeat: true; onTriggered: detail.running = true }

    // ── tailnet: `tailscale status --json`, only while the page is up ──────
    property string tsState: ""      // "" unknown, Running, Stopped, NeedsLogin…
    property string tsExit: ""       // exit node's host name
    property string tsSelf: ""       // this machine's name and address in the tailnet
    property string tsIp: ""
    property var tsPeers: []         // [{ name, ip, os, online, seen, exit, option, direct, relay }]
    property string tsBusy: ""       // what a pending change is waiting for
    property string tsError: ""
    readonly property string tsLine: tsState === "Running" ? (tsExit !== "" ? "via " + tsExit : "direct")
                                   : tsState === "" ? "" : tsState.toLowerCase()
    Process {
        id: ts
        command: [page.sw + "tailscale", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text);
                    const peers = Object.values(j.Peer || {}).map(x => ({
                        name: x.HostName || "", ip: (x.TailscaleIPs || [""])[0], os: x.OS || "",
                        online: x.Online === true, seen: x.LastSeen || "", exit: x.ExitNode === true,
                        option: x.ExitNodeOption === true, direct: (x.CurAddr || "") !== "", relay: x.Relay || ""
                    })).sort((a, b) => (b.online ? 1 : 0) - (a.online ? 1 : 0) || (a.name < b.name ? -1 : 1));
                    const st = j.BackendState || "";
                    const ex = peers.find(x => x.exit);
                    const exName = ex ? ex.name : "";
                    if (page.tsBusy !== "" && (st !== page.tsState || exName !== page.tsExit)) page.tsBusy = "";
                    page.tsState = st; page.tsExit = exName; page.tsPeers = peers;
                    page.tsSelf = j.Self ? (j.Self.HostName || "") : "";
                    page.tsIp = j.Self ? (j.Self.TailscaleIPs || [""])[0] : "";
                } catch (e) { page.tsState = ""; page.tsExit = ""; page.tsPeers = []; }
            }
        }
    }
    Timer { interval: page.tsBusy !== "" ? 2000 : 10000; running: page.active; repeat: true; onTriggered: ts.running = true }
    // Changes need root: `tailnet-set` (quickshell-bottom.nix) runs sudo, so
    // Touch ID or the password prompt answers each one. It leaves "ok" or the
    // error in $XDG_RUNTIME_DIR/tailnet-set.status.
    function tailnet(args) {
        tsError = ""; tsBusy = "waiting for Touch ID…"; busyEnd.restart();
        Niri.spawn(["tailnet-set"].concat(args));
    }
    Timer { id: busyEnd; interval: 45000; onTriggered: page.tsBusy = "" }
    FileView {
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/tailnet-set.status"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const s = text().trim();
            if (s === "" || page.tsBusy === "") return;   // an old result from before this click
            if (s !== "ok") { page.tsError = s; page.tsBusy = ""; }
            ts.running = true;
        }
    }

    // ── overview ───────────────────────────────────────────────────────────
    Grid {
        visible: page.expanded === ""
        columns: 3
        columnSpacing: 14
        rowSpacing: 10
        verticalItemAlignment: Grid.AlignVCenter

        Column {   // what the default route goes through; click → wifi view
            width: page.labelW
            spacing: 2
            Heading {
                text: "INTERNET · " + (Net.wired ? "wired" : Net.wifi ? "wifi" : Net.up ? Net.iface : "offline") + "  \u{f0140}"
                color: oh.hovered ? Theme.cyan : Theme.dim2
            }
            NeonText {
                width: Math.min(implicitWidth, page.labelW)
                clip: true
                horizontalAlignment: Text.AlignLeft
                text: Net.wifi ? Net.essid : Net.up ? Net.iface : "—"
                color: Net.up ? Theme.fg : Theme.sel
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                glow: Net.up ? 0.4 : 0
            }
            HoverHandler { id: oh; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: page.toggle("wifi") }
        }
        Item {   // signal, 20 segments (full for a cable)
            width: page.barW; height: 26
            readonly property real fill: Net.wifi ? Net.strengthDbm / 100 : Net.up ? 1 : 0
            Row {
                id: sig
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: 20
                    Rectangle {
                        required property int index
                        readonly property bool on: (index + 1) / 20 <= sig.parent.fill + 0.001
                        readonly property real f: 0.25 + 0.75 * index / 19
                        width: (page.barW - 19 * 2) / 20
                        height: 6
                        color: on ? Qt.rgba(Theme.bg.r + (Theme.cyan.r - Theme.bg.r) * f,
                                            Theme.bg.g + (Theme.cyan.g - Theme.bg.g) * f,
                                            Theme.bg.b + (Theme.cyan.b - Theme.bg.b) * f, 1)
                                  : Theme.sel
                    }
                }
            }
            TapHandler { onTapped: page.toggle("wifi") }
        }
        Column {
            spacing: 1
            Heading { text: "\u{f062} " + Net.pow(Net.upBps, "B/s") }
            Heading { text: "\u{f063} " + Net.pow(Net.downBps, "B/s") }
            Heading {
                readonly property int c: Networking.connectivity
                visible: Net.up && (c === NetworkConnectivity.Portal || c === NetworkConnectivity.Limited || c === NetworkConnectivity.None)
                text: c === NetworkConnectivity.Portal ? "login page" : c === NetworkConnectivity.Limited ? "limited" : "no internet"
                color: Theme.yellow
            }
        }

        Column {   // wifi radio
            width: page.labelW
            spacing: 2
            Heading { text: "WIFI · " + (page.wifiOn ? "on" : "off") }
            Text {
                text: !page.wifiOn ? "radio off" : page.nets.length + " in range"
                color: Theme.sel
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }
        }
        Row {
            spacing: 2
            Chip { label: "on"; mini: true; selected: page.wifiOn; onClicked: Net.setWifi(true) }
            Chip { label: "off"; mini: true; selected: !page.wifiOn; onClicked: { page.closePw(); Net.setWifi(false); } }
        }
        Column {   // tailnet; click → tail view
            spacing: 2
            Heading {
                text: "TAILNET · " + (page.tsState === "Running" ? "on" : page.tsState === "" ? "—" : "off") + "  \u{f0140}"
                color: th.hovered ? Theme.cyan : Theme.dim2
            }
            Heading { text: page.tsLine; color: Theme.sel }
            HoverHandler { id: th; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: page.toggle("tail") }
        }
    }

    // ── the three sections, folded or open ─────────────────────────────────
    NetFold {
        width: page.rowW; labelW: page.labelW
        visible: page.expanded !== "" && page.expanded !== "wifi"
        title: "INTERNET · " + (Net.wired ? "wired" : Net.wifi ? "wifi" : Net.up ? Net.iface : "offline")
        value: (Net.wifi ? Net.essid : Net.up ? Net.iface : "—") + (Net.up ? "   \u{f063} " + Net.pow(Net.downBps, "B/s") : "")
        onClicked: page.expanded = "wifi"
    }
    NetWifiView { visible: page.expanded === "wifi"; page: page; live: page.active && page.expanded === "wifi" }

    NetFold {
        width: page.rowW; labelW: page.labelW
        visible: page.expanded !== "" && page.expanded !== "tail"
        title: "TAILNET · " + (page.tsState === "Running" ? "on" : page.tsState === "" ? "—" : "off")
        value: page.tsLine
        onClicked: page.expanded = "tail"
    }
    NetTailView { visible: page.expanded === "tail"; page: page }

    NetFold {
        width: page.rowW; labelW: page.labelW
        visible: page.expanded !== "" && page.expanded !== "nets"
        title: "NETWORKS"
        value: !page.wifiOn ? "wifi off" : page.nets.length + " in range"
        onClicked: page.expanded = "nets"
    }
    NetListView { visible: page.wifiOn && (page.expanded === "" || page.expanded === "nets"); page: page; full: page.expanded === "nets" }

    // ── password for a new network ─────────────────────────────────────────
    Row {
        visible: page.pwNet !== null
        spacing: 8
        Heading {
            anchors.verticalCenter: parent.verticalCenter
            width: page.labelW
            elide: Text.ElideRight
            text: "PASSWORD · " + (page.pwNet ? page.pwNet.name : "")
        }
        Rectangle {
            width: page.barW; height: 22
            color: "transparent"
            border.width: 1
            border.color: pw.activeFocus ? Theme.cyan : Theme.sel
            TextInput {
                id: pw
                anchors.fill: parent
                anchors.leftMargin: 6; anchors.rightMargin: 6
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: Theme.fg
                selectionColor: Theme.sel
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                echoMode: show.selected ? TextInput.Normal : TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                onAccepted: page.join()
                Keys.onEscapePressed: page.closePw()
            }
        }
        Chip { id: show; label: "show"; mini: true; onClicked: selected = !selected }
        Chip { label: "join"; mini: true; disabled: pw.text.length < 8; onClicked: page.join() }
    }
}
