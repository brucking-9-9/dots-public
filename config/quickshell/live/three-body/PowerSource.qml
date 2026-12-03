// Mains or battery, for the lock screen (LockContext.qml): { known, onBattery }.
// Read from sysfs, because no UPower daemon runs on this machine: a supply of type "Mains"
// that is online means mains. The supply is found by its type, not its name (ADP1 today,
// macsmc-ac once the T2 macsmc stack replaces the ACPI one). Without any Mains supply, a
// discharging system battery means battery; a machine with neither counts as on mains.
// `dir` can point at a fake tree in tests.
import QtQuick
import Quickshell.Io

Item {
    id: ps
    visible: false
    property string dir: "/sys/class/power_supply"
    property int interval: 3000        // ms between readings (one short-lived /bin/sh each)
    property bool known: false         // false until the first reading (or 1 s without one)
    property bool onBattery: false

    readonly property string script: `
mains=; online=0; discharging=0
for s in "$1"/*; do
  [ -r "$s/type" ] || continue
  read -r t < "$s/type"
  case $t in
    Mains)
      mains=1; o=
      read -r o < "$s/online"
      [ "$o" = 1 ] && online=1 ;;
    Battery)
      # the machine's own battery only: a mouse or keyboard says scope=Device
      sc=; [ -r "$s/scope" ] && read -r sc < "$s/scope"
      [ "$sc" = Device ] && continue
      st=; [ -r "$s/status" ] && read -r st < "$s/status"
      [ "$st" = Discharging ] && discharging=1 ;;
  esac
done
if [ -n "$mains" ]; then [ "$online" = 1 ] && echo mains || echo battery
elif [ "$discharging" = 1 ]; then echo battery
else echo mains
fi`

    function _got(word) {
        if (word !== "mains" && word !== "battery") return;
        onBattery = word === "battery";
        known = true;
    }

    Process {
        id: reader
        command: ["/bin/sh", "-c", ps.script, "sh", ps.dir]
        running: true
        stdout: SplitParser { onRead: line => ps._got(line.trim()) }
    }
    Timer {
        interval: ps.interval; repeat: true; running: true
        onTriggered: if (!reader.running) reader.running = true
    }
    // no answer at all (no /bin/sh, unreadable tree): count as mains rather than wait forever
    Timer { interval: 1000; running: !ps.known; onTriggered: ps.known = true }
}
