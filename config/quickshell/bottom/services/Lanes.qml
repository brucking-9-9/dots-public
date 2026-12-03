pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// mbp13's lane branches for the bar's lanes island (LanesIsland.qml): the
// agents board there (hosts/mbp13/agents/collect.py) scans ~/review-wt and
// the lane reports, sends [[name, commits, state]] down the companion link,
// and companion-feed writes $XDG_RUNTIME_DIR/companion/lanes.json (feed.py
// Lanes). No file = mbp13 not connected or silent for 150 s: ok is false and
// the island hides.
//   ready     commits + a report saying what they are (apply them)
//   commits   commits, no report yet (the lane may still be writing it)
//   working   an agent is in that worktree right now
//   dirty     uncommitted edits, nothing committed
Singleton {
    id: root

    readonly property string path: Quickshell.env("XDG_RUNTIME_DIR") + "/companion/lanes.json"
    property var s: null
    property real now: Date.now() / 1000

    // the feed removes a stale file; the age check covers a feed that died
    readonly property bool ok: s !== null && Array.isArray(s.lanes) && now - (s.t || 0) < 300
    readonly property var lanes: ok ? s.lanes : []
    readonly property var ready: lanes.filter(e => e.state === "ready")
    readonly property int commits: lanes.filter(e => e.state === "commits").length
    readonly property int working: lanes.filter(e => e.state === "working").length
    readonly property bool idle: ready.length === 0 && commits === 0

    // something to look at: the island stays up (Bar.qml); all clear → it tucks below the edge until hovered.
    // No file (mbp13 silent) empties `lanes`, so this is false then too; the island hides anyway.
    // `qs ipc -c bottom call bar lanes due|clear|auto` fakes it (testing)
    property string attentionOverride: ""
    readonly property bool attention: attentionOverride !== "" ? attentionOverride === "due"
        : ready.length > 0 || commits > 0

    function refresh() { file.reload(); }

    FileView {
        id: file
        path: root.path
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const v = JSON.parse(text());
                root.s = v && typeof v === "object" ? v : null;
            } catch (e) {}
        }
        onLoadFailed: root.s = null
    }
    // the feed replaces the file by a rename and deletes it when mbp13 goes
    // quiet; a watch on the old inode misses both, so re-read every 30 s
    Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: {
            root.now = Date.now() / 1000;
            file.reload();
        }
    }
}
