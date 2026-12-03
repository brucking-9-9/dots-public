pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Wallpaper strip backend: awww does the drawing, we remember the choice in
// ~/.local/state/wallpaper/current (niri re-applies it at startup).
//
// Top-level subfolders of the wallpaper dir are the strip's tabs, at any
// depth below: `folders` lists them with counts of everything inside, loose
// files at the top level show under "misc". `folder` is the selection, a
// relative path ("Animated" or "Animated/Abstract"): a tab shows its whole
// tree, `subfolders` (the selected tab's nested folders, also counted
// through) narrow it. It defaults to the tab holding the current wallpaper.
// `visibleFiles` is what the strip renders.
//
// Dynamic wallpapers: Dynamic/Dark/<scene>[-_]dark.png pairs with
// Dynamic/Light/<scene>[-_]light.png (JaKooLit's set; case and separator
// vary per pair). Both dirs fold into ONE "Dynamic" tab with one card per
// pair (the member the current mode shows). A folder can hold its own pairs
// in <folder>/Dynamic/{Dark,Light}/ (e.g. Ultrakill/Dynamic/…): they show in
// that folder's tab, one card per pair, next to its other wallpapers. Picking a card picks the scene;
// the night schedule's phase picks the variant (Config.dynamicDarkPhases →
// Dark, else Light) unless the strip's ◑ dark chip forced one — that hold
// lasts until the next phase change, like the temperature's manual marker.
// Re-checked on every phase change and at startup (wallpaper-apply resolves
// the same way before the bar is up). `current` is always the variant on
// screen.
//
// awww's client decodes and uploads every frame of an animated file before
// the daemon shows it, which for a 4K GIF takes a long time. So: all awww
// calls go through ONE process (a new request kills the one in flight),
// animated files are never previewed on hover, and `busy` tells the strip
// which file is still loading.
//
// Video (mp4/webm/mkv/mov) is not awww's job at all: wallpaper-video.service
// (mpvpaper, quickshell-bottom.nix) plays the remembered file on top of awww,
// which shows the clip's poster frame (<dir>/.thumbs/<name>.jpg, written by
// wallpaper-ingest) underneath — the same poster is the strip's thumbnail.
// Clips are meant to arrive through Animated-stage → wallpaper-ingest
// (Animated-stage/<sub>/x lands in Animated/<sub>/), so the stage dir is not
// scanned. A clip moved by hand gets its thumb from the same script: every
// rescan starts wallpaper-ingest, which backfills them, then scans again. While a clip plays, hover previews are off (they
// would happen behind it).
Singleton {
    id: root

    readonly property string dir: Config.wallpaperDir
    readonly property string stateDir: Config.home + "/.local/state/wallpaper"
    property var files: []        // every image, all folders
    property var folders: []      // [{ name, count }] tabs — name "" = loose top-level files
    property var folderCounts: ({})   // every folder path → files in it and below
    property string folder: ""    // selected folder path (a tab or one of its subfolders)
    readonly property string tab: topOf(folder)
    // the selected tab's nested folders, [{ name: full path, count }]
    readonly property var subfolders: {
        if (tab === "" || tab === dynamicFolder) return [];
        return Object.keys(folderCounts).filter(k => k.startsWith(tab + "/")).sort()
            .map(k => ({ name: k, count: folderCounts[k] }));
    }
    readonly property string dynamicFolder: "Dynamic"
    // one card per Dynamic pair, in whichever tab holds it: the member the
    // current mode wants
    readonly property var visibleFiles: {
        const inTab = files.filter(p => root.inFolder(p, root.folder));
        const dark = root.wantDark, at = {}, out = [];
        for (const p of inTab) {
            const k = root.pairKey(p);
            if (k === "") { out.push(p); continue; }   // not part of a pair: its own card
            if (at[k] === undefined) { at[k] = out.length; out.push(p); }
            else if (root.memberIs(p, dark)) out[at[k]] = p;
        }
        return out;
    }
    // the selected tab holds Dynamic pairs (the strip's ◑ chip shows then)
    readonly property bool tabHasPairs: visibleFiles.some(p => root.isDynamic(p))
    property string current: ""
    property string shown: ""     // what awww is displaying (or loading) right now
    property string busy: ""      // path the awww client is still working on

    function video(p) { return /\.(mp4|webm|mkv|mov)$/i.test(String(p)); }
    function animated(p) { return video(p) || /\.(gif|webp)$/i.test(String(p)); }
    // what the strip (and awww) draw for a file: a clip's poster, else the file
    function thumb(p) {
        p = String(p);
        if (!video(p)) return p;
        const i = p.lastIndexOf("/");
        return p.slice(0, i) + "/.thumbs/" + name(p) + ".jpg";
    }
    function name(p) { return String(p).split("/").pop().replace(/\.[^.]+$/, ""); }
    // what awww shows under a clip while it (re)starts: the full-size first
    // frame (.posters, from wallpaper-ingest), not the 480 px strip thumb,
    // which looked soft stretched to the screen during a Dynamic day/night swap
    function poster(p) {
        p = String(p);
        if (!video(p)) return p;
        const i = p.lastIndexOf("/");
        return p.slice(0, i) + "/.posters/" + name(p) + ".png";
    }
    // "" for a file directly in the wallpaper dir, else its directory relative
    // to it ("Animated/Abstract"). Both members of a Dynamic pair report the
    // folder above their Dynamic dir: "Dynamic" for the top-level
    // Dynamic/{Dark,Light}, "Ultrakill" for Ultrakill/Dynamic/{Dark,Light}
    function folderOf(p) {
        const rel = String(p).slice(root.dir.length + 1);
        if (dynamicBase(p) !== "") {
            const m = /^(?:(.*)\/)?Dynamic\/(?:Dark|Light)\/[^\/]+$/i.exec(rel);
            return m && m[1] ? m[1] : dynamicFolder;
        }
        const i = rel.lastIndexOf("/");
        return i < 0 ? "" : rel.slice(0, i);
    }
    function topOf(f) { return String(f).split("/")[0]; }
    // p sits in folder f or anywhere below it ("" = loose top-level files only)
    function inFolder(p, f) {
        const g = folderOf(p);
        return f === "" ? g === "" : g === f || g.startsWith(f + "/");
    }
    function folderLabel(f) {
        if (f === "") return "misc";
        return f.length > 18 ? f.slice(0, 17) + "…" : f;
    }

    // "beach" for …/Dynamic/Dark/Beach-Dark.png, "" for anything else
    function dynamicBase(p) {
        const m = /\/Dynamic\/(Dark|Light)\/(.+)[-_](dark|light)\.[^.]+$/i.exec(String(p));
        return m ? m[2].toLowerCase() : "";
    }
    function isDynamic(p) { return dynamicBase(p) !== ""; }
    // a pair's identity: its folder and scene name ("" when p is not a member),
    // so two folders can each have a "beach" pair
    function pairKey(p) {
        const b = dynamicBase(p);
        return b === "" ? "" : folderOf(p) + "|" + b;
    }
    function memberIs(p, dark) { return new RegExp("/Dynamic/" + (dark ? "dark" : "light") + "/", "i").test(String(p)); }
    // the pair member the current mode shows (p itself when it is not a pair)
    function variantFor(p) {
        const key = pairKey(p);
        if (!key) return p;
        const hit = files.find(f => root.memberIs(f, root.wantDark) && root.pairKey(f) === key);
        return hit || p;
    }
    property string phaseOverride: ""   // `qs ipc -c bottom call bar dynamic night|day|auto` (testing)
    readonly property string phase: phaseOverride !== "" ? phaseOverride : Night.currentPhase
    property string darkOverride: ""    // "dark" | "light" from the ◑ chip, cleared by the next phase change
    readonly property bool wantDark: darkOverride !== "" ? darkOverride === "dark" : Config.dynamicDarkPhases.indexOf(phase) >= 0
    onPhaseChanged: { darkOverride = ""; syncSoon.restart(); }
    onWantDarkChanged: syncSoon.restart()
    // the ◑ chip flips at once, the wallpaper follows when the clicking stops:
    // every swap is a 2.5 s awww fade plus a wallpaper-accent run, and a burst
    // of toggles would kill and restart both per click
    Timer {
        id: syncSoon
        interval: 200
        onTriggered: root.syncDynamic()
    }
    function toggleDark() { darkOverride = wantDark ? "light" : "dark"; }
    // swap a Dynamic pair's member when the mode asks for the other one
    function syncDynamic() {
        if (!files.length || !current) return;
        const want = variantFor(current);
        if (want !== current) set(want, 1);
    }

    // filter by extension (the dir also holds .zip files and the like); any
    // depth (hidden dirs and the ingest stage skipped)
    Process {
        id: scan
        command: ["find", root.dir, "-mindepth", "1", "-not", "-path", "*/.*", "-not", "-path", "*/Animated-stage/*", "-type", "f", "(",
            "-iname", "*.png", "-o", "-iname", "*.jpg", "-o", "-iname", "*.jpeg",
            "-o", "-iname", "*.gif", "-o", "-iname", "*.webp",
            "-o", "-iname", "*.mp4", "-o", "-iname", "*.webm", "-o", "-iname", "*.mkv", "-o", "-iname", "*.mov", ")"]
        stdout: StdioCollector {
            onStreamFinished: {
                const all = text.split("\n").filter(s => s.length).sort();
                const counts = {}, pairs = {};
                for (const p of all) {
                    const f = root.folderOf(p);
                    const k = root.pairKey(p);
                    if (k !== "") {                   // one per pair
                        if (pairs[k]) continue;
                        pairs[k] = true;
                    }
                    // the folder and each one above it ("Animated/Abstract" → also "Animated")
                    const parts = f === "" ? [""] : f.split("/");
                    for (let i = 1; i <= parts.length; i++) {
                        const k = parts.slice(0, i).join("/");
                        counts[k] = (counts[k] || 0) + 1;
                    }
                }
                // tabs: named folders alphabetically, loose files last
                const names = Object.keys(counts).filter(n => n.indexOf("/") < 0)
                    .sort((a, b) => a === "" ? 1 : b === "" ? -1 : a.localeCompare(b));
                root.files = all;
                root.folderCounts = counts;
                root.folders = names.map(n => ({ name: n, count: counts[n] }));
                root.pickFolder();
                root.syncDynamic();
            }
        }
    }

    // keep the selection valid; prefer the tab holding the current wallpaper
    // (the whole tab, so its siblings in other subfolders show too)
    function pickFolder() {
        const names = folders.map(f => f.name);
        if (names.length === 0) { folder = ""; return; }
        if (current && files.indexOf(current) >= 0 && names.indexOf(topOf(folderOf(current))) >= 0 && !folderPinned) {
            folder = topOf(folderOf(current));
            return;
        }
        if (folderCounts[folder] === undefined) folder = names[0];
    }
    property bool folderPinned: false   // set once the user picks a tab by hand
    function selectFolder(f) { folderPinned = true; folder = f; }

    Process {
        id: query
        // awww only knows a clip's poster, so the remembered pick comes along
        command: ["sh", "-c", 'awww query; printf "saved: %s\n" "$(cat "$1" 2>/dev/null)"', "sh", root.stateDir + "/current"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.match(/image: (.+)$/m);
                const saved = text.match(/^saved: (.+)$/m);
                if (m) {
                    root.current = saved && root.video(saved[1]) ? saved[1].trim() : m[1].trim();
                    root.shown = root.current;
                    root.pickFolder();
                    paletteCheck.running = true;
                    root.syncDynamic();
                }
            }
        }
    }

    // the single awww client; `pending` is applied when it exits (or is killed)
    property var pending: null
    Process {
        id: client
        onExited: {
            root.busy = "";
            if (root.pending) {
                const p = root.pending;
                root.pending = null;
                root.run(p.path, p.dur);
            }
        }
    }

    function run(p, dur) {
        if (client.running) {
            pending = { path: p, dur: dur };
            client.running = false;      // kill the one in flight; onExited starts this one
            return;
        }
        shown = p;
        busy = p;
        // a clip: its poster when ingest made one, else the strip thumb
        client.command = ["sh", "-c", 'img=$1; [ -s "$2" ] && img=$2; exec awww img "$img" --transition-type fade --transition-duration "$3"',
            "sh", thumb(p), poster(p), String(dur)];
        client.running = true;
    }

    Component.onCompleted: rescan()

    function rescan() {
        scan.running = true;
        query.running = true;
        backfill.running = true;
    }
    // wallpaper-ingest (quickshell-bottom.nix) converts anything staged and
    // gives hand-moved clips their thumbs; `start` waits for the oneshot (a
    // staged conversion can take minutes), then the strip scans again so
    // cards that had no thumb yet pick one up
    Process {
        id: backfill
        command: ["systemctl", "--user", "start", "wallpaper-ingest.service"]
        onExited: scan.running = true
    }

    // hover: static images only; animated ones take too long to be a preview
    function preview(p) {
        restoreTimer.stop();
        if (animated(p) || video(current)) return;
        if (p !== shown) run(p, 0.25);
    }

    // the strip's click: always re-applies (a dead clip player restarts)
    function pick(p) { set(p, 0.3, true); }
    // `force` = a user pick; otherwise the remember / clip / accent side
    // effects only run when the wallpaper actually changes
    function set(p, dur, force) {
        restoreTimer.stop();
        p = variantFor(p);               // a Dynamic member → the one the current mode shows
        const changed = p !== current;
        current = p;
        if (p !== shown) run(p, dur || 0.3);
        if (!changed && !force) return;
        // remember for niri's spawn-at-startup line; args via $1/$2 so paths never hit the shell parser
        // then start / stop the clip player, which reads that file
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf "%s\\n" "$2" > "$1/current"; systemctl --user "$3" wallpaper-video.service',
            "sh", stateDir, p, video(p) ? "restart" : "stop"]);
        palette(p);
    }

    // ── clip: playing or still ─────────────────────────────────────────
    // A playing clip keeps the iGPU busy (RC6 79 → 43 %, 300 → ~1000 MHz
    // measured), so by default a clip plays on mains power and holds its
    // first frame (full quality, ~still-image cost) on battery. The ▶ toggle
    // (sys island, and the strip's Animated tab) overrides that either way:
    // still while plugged in, or playing on battery. Like ◑, the override
    // lasts until the power source flips, which puts the default back.
    // wallpaper-video.service reads the override from video-mode ("play" |
    // "still"; no file = by power) on every start; this restarts it.
    readonly property bool onBattery: Sys.batPresent && Sys.batStatus === "Discharging"
    property string videoOverride: ""   // "play" | "still" | "" (by power)
    readonly property bool videoPlays: videoOverride !== "" ? videoOverride === "play" : !onBattery
    readonly property string modeFile: stateDir + "/video-mode"
    FileView {
        path: root.modeFile
        printErrors: false
        onLoaded: {
            const m = text().trim();
            root.videoOverride = m === "play" || m === "still" ? m : "";
        }
        onLoadFailed: root.videoOverride = ""
    }
    function restartVideo() {
        if (video(current)) Quickshell.execDetached(["systemctl", "--user", "restart", "wallpaper-video.service"]);
    }
    function setVideoOverride(m) {
        videoOverride = m;
        Quickshell.execDetached(["sh", "-c",
            'mkdir -p "$(dirname "$1")" && if [ -n "$2" ]; then printf "%s\\n" "$2" > "$1"; else rm -f "$1"; fi; [ "$3" = 1 ] && systemctl --user restart wallpaper-video.service; true',
            "sh", modeFile, m, video(current) ? "1" : "0"]);
    }
    function toggleVideo() { setVideoOverride(videoPlays ? "still" : "play"); }
    // the power source as sampled ("" until Sys's first sample, so a bar
    // restart keeps the override; only a real flip clears it)
    readonly property string power: Sys.ok ? (onBattery ? "battery" : "mains") : ""
    property string lastPower: ""
    onPowerChanged: {
        if (power === "") return;
        if (lastPower !== "" && power !== lastPower) {
            if (videoOverride !== "") setVideoOverride("");   // back to the default, restarts the clip
            else restartVideo();
        }
        lastPower = power;
    }

    // accent colours for Theme's optional follow-wallpaper accent (and niri's
    // focus ring): the wallpaper-accent script from quickshell-bottom.nix
    // writes accent-colors.json atomically, Theme watches it.
    function palette(p) {
        Quickshell.execDetached(["wallpaper-accent", p]);
    }
    // first run after the feature landed: no colours for the current wallpaper yet
    Process {
        id: paletteCheck
        command: ["test", "-s", root.stateDir + "/accent-colors.json"]
        onExited: (code) => { if (code !== 0 && root.current) root.palette(root.current); }
    }

    // called when the pointer leaves a thumbnail; preview() of the next one cancels it
    function restoreSoon() { restoreTimer.restart(); }

    function restore() {
        restoreTimer.stop();
        if (current && shown !== current) run(current, 0.25);
    }

    Timer {
        id: restoreTimer
        interval: 250
        onTriggered: root.restore()
    }
}
