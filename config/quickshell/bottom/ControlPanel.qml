import QtQuick
import "services"

// The sys island's pop-out, opened from its tune glyph (the island itself
// keeps only condensed forms). Four pages side by side and one above the
// system page (`pages`); an arrow in each margin a neighbour lies behind
// slides to it and names it on hover. The top
// bar's network and Bluetooth icons open it straight on their page
// (Bar.openCtl):
//   system  night light + fans. Rows on one grid — label | bar | chips — so
//           the columns line up; the bars differ on purpose: night is a
//           continuous cyan → pink line with a tick handle (6500 K left →
//           2500 K right), fans are 20 segments of 5 % (dragging from auto
//           pins them). The fan row greys out while quiet mode owns the fans.
//   desk    LightPage.qml: a map of the desk, every light's brightness
//           (laptop screen and keys, mbp13's screen, the Stream Deck, the
//           RK-S70) and the devices on it: the keyboard's lighting chips,
//           how it is connected and its battery, and the G305 mouse's
//           battery (Sys). Left of system, where the panel opens.
//   sound   SoundPage.qml, above system: devices and apps with their volumes,
//           the default output and input (what pwvucontrol shows).
//   internet   NetPage.qml: connection, Wi-Fi on/off and networks, tailnet.
//   bluetooth  BtPage.qml: radio, paired devices, scan and simple pairing.
Item {
    id: panel
    property bool open: false
    property int page: 1   // index into `pages`; opens on system
    readonly property var pages: [
        { name: "desk", item: light },
        { name: "system", item: grid },
        { name: "internet", item: net }, { name: "bluetooth", item: bt },
        // not in the row: it sits above the page it names (keep these last, so
        // the row's neighbours stay index +-1)
        { name: "sound", item: sound, above: "system" }
    ]
    function pageIndex(name) { return pages.findIndex(p => p.name === name); }
    readonly property string pageName: pages[page].name
    readonly property string aboveOf: pages[page].above || ""   // set while on a page above the row
    readonly property int col: aboveOf !== "" ? pageIndex(aboveOf) : page   // the row position in view
    readonly property int upTo: aboveOf !== "" ? -1 : pages.findIndex(p => p.above === pageName)   // page above this one
    readonly property int vstep: 280   // taller than any page: the row slides fully out below
    // Esc inside a page (the internet page's password field and opened sections); false = close the panel
    function back() { return open && pageName === "internet" && net.back(); }
    function netSection(s) { net.expanded = ["wifi", "tail", "nets"].indexOf(s) >= 0 ? s : ""; }
    // one width for all pages, so sliding does not move the panel's edges
    readonly property real pageW: Math.max(grid.implicitWidth, net.implicitWidth, bt.implicitWidth, light.implicitWidth, sound.implicitWidth)
    readonly property real step: pageW + 2 * 18   // one page to the next
    readonly property real listW: grid.implicitWidth   // the list pages' rows span the grid pages' width
    width: pageW + 2 * 18
    height: pages[page].item.implicitHeight + 2 * 12
    signal wantKeys()   // a page's text field needs the keyboard (Bar focuses the window)
    signal doneKeys()
    onOpenChanged: if (!open) doneKeys()
    Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    opacity: open ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 180 } }
    readonly property bool hovered: hover.hovered
    HoverHandler { id: hover }

    readonly property int barW: 180
    readonly property int labelW: 140   // fits "KEYBOARD · bluetooth"

    HudPanel {
        anchors.fill: parent
        cutTL: true; cutTR: false; cutBL: false; cutBR: true
        cut: 10
        edge: Theme.purple
        glow: 12
    }

    component Heading: Text {
        color: Theme.dim2
        font.family: Theme.font
        font.pixelSize: 9
        font.letterSpacing: 1.5
    }

    // ── night light state (drag throttled to one DBus write per 80 ms) ─────────────
    property int dragK: -1
    readonly property int shownK: dragK > 0 ? dragK : (Night.daemonOk ? Night.temperature : Night.maxK)
    readonly property real t: Night.depth(shownK)   // 0 day … 1 night
    readonly property color tColor: Qt.rgba(
        Theme.cyan.r + (Theme.pink.r - Theme.cyan.r) * t,
        Theme.cyan.g + (Theme.pink.g - Theme.cyan.g) * t,
        Theme.cyan.b + (Theme.pink.b - Theme.cyan.b) * t, 1)
    property int pendingK: -1
    function dragNight(x) {
        const k = Night.clampK(Night.maxK - Math.max(0, Math.min(1, x / barW)) * (Night.maxK - Night.minK));
        dragK = k; pendingK = k;
        if (!throttle.running) { Night.setManual(k); pendingK = -1; throttle.start(); }
    }
    function flushNight() {
        if (pendingK > 0) Night.setManual(pendingK);
        pendingK = -1;
        release.restart();
    }
    Timer { id: throttle; interval: 80; onTriggered: if (panel.pendingK > 0) { Night.setManual(panel.pendingK); panel.pendingK = -1; } }
    Timer { id: release; interval: 400; onTriggered: panel.dragK = -1 }

    Item {   // window onto the pages
        id: view
        x: 18; y: 12
        width: panel.pageW
        height: parent.height - 2 * 12
        clip: true

        Item {   // the pages side by side; sliding it brings another one in
            id: slider
            x: -panel.col * panel.step
            y: panel.aboveOf !== "" ? panel.vstep : 0
            Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

            SoundPage {
                id: sound
                x: panel.pageIndex("system") * panel.step
                y: -panel.vstep
                rowW: panel.listW
                active: panel.open && panel.pageName === "sound"
            }

            LightPage {
                id: light
                rowW: panel.listW
                active: panel.open && panel.pageName === "desk"
            }

            Grid {
                id: grid
                x: panel.pageIndex("system") * panel.step
                columns: 3
                columnSpacing: 14
                rowSpacing: 10
                verticalItemAlignment: Grid.AlignVCenter

                // ── night light ─────────────────────────────────────────────────
                Column {
                    width: panel.labelW
                    spacing: 2
                    Heading { text: "NIGHT · " + Night.currentPhase }
                    Row {
                        spacing: 6
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Night.phaseGlyph(panel.t)
                            color: panel.t < 0.15 ? Theme.yellow : Theme.orange
                            font.family: Theme.font
                            font.pixelSize: 15
                        }
                        NeonText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: panel.shownK + "K"
                            color: Theme.yellow
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize
                            font.letterSpacing: 0.5
                            glow: 0.6
                        }
                    }
                }
                Item {
                    width: panel.barW; height: 26
                    Rectangle {   // track
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width; height: 2
                        color: Theme.sel
                    }
                    Rectangle {   // travelled part, cyan → current hue
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(2, parent.width * panel.t); height: 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.cyan }
                            GradientStop { position: 1; color: panel.tColor }
                        }
                    }
                    Rectangle {   // glow under the line
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(2, parent.width * panel.t); height: 8; radius: 4
                        color: panel.tColor
                        opacity: 0.18
                    }
                    Rectangle {   // tick handle
                        x: Math.round(parent.width * panel.t) - 1
                        anchors.verticalCenter: parent.verticalCenter
                        width: 2; height: nightMa.pressed || nightMa.containsMouse ? 16 : 12
                        color: nightMa.containsMouse ? Theme.fg : panel.tColor
                        Behavior on height { NumberAnimation { duration: 120 } }
                    }
                    MouseArea {
                        id: nightMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: mouse => panel.dragNight(mouse.x)
                        onPositionChanged: mouse => { if (pressed) panel.dragNight(mouse.x); }
                        onReleased: panel.flushNight()
                    }
                }
                Row {
                    spacing: 2
                    Chip {
                        label: "auto"; mini: true
                        selected: Night.mode === "auto"
                        onClicked: Night.auto()
                    }
                    Chip {
                        label: "☾"; mini: true
                        selected: Night.nightPreset
                        onClicked: Night.setManual(Config.schedule.nightK)
                    }
                }

                // ── fans ────────────────────────────────────────────────────────
                Column {
                    width: panel.labelW
                    spacing: 2
                    Heading { text: Fans.quiet ? "FANS · quiet" : "FANS · " + Fans.rpm1 + "/" + Fans.rpm2 }
                    FanControl { mini: false; height: 18 }
                }
                Item {   // 20 segments, one per 5 %
                    width: panel.barW; height: 26
                    opacity: Fans.quiet ? 0.4 : 1
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Repeater {
                            model: 20
                            Rectangle {
                                required property int index
                                readonly property bool on: (index + 1) * 5 <= Fans.shown
                                // dark → light: the low end sinks toward the panel background
                                readonly property real f: 0.25 + 0.75 * index / 19
                                readonly property color base: Fans.manual || Fans.want >= 0 ? Theme.cyan : Theme.dim2
                                width: (panel.barW - 19 * 2) / 20
                                height: 6
                                color: on ? Qt.rgba(Theme.bg.r + (base.r - Theme.bg.r) * f,
                                                    Theme.bg.g + (base.g - Theme.bg.g) * f,
                                                    Theme.bg.b + (base.b - Theme.bg.b) * f, 1)
                                          : Theme.sel
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !Fans.quiet
                        cursorShape: Qt.PointingHandCursor
                        function at(x) { Fans.set(Math.round(Math.max(0, Math.min(1, x / width)) * 20) * 5); }
                        onPressed: mouse => at(mouse.x)
                        onPositionChanged: mouse => { if (pressed) at(mouse.x); }
                    }
                }
                Row {
                    spacing: 2
                    Chip {
                        label: "auto"; mini: true
                        selected: !Fans.manual && !Fans.quiet
                        disabled: Fans.quiet
                        onClicked: Fans.auto()
                    }
                    Chip {
                        label: "max"; mini: true
                        selected: Fans.manual && Fans.shown === 100
                        disabled: Fans.quiet
                        onClicked: Fans.set(100)
                    }
                }
            }

            NetPage {
                id: net
                x: panel.pageIndex("internet") * panel.step
                labelW: panel.labelW; barW: panel.barW; rowW: panel.listW
                active: panel.open && panel.pageName === "internet"
                onWantKeys: panel.wantKeys()
                onDoneKeys: panel.doneKeys()
            }
            BtPage {
                id: bt
                x: panel.pageIndex("bluetooth") * panel.step
                labelW: panel.labelW; barW: panel.barW; rowW: panel.listW
                active: panel.open && panel.pageName === "bluetooth"
            }
        }
    }

    // An arrow in each side margin a neighbouring page comes from (none on the
    // outer edge of the first and last page). Hovering grows it into a tab that
    // names the page it leads to.
    Repeater {
        model: 2
        Item {
            id: arrow
            required property int index
            readonly property bool next: index === 0
            readonly property int to: panel.page + (next ? 1 : -1)
            readonly property bool shown: panel.aboveOf === "" && to >= 0 && to < panel.pages.length && !panel.pages[to].above
            property string label: ""   // kept while fading out on the last page
            function name() { const p = panel.pages[to]; if (p) label = p.name; }
            onToChanged: name()
            Component.onCompleted: name()
            readonly property bool hot: ah.hovered && shown
            width: hot ? tag.implicitWidth + 20 : 18
            height: panel.height
            x: next ? panel.width - width : 0
            z: 2
            opacity: shown ? 1 : 0
            visible: opacity > 0
            clip: true
            Behavior on opacity { NumberAnimation { duration: 160 } }
            Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            Rectangle {   // backing, so the label reads over the page under it
                anchors.fill: parent
                anchors.topMargin: 10; anchors.bottomMargin: 10
                color: Theme.bg
                opacity: arrow.hot ? 0.96 : 0
                border.width: 1
                border.color: Theme.purple
                Behavior on opacity { NumberAnimation { duration: 160 } }
            }
            Row {
                id: tag
                anchors.verticalCenter: parent.verticalCenter
                // the chevron stays on the panel's edge; the label grows inward from it
                anchors.right: arrow.next ? parent.right : undefined
                anchors.left: arrow.next ? undefined : parent.left
                anchors.rightMargin: 4; anchors.leftMargin: 4
                layoutDirection: arrow.next ? Qt.LeftToRight : Qt.RightToLeft
                spacing: 6
                NeonText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: arrow.hot
                    text: arrow.label
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    font.letterSpacing: 0.5
                    glow: 0.6
                }
                NeonText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: arrow.next ? "\u{f0142}" : "\u{f0141}"
                    color: arrow.hot ? Theme.fg : Theme.purple
                    font.family: Theme.font
                    font.pixelSize: arrow.hot ? 22 : 16
                    glow: arrow.hot ? 0.9 : 0.4
                    Behavior on font.pixelSize { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                }
            }
            HoverHandler { id: ah; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: if (arrow.shown) panel.page = arrow.to }
        }
    }

    // The same for the page above: a chevron at the top of the page
    // that has one, on the line of its first heading, and one in the bottom
    // margin to come back down. The name appears beside the chevron on hover.
    Item {
        id: varrow
        readonly property bool down: panel.aboveOf !== ""
        readonly property int to: down ? panel.pageIndex(panel.aboveOf) : panel.upTo
        readonly property bool shown: to >= 0
        property string label: ""
        function name() { const p = panel.pages[to]; if (p) label = p.name; }
        onToChanged: name()
        Component.onCompleted: name()
        readonly property bool hot: vh.hovered && shown
        width: vtag.implicitWidth + 24
        height: 13
        x: Math.round((panel.width - width) / 2)
        y: down ? panel.height - height : 11   // up: on the first heading's line (the page starts at 12)
        z: 2
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Row {
            id: vtag
            anchors.centerIn: parent
            spacing: 5
            NeonText {
                anchors.verticalCenter: parent.verticalCenter
                text: varrow.down ? "\u{f0140}" : "\u{f0143}"
                color: varrow.hot ? Theme.fg : Theme.purple
                font.family: Theme.font
                font.pixelSize: 14
                glow: varrow.hot ? 0.9 : 0.4
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: varrow.hot
                text: varrow.label
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: 9
                font.letterSpacing: 1.5
            }
        }
        HoverHandler { id: vh; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: if (varrow.shown) panel.page = varrow.to }
    }
}
