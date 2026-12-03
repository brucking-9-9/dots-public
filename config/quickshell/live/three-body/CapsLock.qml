// Caps lock on or off, for the lock screen's panel (LockContext.qml → LoginPanel.qml): { on }.
// Read from the keyboards' capslock LEDs in sysfs, the way the bar does it
// (bottom/services/Osd.qml): the compositor keeps them in step with its own state, and any
// keyboard's lit LED counts. The LEDs are found again on every reading, because their
// input number changes on replug and resume.
// One /bin/sh for the lock's whole life, shell builtins only (the locker's PATH is short):
// it waits between readings with a timed read on its stdin, which is never written to.
// When the lock goes, that pipe closes, the read ends early and the loop ends with it.
// `dir` can point at a fake tree in tests.
import QtQuick
import Quickshell.Io

Item {
    id: caps
    visible: false
    property string dir: "/sys/class/leds"
    property real interval: 0.2        // s between readings
    property bool on: false

    readonly property string script: `
prev=
while :; do
  s=0
  for f in "$1"/*::capslock/brightness; do
    v=0; read -r v < "$f" 2>/dev/null
    [ "$v" = 0 ] || [ -z "$v" ] || s=1
  done
  [ "$s" = "$prev" ] || { echo "$s"; prev=$s; }
  read -r -t "$2" _
  [ $? -gt 128 ] || exit 0
done`

    Process {
        command: ["/bin/sh", "-c", caps.script, "sh", caps.dir, String(caps.interval)]
        running: true
        stdinEnabled: true
        stdout: SplitParser { onRead: line => caps.on = line.trim() === "1" }
    }
}
