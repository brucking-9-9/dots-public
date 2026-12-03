pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

// The notification daemon: this singleton owns org.freedesktop.Notifications
// (mako is retired). `live` = notifications still open, `popups` = the ones
// shown top-right by NotifPopups.qml (newest first, at most maxPopups),
// `history` = what was closed, listed under ✉ until cleared (tap re-shows).
// dnd hides popups (still counted and listed) except criticals (urgency 2),
// silent drops the chime; both persist with the history in
// ~/.local/state/quickshell-bottom/notif.json. dnd is on in quiet hours
// (Config.quietHours, 23-08 like mbp13's companion and nixin's toast) or as
// toggled by hand; a manual on/off holds until the schedule next flips, like
// a dragged night light (dndMode scheduled|on|off, dndUntil).
// Entries are plain snapshots {key, id, app, summary, body, urgency 0-2, icon,
// image, time, actions [{id, text}], timeout ms (0 = sticky), deadline (ms
// epoch, 0 = sticky), win, desktop, n} where win is the sender's niri window
// id (x-niri-window hint, 0 = none), n is the live Notification object (null
// for history / restored popups).
// A sender that replaces its notification (replaces_id) only mutates the
// Notification object — the server emits no new signal — so add() watches the
// object's property signals and rebuilds the snapshot under the same key
// (the popup card survives, its timeout restarts).
// Expiry is this service's job, not the popup delegate's: the sweep timer
// expires every entry past its deadline, so ones beyond maxPopups or received
// under dnd still time out. Hovering a card holds its deadline (hold()).
Singleton {
    id: root
    property var live: []
    property var popups: []
    property var closing: []     // keys sliding out (NotifPopups animates, flush removes)
    property var history: []
    property string dndMode: "scheduled"   // scheduled | on | off
    property real dndUntil: 0              // ms epoch a manual mode lapses at; 0 = never (no schedule)
    readonly property bool dnd: dndAt(clock.date)
    // the list header's note: "quiet till 8:00" / "dnd" / "quiet off till 8:00" / ""
    readonly property string dndNote: dndMode === "on" ? "dnd"
        : dndMode === "off" ? "quiet off till " + Qt.formatTime(new Date(dndUntil), "H:mm")
        : dnd ? "quiet till " + Qt.formatTime(new Date(nextChange(clock.date.getTime())), "H:mm") : ""
    property bool silent: false
    property bool loaded: false   // notif.json read (or absent): no save() before, it would drop the history
    property bool clearing: false
    readonly property int pending: live.length + history.length
    readonly property int maxPopups: 5
    readonly property int maxHistory: 60

    NotificationServer {
        id: server
        actionsSupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        imageSupported: true
        persistenceSupported: true
        keepOnReload: true
        onNotification: n => { n.tracked = true; root.add(n, false); }
    }
    // after a hot reload the tracked notifications survive but our handlers don't
    Component.onCompleted: {
        const t = server.trackedNotifications.values;
        for (let i = 0; i < t.length; i++) root.add(t[i], true);
    }

    function iconFor(n) {
        const ic = String(n.appIcon || "");
        if (ic.startsWith("/") || ic.startsWith("file:")) return ic;
        let p = ic ? Quickshell.iconPath(ic, true) : "";
        if (!p && n.desktopEntry) {
            const d = DesktopEntries.byId(n.desktopEntry);
            if (d && d.icon) p = Quickshell.iconPath(d.icon, true);
        }
        return p || "";
    }

    function entry(n) {
        const acts = [];
        for (let i = 0; i < n.actions.length; i++) acts.push({ id: n.actions[i].identifier, text: n.actions[i].text });
        const urg = n.urgency === NotificationUrgency.Critical ? 2 : (n.urgency === NotificationUrgency.Low ? 0 : 1);
        const t = n.expireTimeout;   // -1 = default, 0 = never (critical always sticks)
        const timeout = (urg === 2 || t === 0) ? 0 : (t > 0 ? t : (urg === 0 ? 3500 : 6000));
        const now = Date.now();
        return { key: n.id + "@" + now, id: n.id, app: String(n.appName || ""),
                 summary: String(n.summary || ""), body: String(n.body || ""), urgency: urg,
                 icon: iconFor(n), image: String(n.image || ""), time: now,
                 actions: acts, timeout: timeout, deadline: timeout > 0 ? now + timeout : 0,
                 win: Number(n.hints["x-niri-window"] || 0),
                 desktop: String(n.desktopEntry || ""), n: n };
    }

    // dnd coming on (by hand or at 23:00) clears the cards, a critical stays.
    // Saved for the companion too: feed.py reads notif.json's `dnd`.
    onDndChanged: {
        if (dnd) for (const p of popups.slice()) if (p.urgency < 2) unpop(p.key);
        Qt.callLater(save);
    }
    SystemClock { id: clock; precision: SystemClock.Minutes; onDateChanged: root.lapse() }

    // nixin's reading of H-H (local time): 23-8 wraps midnight, 8-8 is never
    function quietAt(d) {
        const m = /^(\d{1,2})-(\d{1,2})$/.exec(Config.quietHours);
        if (!m) return false;
        const a = Number(m[1]), b = Number(m[2]), h = d.getHours();
        return a > b ? (h >= a || h < b) : (h >= a && h < b);
    }
    // the next top of the hour where quiet hours start or end; 0 = they never do
    function nextChange(ms) {
        const q = quietAt(new Date(ms));
        const d = new Date(ms);
        d.setMinutes(0, 0, 0);
        for (let i = 0; i < 24; i++) {
            d.setHours(d.getHours() + 1);
            if (quietAt(d) !== q) return d.getTime();
        }
        return 0;
    }
    function dndAt(d) { return dndMode === "scheduled" ? quietAt(d) : dndMode === "on"; }
    // add()/refresh() ask the wall clock: the minute tick lags up to a minute
    // after a resume, when apps reconnect and notify in a burst
    function dndNow() { lapse(); return dndAt(new Date()); }
    function lapse() {
        if (dndMode === "scheduled" || dndUntil <= 0 || Date.now() < dndUntil) return;
        dndMode = "scheduled";
        dndUntil = 0;
        Qt.callLater(save);
    }
    // by hand: the opposite of the schedule holds until its next flip; the
    // same as the schedule is just the schedule
    function setDnd(on) {
        const now = Date.now();
        if (on === quietAt(new Date(now))) { dndMode = "scheduled"; dndUntil = 0; }
        else { dndMode = on ? "on" : "off"; dndUntil = nextChange(now); }
    }

    function add(n, quiet) {
        const e = entry(n);
        live = [e].concat(live.filter(x => x.id !== e.id));
        n.closed.connect(reason => root.onClosed(e.id));
        // a replace changes several properties in a row: coalesce into one refresh
        const dirty = () => root.markDirty(e.id);
        for (const s of [n.summaryChanged, n.bodyChanged, n.actionsChanged, n.imageChanged, n.appIconChanged,
                         n.appNameChanged, n.hintsChanged, n.urgencyChanged, n.expireTimeoutChanged]) if (s) s.connect(dirty);
        if (quiet || (e.urgency < 2 && dndNow())) return;   // a critical pops (and chimes) through dnd
        popups = [e].concat(popups.filter(x => x.id !== e.id)).slice(0, maxPopups);
        if (!silent && e.urgency > 0) chime();
    }

    // replaced notification: same key (the card stays put), fresh fields and
    // timeout; back into the popups if it had left them. No chime: replaces
    // are mostly progress updates.
    property var dirtyIds: ({})
    function markDirty(id) { dirtyIds[id] = true; refreshTimer.start(); }
    Timer {
        id: refreshTimer
        interval: 0
        onTriggered: {
            const ids = Object.keys(root.dirtyIds);
            root.dirtyIds = {};
            for (const id of ids) root.refresh(Number(id));
        }
    }
    function refresh(id) {
        const old = live.find(x => x.id === id);
        if (!old || !old.n) return;
        const e = Object.assign(entry(old.n), { key: old.key });
        live = live.map(x => x.id === id ? e : x);
        if (popups.some(x => x.key === e.key)) popups = popups.map(x => x.key === e.key ? e : x);
        else if (e.urgency === 2 || !dndNow()) popups = [e].concat(popups).slice(0, maxPopups);
    }

    // hovering a card freezes its timeout: hold(key, true) notes when,
    // hold(key, false) pushes the deadline on by that long
    property var holds: ({})
    function held(key) { return key in holds; }
    function hold(key, on) {
        if (on) { if (!(key in holds)) holds[key] = Date.now(); return; }
        const start = holds[key];
        if (start === undefined) return;
        delete holds[key];
        const dt = Date.now() - start;
        const bump = x => x.key === key && x.deadline > 0 ? Object.assign({}, x, { deadline: x.deadline + dt }) : x;
        live = live.map(bump);
        popups = popups.map(bump);
    }
    // the sweep: expire what has run out (the server then reports it closed);
    // restored popups have no Notification object and just slide out
    Timer {
        interval: 250
        repeat: true
        running: root.live.some(x => x.deadline > 0) || root.popups.some(x => x.deadline > 0)
        onTriggered: {
            const now = Date.now();
            for (const e of root.live.slice()) if (e.deadline > 0 && e.deadline <= now && !root.held(e.key)) root.expire(e);
            for (const p of root.popups.slice()) if (!p.n && p.deadline > 0 && p.deadline <= now && !root.held(p.key)) root.unpop(p.key);
        }
    }

    function onClosed(id) {
        const e = live.find(x => x.id === id);
        live = live.filter(x => x.id !== id);
        for (const p of popups) if (p.id === id && p.n) unpop(p.key);
        if (e) delete holds[e.key];
        if (!e || clearing || e.n["transient"]) return;
        // keep theme icons (image://icon/…) for the list; image-data blobs die with the process
        const img = e.image.startsWith("image://icon/") ? e.image : "";
        const h = Object.assign({}, e, { n: null, image: img, actions: [], timeout: 0, deadline: 0 });
        history = [h].concat(history).slice(0, maxHistory);
        save();
    }

    // slide-out first (NotifPopups watches `closing`), then drop from the model
    function unpop(key) {
        if (closing.indexOf(key) >= 0 || !popups.some(x => x.key === key)) return;
        closing = closing.concat([key]);
        flush.restart();
    }
    Timer {
        id: flush
        interval: 260
        onTriggered: {
            const c = root.closing;
            root.popups = root.popups.filter(x => c.indexOf(x.key) < 0);
            for (const k of c) delete root.holds[k];
            root.closing = [];
        }
    }

    function expire(e) { if (e.n) e.n.expire(); else unpop(e.key); }
    function dismiss(e) { if (e.n) e.n.dismiss(); else unpop(e.key); }
    function invoke(e, actionId) {
        if (!e.n) return;
        const a = e.n.actions;
        // invoke() closes a non-resident notification itself
        for (let i = 0; i < a.length; i++) if (a[i].identifier === actionId) { a[i].invoke(); break; }
    }
    // The window a notification belongs to: the one its sender named, else the
    // most recently focused window of its app.
    function windowFor(e) {
        const ws = Niri.windows;
        if (e.win) { const w = ws.find(w => w.id === e.win); if (w) return w; }
        const ids = [e.desktop, e.app].map(s => String(s || "").toLowerCase()).filter(s => s.length > 0);
        const m = ws.filter(w => ids.some(id => Niri.sameApp(w.app_id, id))).sort((a, b) => Niri.ts(b) - Niri.ts(a));
        return m.length ? m[0] : null;
    }
    // Jump to that window and close the card. A sender's own "take me there"
    // action wins (it closes the notification itself); no window = no-op.
    function goTo(e) {
        if (e.n) for (const a of e.actions) if (a.id === "default" || a.id === "open") { invoke(e, a.id); return; }
        const w = windowFor(e);
        if (!w) return;
        Quickshell.execDetached(["niri", "msg", "action", "focus-window", "--id", String(w.id)]);
        dismiss(e);
    }
    function dismissAll() { for (const e of live.slice()) if (e.n) e.n.dismiss(); }
    function clear() {
        clearing = true;
        dismissAll();
        history = [];
        save();
        clearDone.restart();
    }
    Timer { id: clearDone; interval: 300; onTriggered: root.clearing = false }

    // re-show a history row as a (detached) popup
    function restore(h) {
        const now = Date.now();
        const p = Object.assign({}, h, { key: h.key + "r" + now, timeout: 6000, deadline: now + 6000, n: null });
        popups = [p].concat(popups).slice(0, maxPopups);
    }

    function toggleDnd() { setDnd(!dndNow()); Qt.callLater(save); }
    function toggleSilent() { silent = !silent; save(); }

    function chime() {
        Quickshell.execDetached(["pw-play", "--media-role=Notification", Config.chime]);
    }

    FileView {
        id: file
        path: Config.home + "/.local/state/quickshell-bottom/notif.json"
        printErrors: false
        onLoaded: {
            // a file from before quiet hours has only the manual flag
            if (["scheduled", "on", "off"].includes(adapter.dndMode)) {
                root.dndMode = adapter.dndMode;
                root.dndUntil = adapter.dndUntil;
            } else root.setDnd(!!adapter.dnd);
            root.silent = !!adapter.silent;
            // a JSON array comes back array-like, not an Array (quickshell 0.3.2):
            // Array.isArray was false, so every start emptied the history
            const h = adapter.history;
            root.history = h && typeof h.length === "number" ? Array.from(h) : [];
            root.loaded = true;
            root.lapse();
        }
        onLoadFailed: root.loaded = true
        JsonAdapter {
            id: adapter
            property bool dnd: false          // the effective state, for feed.py
            property string dndMode: ""
            property real dndUntil: 0
            property bool silent: false
            property var history: []
        }
    }
    function save() {
        if (!loaded) return;
        adapter.dnd = dnd;
        adapter.dndMode = dndMode;
        adapter.dndUntil = dndUntil;
        adapter.silent = silent;
        adapter.history = history;
        file.writeAdapter();
    }
}
