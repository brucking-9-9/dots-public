import QtQuick
import Quickshell

// HH:MM:SS, letter-spaced cyan with a glow, plus a 1 px pink seconds sweep.
Item {
    id: clock
    property bool mini: false
    implicitWidth: txt.implicitWidth
    implicitHeight: Theme.panelH
    width: implicitWidth
    Behavior on width { NumberAnimation { duration: Theme.unfoldMs; easing.type: Easing.OutCubic } }
    // HH:mm:ss width, for the sys island's unfolded-width prediction
    readonly property real fullWidth: Math.ceil(full.advanceWidth)
    TextMetrics { id: full; font: txt.font; text: "00:00:00" }

    SystemClock { id: sys; precision: SystemClock.Seconds }

    NeonText {
        id: txt
        anchors.centerIn: parent
        text: Qt.formatTime(sys.date, clock.mini ? "HH:mm" : "HH:mm:ss")
        color: Theme.cyan
        font.family: Theme.font
        font.pixelSize: 17
        font.letterSpacing: 1.2
        glow: 0.85
    }
    Rectangle {
        anchors.left: txt.left
        anchors.top: txt.bottom
        anchors.topMargin: 3
        height: 1
        color: Theme.pink
        opacity: clock.mini ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.unfoldMs } }
        // steps once a second with the text: a 900 ms ease here kept the bar
        // surface redrawing at 60 fps for 90 % of every second
        width: txt.width * sys.seconds / 59
    }
}
