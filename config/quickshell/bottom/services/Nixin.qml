pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// nixin's numbers for the bar's nixin island (NixinIsland.qml): nixin-state's
// summary.json (home/modules/tools/nixin.nix), rewritten by the daily outdated
// check (nixin-outdated.timer) and the pending refresh (nixin-status.timer /
// .path). See nixin/state.py there for the fields.
//   pending    commits + changed files in the workspace an apply would bring in
//              (commits / files = dirty + untracked are also exposed separately)
//   outdated   installed packages with a newer version (-1: no check yet)
Singleton {
    id: root

    readonly property string path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/nixin/summary.json"
    property var s: null

    readonly property bool ok: s !== null
    readonly property int pending: s && s.pending ? s.pending.count : 0
    readonly property int commits: s && s.pending && s.pending.commits ? s.pending.commits : 0   // unapplied commits
    readonly property int files: s && s.pending ? (s.pending.dirty || 0) + (s.pending.untracked || 0) : 0   // changed + untracked files
    // the running system is not the authoritative HEAD's build: an apply/switch is due
    readonly property bool switchDue: !!(s && s.pending && s.pending.apply)
    readonly property int outdated: s && s.outdated ? s.outdated.count : -1
    readonly property string kernelTo: s && s.outdated && s.outdated.kernel ? s.outdated.kernel.to : ""
    readonly property var errors: s && s.errors ? Object.keys(s.errors) : []
    readonly property string workspace: s && s.pending && s.pending.workspace ? s.pending.workspace : ""

    // something to do: the island stays up (Bar.qml); all clear → it tucks below the edge until hovered.
    // `qs ipc -c bottom call bar nixin due|clear|auto` fakes it (testing)
    property string attentionOverride: ""
    readonly property bool attention: attentionOverride !== "" ? attentionOverride === "due"
        : commits > 0 || files > 0 || switchDue || outdated > 0 || errors.length > 0

    // nixin-gui on the tree the pending count came from (the GUI's Pending page shows the same)
    function openGui() {
        Niri.spawn(["nixin-gui"].concat(workspace !== "" ? ["--config", workspace] : []));
    }
    // both checks now (the units; the outdated one asks GitHub and search.nixos.org)
    function refresh() {
        Quickshell.execDetached(["systemctl", "--user", "start", "--no-block", "nixin-status.service", "nixin-outdated.service"]);
    }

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
    // nixin-state replaces the file by a rename, which a watch on the old
    // inode may miss; a slow re-read covers that (tiny file, local disk)
    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: file.reload()
    }
}
