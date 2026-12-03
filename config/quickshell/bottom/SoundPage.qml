import QtQuick
import Quickshell.Services.Pipewire
import "services"

// The control panel's sound page, above the system page: what pwvucontrol
// shows, in the panel. Every output and input device with its volume (click a
// name to make it the default, the glyph to mute) and every app that is
// playing or recording, each with its own volume. Straight from Quickshell's
// Pipewire service, no process.
//
// Not here: moving one app to another device and card profiles (Quickshell
// has no call for either). The "mixer" chip opens pwvucontrol for those.
// The list scrolls once it is taller than `maxH`, so apps coming and going
// cannot push the panel past the bar's window.
Column {
    id: page
    property bool active: false
    property real rowW: 440
    readonly property int maxH: 186
    spacing: 6

    component Heading: Text {
        color: Theme.dim2
        font.family: Theme.font
        font.pixelSize: 9
        font.letterSpacing: 1.5
    }

    readonly property var all: Pipewire.nodes.values.filter(n => n.audio !== null)
    function byName(a, b) { return page.label(a) < page.label(b) ? -1 : 1; }
    readonly property var outs: all.filter(n => !n.isStream && n.isSink).sort(byName)
    readonly property var ins: all.filter(n => !n.isStream && !n.isSink).sort(byName)
    // the bar's own listeners (cava, peak meters) are not something to mix
    function own(n) { return /cava|peak detect|quickshell|pwvucontrol/i.test(page.app(n) + " " + (n.properties["media.name"] || "")); }
    // a stream counts as a sink when it plays (it feeds a device), not when it records
    readonly property var plays: all.filter(n => n.isStream && n.isSink && !own(n))
    readonly property var recs: all.filter(n => n.isStream && !n.isSink && !own(n))

    function label(n) {
        const s = n.description || n.nickname || n.name || "";
        return s.replace(/^Apple Audio Device /, "");
    }
    function app(n) { return n.properties["application.name"] || n.description || n.name || "app"; }
    function appLabel(n) {
        const a = app(n), m = n.properties["media.name"] || "";
        return m !== "" && m !== a && !/^(playback|audio stream|alsa)/i.test(m) ? a + " · " + m : a;
    }
    function devGlyph(n, mic) {
        return /bluez|headphone|headset/i.test(n.name + " " + n.description) ? "\u{f02cb}" : mic ? "\u{f036c}" : "\u{f057e}";
    }

    Item {
        width: page.rowW
        height: 14
        Heading {
            anchors.verticalCenter: parent.verticalCenter
            text: "SOUND · " + (Audio.sinkOk ? (Audio.muted ? "muted" : Audio.pct(Audio.volume)) : "no output")
        }
        Chip {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            label: "mixer"; mini: true
            onClicked: Niri.spawn(["pwvucontrol"])
        }
    }

    Flickable {
        width: page.rowW
        height: Math.min(list.implicitHeight, page.maxH)
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: list
            width: page.rowW
            spacing: 2

            Heading { text: "OUTPUT" }
            Repeater {
                model: page.outs
                MixRow {
                    required property var modelData
                    width: page.rowW
                    node: modelData
                    name: page.label(modelData)
                    glyph: page.devGlyph(modelData, false)
                    strong: modelData === Pipewire.defaultAudioSink
                    pickable: true
                    onPicked: Pipewire.preferredDefaultAudioSink = modelData
                }
            }

            Item { width: 1; height: 2 }
            Heading { text: "INPUT" }
            Repeater {
                model: page.ins
                MixRow {
                    required property var modelData
                    width: page.rowW
                    node: modelData
                    name: page.label(modelData)
                    glyph: page.devGlyph(modelData, true)
                    mutedGlyph: "\u{f036d}"
                    tint: Theme.pink
                    strong: modelData === Pipewire.defaultAudioSource
                    pickable: true
                    onPicked: Pipewire.preferredDefaultAudioSource = modelData
                }
            }

            Item { width: 1; height: 2 }
            Heading { text: page.plays.length + page.recs.length === 0 ? "APPS · nothing playing" : "APPS" }
            Repeater {
                model: page.plays
                MixRow {
                    required property var modelData
                    width: page.rowW
                    node: modelData
                    name: page.appLabel(modelData)
                    strong: true
                    tint: Theme.purple
                }
            }
            Repeater {
                model: page.recs
                MixRow {
                    required property var modelData
                    width: page.rowW
                    node: modelData
                    name: "rec \u00b7 " + page.appLabel(modelData)
                    glyph: "\u{f036c}"
                    mutedGlyph: "\u{f036d}"
                    strong: true
                    tint: Theme.pink
                }
            }
        }
    }
}
