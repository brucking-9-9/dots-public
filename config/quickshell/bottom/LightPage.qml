import QtQuick
import "services"

// The control panel's desk page: a small map of the desk, seen from above.
// Every light is an outline that fills as far as it is turned up
// (LightTile.qml): scroll or drag across one to dim it, click it and its
// options show in the lower right corner. The devices on the desk (the
// RK-S70's connection and battery, the G305 mouse) live here too; this page
// took over the old separate desk page.
//   nixos   the laptop's screen (Backlight, same path as the brightness keys)
//          and the backlight of its keys (Osd.setKbd)
//   13     mbp13's screen, over ssh (DeskLight)
//   deck   the Stream Deck on mbp13. It follows that screen; scrolling sets
//          the trim, how far above or below it runs (DeskLight)
//   RK-S70 the keyboard: brightness in five steps, the lighting, and under it
//          the wave mode or, while the lighting is accent, its style (solid,
//          or touch: a pressed key flashes the second accent). Peripherals;
//          only with the USB cable in. Its options also say how it is
//          connected (wired / Bluetooth / 2.4G, cable in or not) and its
//          battery when Bluetooth reports one.
//   G305   the mouse: its tile fills with the battery (Sys), nothing to dim.
// "all" steps every one of them together. The Touch Bar is left alone.
Item {
    id: page
    property bool active: false      // panel open and on this page
    property real rowW: 420
    property string pick: "rk"       // screen | keys | 13 | deck | rk | mouse
    implicitWidth: rowW
    implicitHeight: 212
    onActiveChanged: DeskLight.watch = active

    component Heading: Text {
        color: Theme.dim2
        font.family: Theme.font
        font.pixelSize: 9
        font.letterSpacing: 1.5
    }

    readonly property int screenPct: Math.round(Backlight.level * 100)
    readonly property int keysPct: Math.round(Osd.kbdLevel * 100)
    readonly property bool rkLit: Peripherals.canLight && Peripherals.light !== "off"
    readonly property bool far: DeskLight.reach && DeskLight.screen13 >= 0   // mbp13 answers
    readonly property string rkLink: !Peripherals.service ? "stopped"
        : ({ "wired": "wired", "bluetooth": "bt", "2.4G": "2.4G" })[Peripherals.link] ?? "off"
    readonly property real mouseFill: !Sys.mousePresent ? 0
        : Sys.mousePct >= 0 ? Sys.mousePct / 100
        : ({ "Full": 1, "High": 0.8, "Normal": 0.6, "Low": 0.4, "Critical": 0.2 })[Sys.mouseLevel] ?? 0

    function setKeys(pct) { Osd.setKbd(Math.max(0, Math.min(100, Math.round(pct))), true); }
    function stepAll(n) {
        Backlight.set(screenPct + 5 * n);
        setKeys(keysPct + 10 * n);
        if (far) DeskLight.set13(DeskLight.screen13 + 5 * n);
        Peripherals.setBright(Peripherals.bright + n);
    }

    // ── top line ─────────────────────────────────────────────────────────
    Heading {
        y: 5
        text: "DESK · " + (DeskLight.asked && !page.far ? "13 not reachable" : "lights and devices")
        color: DeskLight.asked && !page.far ? Theme.orange : Theme.dim2
    }
    Row {
        anchors.right: parent.right
        spacing: 2
        Heading { anchors.verticalCenter: parent.verticalCenter; text: "ALL "; }
        Chip { label: "−"; mini: true; onClicked: page.stepAll(-1) }
        Chip { label: "+"; mini: true; onClicked: page.stepAll(1) }
    }

    // ── the laptop: screen, and its keys under it ────────────────────────
    LightTile {
        x: 0; y: 28; width: 150; height: 48
        title: "nixos"
        value: page.screenPct + "%"
        level: Backlight.level
        tint: Theme.yellow
        selected: page.pick === "screen"
        onPicked: page.pick = "screen"
        onStepped: n => Backlight.set(page.screenPct + 5 * n)
        onDragged: f => Backlight.set(f * 100)
    }
    LightTile {
        x: 0; y: 78; width: 150; height: 22
        stacked: false
        title: "KEYS"
        value: page.keysPct > 0 ? page.keysPct + "%" : "off"
        level: Osd.kbdLevel
        tint: Theme.fg
        selected: page.pick === "keys"
        onPicked: page.pick = "keys"
        onStepped: n => page.setKeys(page.keysPct + 10 * n)
        onDragged: f => page.setKeys(f < 0.04 ? 0 : f * 100)
    }

    // ── mbp13 and the deck beside it ─────────────────────────────────────
    LightTile {
        x: 166; y: 28; width: 118; height: 40
        title: "13"
        value: page.far ? DeskLight.screen13 + "%" : DeskLight.asked ? "away" : "…"
        level: page.far ? DeskLight.screen13 / 100 : 0
        tint: Theme.cyan
        off: !page.far
        selected: page.pick === "13"
        onPicked: page.pick = "13"
        onStepped: n => DeskLight.set13(DeskLight.screen13 + 5 * n)
        onDragged: f => DeskLight.set13(f * 100)
    }
    Item {
        id: deck
        x: 296; y: 28
        width: page.width - x; height: 40
        readonly property real lit: page.far ? DeskLight.deck / 100 : 0
        readonly property bool hot: deckArea.containsMouse && page.far
        opacity: page.far ? 1 : 0.45
        Grid {   // the deck's six keys
            id: keys6
            anchors.verticalCenter: parent.verticalCenter
            columns: 3; spacing: 3
            Repeater {
                model: 6
                Rectangle {
                    width: 15; height: 15
                    color: Qt.rgba(Theme.purple.r, Theme.purple.g, Theme.purple.b, 0.10 + 0.7 * deck.lit)
                    border.width: 1
                    border.color: page.pick === "deck" || deck.hot ? Theme.purple : Theme.sel
                }
            }
        }
        Column {
            anchors.left: keys6.right; anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Heading { text: "DECK" }
            NeonText {
                text: page.far ? DeskLight.deck + "%" : "—"
                color: page.far ? Theme.fg : Theme.sel
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                glow: 0.2 + 0.6 * deck.lit
            }
        }
        MouseArea {
            id: deckArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: page.far
            cursorShape: Qt.PointingHandCursor
            property real acc: 0
            onClicked: page.pick = "deck"
            onWheel: w => {
                acc += w.angleDelta.y;
                const n = acc > 0 ? Math.floor(acc / 120) : Math.ceil(acc / 120);
                if (n !== 0) { acc -= n * 120; DeskLight.setTrim(DeskLight.trim + 5 * n); }
            }
        }
    }

    // ── the keyboard in front ────────────────────────────────────────────
    LightTile {
        x: 0; y: 112; width: 150; height: 40
        title: "RK-S70 · " + page.rkLink + (Peripherals.battery >= 0 ? " " + Peripherals.battery + "%" : "")
        value: !Peripherals.canLight ? "no cable" : Peripherals.light === "off" ? "off" : Peripherals.bright + "/5"
        level: page.rkLit ? Peripherals.bright / 5 : 0
        tint: Theme.pink
        off: !Peripherals.canLight
        selected: page.pick === "rk"
        onPicked: page.pick = "rk"
        onStepped: n => Peripherals.setBright(Peripherals.bright + n)
        onDragged: f => Peripherals.setBright(Math.ceil(f * 5))
    }
    // (an unplugged keyboard cannot be clicked: its options stay reachable here)
    MouseArea {
        x: 0; y: 112; width: 150; height: 40
        enabled: !Peripherals.canLight
        onClicked: page.pick = "rk"
    }

    // ── the mouse beside it: fills with its battery ──────────────────────
    LightTile {
        x: 0; y: 158; width: 150; height: 22
        stacked: false
        title: "G305"
        value: !Sys.mousePresent ? "off" : Sys.mousePct >= 0 ? Sys.mousePct + "%" : Sys.mouseLevel.toLowerCase()
        level: page.mouseFill
        tint: Sys.mouseLow ? Theme.alert : Theme.cyan
        off: !Sys.mousePresent
        selected: page.pick === "mouse"
        onPicked: page.pick = "mouse"
    }

    // ── options of the picked light ──────────────────────────────────────
    Column {
        x: 166; y: 104
        width: page.width - x
        spacing: 3

        Heading {
            text: page.pick === "screen" ? "nixos SCREEN"
                : page.pick === "keys" ? "nixos KEYS"
                : page.pick === "13" ? "13 SCREEN"
                : page.pick === "deck" ? "DECK · follows the 13, trim " + (DeskLight.trim > 0 ? "+" : "") + DeskLight.trim
                : page.pick === "mouse" ? "G305 · " + (Sys.mousePresent ? "battery" : "off")
                : "RK-S70 · " + (!Peripherals.canLight ? "needs the cable" : Peripherals.light === "accent" ? "M5 lighting, M1 style" : "M5 lighting, M1 waves")
        }
        Row {   // levels for the three plain lights
            visible: page.pick === "screen" || page.pick === "keys" || page.pick === "13"
            spacing: 2
            Repeater {
                model: page.pick === "keys" ? [0, 25, 50, 75, 100] : [5, 25, 50, 75, 100]
                Chip {
                    required property int modelData
                    readonly property int now: page.pick === "screen" ? page.screenPct : page.pick === "keys" ? page.keysPct : DeskLight.screen13
                    label: modelData === 0 ? "off" : modelData + "%"; mini: true
                    selected: Math.abs(now - modelData) <= 1
                    disabled: page.pick === "13" && !page.far
                    onClicked: {
                        if (page.pick === "screen") Backlight.set(modelData);
                        else if (page.pick === "keys") page.setKeys(modelData);
                        else DeskLight.set13(modelData);
                    }
                }
            }
        }
        Row {   // the deck's trim
            visible: page.pick === "deck"
            spacing: 2
            Repeater {
                model: [-30, -15, 0, 15, 30]
                Chip {
                    required property int modelData
                    label: (modelData > 0 ? "+" : modelData < 0 ? "−" : "") + Math.abs(modelData); mini: true
                    selected: DeskLight.trim === modelData
                    disabled: !page.far
                    onClicked: DeskLight.setTrim(modelData)
                }
            }
        }
        Text {   // the mouse's battery state
            visible: page.pick === "mouse"
            text: !Sys.mousePresent ? "not connected"
                : (Sys.mousePct >= 0 ? Sys.mousePct + "%" : Sys.mouseLevel.toLowerCase()) + " \u00b7 " + Sys.mouseStatus.toLowerCase()
            color: Sys.mouseLow ? Theme.alert : Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
        Row {   // keyboard lighting
            visible: page.pick === "rk"
            spacing: 2
            Repeater {
                model: [["react", "ripples"], ["white", "white"], ["accent", "accent"], ["off", "off"]]
                Chip {
                    required property var modelData
                    label: modelData[1]; mini: true
                    selected: Peripherals.canLight && Peripherals.light === modelData[0]
                    disabled: !Peripherals.canLight
                    onClicked: Peripherals.setLight(modelData[0])
                }
            }
        }
        Row {   // solid accent's styles, in place of the wave modes while accent is on
            visible: page.pick === "rk" && Peripherals.light === "accent"
            spacing: 2
            Repeater {
                model: Peripherals.styles
                Chip {
                    required property string modelData
                    label: modelData; mini: true
                    selected: Peripherals.canLight && Peripherals.style === modelData
                    disabled: !Peripherals.canLight
                    onClicked: Peripherals.setStyle(modelData)
                }
            }
        }
        Row {   // keyboard wave mode (only matters while the lighting is ripples)
            visible: page.pick === "rk" && Peripherals.light !== "accent"
            spacing: 2
            opacity: Peripherals.canLight && Peripherals.light !== "react" ? 0.5 : 1
            Repeater {
                model: Peripherals.modes
                Chip {
                    required property string modelData
                    label: modelData; mini: true
                    selected: Peripherals.canLight && Peripherals.light === "react" && Peripherals.mode === modelData
                    disabled: !Peripherals.canLight
                    onClicked: Peripherals.setMode(modelData)
                }
            }
        }
        Text {   // how the keyboard is connected
            visible: page.pick === "rk"
            text: (!Peripherals.service ? "service stopped"
                    : ({ "wired": "wired", "bluetooth": "Bluetooth", "2.4G": "2.4G dongle" })[Peripherals.link] ?? "not connected")
                + " \u00b7 " + (Peripherals.cable ? "cable in" : "no cable")
                + (Peripherals.battery >= 0 ? " \u00b7 battery " + Peripherals.battery + "%" : "")
            color: Peripherals.battery >= 0 && Peripherals.battery <= 15 ? Theme.alert : Theme.dim2
            font.family: Theme.font
            font.pixelSize: 9
            font.letterSpacing: 0.5
        }
    }

    Text {
        y: page.implicitHeight - height
        text: "scroll or drag a light to dim it · click for its options"
        color: Theme.sel
        font.family: Theme.font
        font.pixelSize: 9
        font.letterSpacing: 0.5
    }
}
