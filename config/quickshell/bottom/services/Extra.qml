pragma Singleton
import QtQuick
import Quickshell

// Placeholder for a private status island: never answers, so the Extra
// island in Bar.qml stays hidden. Swap in your own source to use the slot.
Singleton {
    property string error: ""
    property string attentionOverride: ""   // shell.qml IPC: due|clear|"" (auto)
    readonly property bool ok: false
    readonly property int today: 0
    readonly property int marks: 0
    readonly property bool warn: false
    readonly property bool attention: attentionOverride === "due"
}
