// The picture for one screen: the 3D scene, the HUD over it, and the final lens pass
// (post.frag) over both. It draws one SimDriver; shell.qml puts it in a wallpaper window,
// the lock screen loads it by name behind a Loader (LockSurface.qml), so this file and
// everything under it (Qt Quick 3D, the HUD scripts, the shaders) may be missing or
// broken without the lock noticing more than `failed`.
import QtQuick

Item {
    id: picture
    property var sim: null              // SimDriver
    property string assets              // "file:///…" with textures/ and fonts/
    property real renderScale: 0.75     // 3D render scale
    property bool post: true            // the final lens/sensor pass
    property bool lockMode: false       // on the lock screen: the HUD's own login mock-up stays hidden (LoginPanel.qml is the prompt)
    // the pointer moves the camera: drag and two-finger scroll orbit, pinch and wheel zoom,
    // the view leans towards a moving pointer (CameraInput.qml, into the driver's CameraRig).
    // On where the picture gets the pointer: the lock screen. A plain click is left alone.
    property bool interactive: lockMode
    // The lock screen starts it held: loaded and drawing, but dark, until its lock-in lines
    // are through; then switchOn() shows it the way an old tube comes on (TubeOn.qml), and
    // settle() cuts that short. Not held (the wallpaper), the picture is simply there.
    // The creator's own opening is 2 s of black and a 3 s fade, with the system flying in
    // from behind the camera (in view from 3.3 s on): a tube switching on into that would
    // open onto nothing. So when a held picture switches on, the driver's clock is put
    // forward to openAt (if it is not there yet): the black is all but gone when the line
    // has been drawn, and the last few seconds of the fly-in are what the tube opens onto.
    // 0 leaves the creator's opening whole.
    property bool held: false
    property real openAt: 4.4
    function switchOn() {
        if (tube.lit) return;
        if (openAt > 0 && sim && typeof sim.skipTo === "function") sim.skipTo(openAt);
        tube.switchOn();
    }
    function settle() { tube.settle(); }
    // held: it has been drawn and keeps a steady pace, so it can be switched on (TubeOn.qml `ready`),
    // and the satellite view's first-use costs are paid (see below)
    readonly property bool ready: tube.ready && satDone
    // something this picture needs did not load: the preview carries on without it, the lock drops the scene
    property bool failed: false
    property string failure: ""
    function _postFailed() { failure = "the post pass (post.frag.qsb) did not load"; failed = true; }

    function _takeCamera() { if (interactive && sim && sim.rig && sim.camera === sim.auto) sim.camera = sim.rig; }
    onSimChanged: { _takeCamera(); _wantHud(); _wantLight(); }
    onInteractiveChanged: _takeCamera()
    Component.onCompleted: { _takeCamera(); _wantHud(); _wantLight(); if (unholdNow) satUnheld = true; }

    // ── the satellite view (the planet view; the lock only) ──────────────
    // One satellite for the lock (SimDriver.satLink, SatelliteLink.qml), a view of it per screen here:
    // SatelliteView.qml (its own View3D: sky, suns, the living planet) under the HUD, the sun markers
    // (SatelliteMarkers.qml) over it and a soft halo round the HUD's glyphs (SatelliteHalo.qml). All of
    // it by name, behind Loaders and Qt.createComponent: if any of it is missing, the satellite view is
    // just not there (`satOk` false) and the orbit view is all there is, as before.
    // It is loaded once this picture is made (`made`, set by the lock's surface when its loader has it:
    // not alongside it, which would hold the picture itself back, and with it the lock-in lines). Its
    // first-use costs (the living planet's large shader, the suns', the sky's, its textures, the markers
    // and the halo) are paid only where they cannot be seen (`satHeld`): while the picture is still held
    // dark behind the lock-in lines, or under the veil of the satellite's link (SatelliteLink.qml THE LINK,
    // drawn below). It is drawn there, dark, until it keeps a steady pace (`satWarm`); the picture is not
    // `ready` before that (it is given satWarmCapMs + 2 s, `satWaitOver`, then comes on without it). After
    // that it is hidden and costs nothing until it is entered: only one view is drawn at a time, both only
    // during the short crossfade on the way in or out (while the satellite still sees what the orbit view
    // sees). If the picture comes on before its satellite view is ready (a key or a click during the lock-in
    // lines switches it on at once), what is still loading is dropped, and the first Tab or click on the
    // planet links it: under the veil, a few seconds at most.
    property bool made: false
    onMadeChanged: if (made) { _wantSatellite(); _halo(); _count(); }
    readonly property var link: lockMode && sim ? (sim.satLink ?? null) : null
    function _wantSatellite() { if (lockMode && sim && typeof sim.wantSatellite === "function") sim.wantSatellite(); }
    readonly property real satPresence: link ? link.presence : 0
    readonly property bool satLoaded: satView.status === Loader.Ready && satView.item !== null
    property bool satWarm: false
    property bool satWaitOver: false
    readonly property bool satHeld: !tube.lit || (link !== null && link.veiled)
    property int satWarmCapMs: 2500
    // all of it there: the link's own files (SatelliteLink.filesOk), the view, its markers, the HUD's halo
    readonly property bool satBroken: link !== null && (link.filesMissing !== "" || satViewFailed
                                                        || satMarks.status === Loader.Error || haloFailed)
    property bool satViewFailed: false              // (kept: the loader lets go of the error when it is unloaded)
    readonly property bool satOk: satLoaded && satMarks.status === Loader.Ready && haloEffect !== null
                                  && satWarm && !satBroken
    readonly property bool satDiving: sim ? (sim.diving === true && sim.satDive === true) : false
    // how much of the picture is the satellite view's: 0 orbit view, 1 satellite view (the crossfade on the
    // way in and out: the first 12 % of the trip, while its camera is still about where the orbit view's is).
    // A dive is the satellite's when it had more than half of it (SimDriver.dive()): from mid-crossfade the
    // view that dives takes the rest over the first 12 % of the dive.
    readonly property real satShare: !satOk ? 0
        : !(sim && sim.diving) ? ramp(0, 0.12, satPresence)
        : satDiving ? shareAtDive + (1 - shareAtDive) * ramp(0, 0.12, diveP)
        : shareAtDive * (1 - ramp(0, 0.12, diveP))
    property real shareAtDive: 0
    readonly property bool simDiving: sim ? sim.diving === true : false
    onSimDivingChanged: if (simDiving) shareAtDive = satOk ? ramp(0, 0.12, satPresence) : 0
    readonly property bool satWarming: satLoaded && !satWarm && !satBroken && satHeld
    // (the link sleeps while no screen draws it: SatelliteLink.awake)
    property bool warmCounted: false
    function _countWarm() {
        const want = satWarming && link !== null;
        if (want === warmCounted || (!want && !link)) { if (!link) warmCounted = false; return; }
        link.warming += want ? 1 : -1; warmCounted = want;
    }
    Component.onDestruction: {
        if (bandIn && hudMode) hudMode.bandScreens--;
        if (warmCounted && link) link.warming--;
        if (link) for (const k in counted) if (counted[k]) link[k]--;
    }
    // (down at the end of its dive, under the haze's veil: not drawn any more through the hand-over)
    readonly property bool satDrawn: (satWarming || satShare > 0) && !(satDiving && diveP >= 1)
    readonly property bool orbitDrawn: satShare < 1
    // the satellite's part in `ready`: done when there is none, it failed, it is warm, or its time is up;
    // and once the picture is on, or the lock-in is over (cut short), nothing waits for it any more (a link
    // brings it when it is asked for: `satUnheld`, latched a turn of the event loop later, because both
    // change in the very cascade that `ready` starts (TubeOn.switchOn() and settle() set `lit` at once):
    // a binding on them would loop)
    readonly property bool satDone: !link || satBroken || satWarm || satWaitOver || satUnheld
    property bool satUnheld: false
    readonly property bool unholdNow: tube.lit || (lockCtx !== null && lockCtx.intro === false)
    onUnholdNowChanged: if (unholdNow && !satUnheld) Qt.callLater(() => { picture.satUnheld = true; })
    Timer {     // the whole of it (loading included) gets this long from when the picture was made
        interval: picture.satWarmCapMs + 2000; running: !picture.satDone && !tube.lit
        onTriggered: { picture.satWaitOver = true; console.log("three-body: satellite view not ready in time (it links when asked)"); }
    }
    property int satFrames: 0
    onSatWarmingChanged: { _countWarm(); if (satWarming) { satFrames = 0; satSteady = 0; } }
    property int satSteady: 0
    property real satLastSwap: 0
    Connections {
        target: picture.Window.window
        enabled: picture.satWarming
        function onFrameSwapped() {
            const now = Date.now();
            // (steady: no first-use stall, hundreds of ms; a busy machine's 50-60 ms frames still count)
            if (++picture.satFrames >= 2) picture.satSteady = now - picture.satLastSwap <= 100 ? picture.satSteady + 1 : 0;
            picture.satLastSwap = now;
            if (picture.satSteady >= 6) picture.satWarm = true;
        }
    }
    Timer { interval: picture.satWarmCapMs; running: picture.satWarming; onTriggered: picture.satWarm = true }
    // what the lock asks (LockSurface.qml): can the satellite view be entered now, is it in, the way in and out
    // (every screen's view ready: SatelliteLink.allOk; else the first Tab or click links it)
    function canSatellite() { return satOk && tube.lit && !!sim && !sim.diving && link.allOk && !link.linkBusy; }
    function needsLink() { return !!link && !satBroken && !link.allOk && tube.lit && !!sim && !sim.diving && !link.linking && link.failedViews === 0; }
    function linkBusy() { return !!link && link.linkBusy; }
    function cancelLink() { if (link) link.cancelLink(); }
    // in, or linked first
    function goSatellite() { return canSatellite() ? link.enter() : (needsLink() ? link.startLink() : false); }
    // there is a satellite view, there may still be one (it is loading or warming), or this lock went on
    // without it (left out, see above): Tab is its key all the same (it never brings the panel); only a
    // satellite view that is not there at all (a piece of it missing) leaves Tab as it always was
    // (a view that failed on any screen: the lock goes on as one without a satellite view, every screen)
    function satPossible() { return !!link && !satBroken && link.failedViews === 0; }
    function satInside() { return !!link && satOk && link.inside; }
    function enterSatellite() { return goSatellite(); }
    function leaveSatellite() { return !!link && satOk && link.leave(); }
    function toggleSatellite() { return satInside() ? leaveSatellite() : goSatellite(); }
    // this picture's part in the link's counts (SatelliteLink.views, okViews, failedViews)
    property var counted: ({ views: false, okViews: false, failedViews: false })
    function _count() {
        const want = { views: made && !!link, okViews: satOk && !!link, failedViews: satBroken && !!link };
        const c = Object.assign({}, counted);
        for (const k in want) if (want[k] !== c[k] && link) { link[k] += want[k] ? 1 : -1; c[k] = want[k]; }
        counted = c;
    }
    onSatOkChanged: _count()
    onSatBrokenChanged: _count()
    // Is (x, y) (px in this item) on the planet in the orbit view: where Scene.qml draws it (the camera
    // at (0, 0, 6), the horizontal lens fov), within hitRadius px or two and a half drawn radii
    property real hitRadius: 44
    function planetAt(x, y) { return planetReach(x, y) <= 1; }
    // In the satellite view: the sun under (x, y) (px in this item: its disc, brackets, label or edge arrow,
    // SatelliteMarkers.qml sunAt), or -1; and the way to keep it in frame or let it go (SatelliteRig.qml
    // toggleTrack: true when it started or stopped something). Not while it dives.
    // The HUD's distance rows (γ β α) count as their suns too (Hud.qml distanceRowAt).
    function sunAt(x, y) {
        if (!satInside() || link.sinking) return -1;
        let i = -1;
        if (satMarks.item && satMarks.visible && typeof satMarks.item.sunAt === "function") {
            const p = satMarks.mapFromItem(picture, x, y);
            i = satMarks.item.sunAt(p.x, p.y);
        }
        if (i < 0 && hud.visible && hud.restLevel > 0.3 && typeof hud.distanceRowAt === "function") {
            const q = hud.mapFromItem(picture, x, y);
            i = hud.distanceRowAt(q.x, q.y);
        }
        return i;
    }
    // … only a sun drawn in the picture (its disc or brackets, its label): not an edge arrow, not a distance row. Where
    // it lies over the LIGHT graph, the lock's click tracks it rather than switching the graph (LockSurface.qml)
    function sunDrawnAt(x, y) {
        if (!satInside() || link.sinking || satShare < 0.5 || !satMarks.item || !satMarks.visible || typeof satMarks.item.sunAt !== "function") return -1;
        const p = satMarks.mapFromItem(picture, x, y);
        return satMarks.item.sunAt(p.x, p.y, true);
    }
    // the sun kept in frame now (-1: none), and letting it go (Escape's first step, LockSurface.qml)
    function tracking() { return satInside() && !link.sinking && typeof link.rig.tracking === "number" ? link.rig.tracking : -1; }
    function dropTrack() { if (tracking() < 0) return false; link.rig.track(-1); return true; }
    function toggleTrack(i) { return i >= 0 && satInside() && !link.sinking && typeof link.rig.toggleTrack === "function" && link.rig.toggleTrack(i); }
    // … as a share of that radius (> 1: off it; Infinity: no planet to click)
    function planetReach(x, y) {
        if (!sim || sim.diving || satPresence > 0 || !sim.bodies || sim.bodies.length < 4) return Infinity;
        const b = sim.bodies[3], d = 6 - b.z;
        if (!(d > 0.3)) return Infinity;
        const k = (width / 2) / Math.tan(fov / 2 * Math.PI / 180) / d;
        return Math.hypot(x - (width / 2 + b.x * k), y - (height / 2 - b.y * k)) / Math.max(hitRadius, 2.5 * radii[3] * k);
    }
    property Component haloEffect: null
    property bool haloFailed: false
    function _halo() {          // (the link may be there before this picture is: a second screen's picture)
        if (!link || haloEffect || haloFailed) return;
        const c = Qt.createComponent("SatelliteHalo.qml");
        if (c.status === Component.Ready) haloEffect = c;
        else { haloFailed = true; console.log("three-body: no satellite view (SatelliteHalo.qml did not load)"); }
    }
    onLinkChanged: { _halo(); _countWarm(); _count(); }
    Connections {
        target: picture.link
        ignoreUnknownSignals: true
        function onRestarted() { if (picture.satLoaded) satView.item.world.reset(); }
    }

    // ── the time strip ───────────────────────────────────────────────────
    // Pause, slower, the speed, faster (TimeStrip.qml, by name behind a Loader: a missing file is a picture
    // without one), over the HUD in the orbit view and the satellite view. The rate is the simulation's, so
    // every screen's strip shows and sets the same one (SimDriver.qml timeAction). Pointer only. On the lock
    // the click is routed here by the lock's one click handler (LockSurface.qml: timeAt(), then timeAct()),
    // never while the panel is up; off the lock (the wallpaper, a preview) by the handler at the end of this file.
    // It is there from when the picture is lit until it dives, and not under the satellite link's veil.
    property bool timeStrip: lockMode
    readonly property bool timeLive: timeLoader.status === Loader.Ready && tube.lit && !simDiving
                                     && !(link !== null && link.linking) && hud.introFade > 0.5
    // the strip's button under (x, y) (px in this item): "pause" "slower" "normal" "faster"; "-" on the strip but
    // nothing to act on (a gap between two buttons, or the strip is drawn but its clicks do not count yet: fading
    // in with the HUD, the link's veil lifting): still the strip's click and nobody else's; "" off it
    function timeAt(x, y) {
        const it = timeLoader.item;
        if (!it || typeof it.hit !== "function" || typeof it.on !== "function") return "";
        const p = timeLoader.mapFromItem(picture, x, y);
        if (!it.on(p.x, p.y)) return "";
        return (timeLive ? it.hit(p.x, p.y) : "") || "-";
    }
    function timeAct(name) {
        if (!timeLive) return false;
        if (timeLoader.item) timeLoader.item.woke();
        if (name === "hudlock") return hudMode !== null && hudMode.toggleLock();
        if (name === "hudhide") return hudMode !== null && hudMode.toggleHidden();
        if (!sim || typeof sim.timeAction !== "function") return false;
        return sim.timeAction(name);
    }
    // what moves over the picture keeps off the strip as it does off the HUD's text
    readonly property var timeZones: timeLoader.status === Loader.Ready && timeLoader.item.zone ? [timeLoader.item.zone] : []

    // ── the quiet HUD and the hidden buttons ─────────────────────────────
    // Where the strip is (the lock, the previews: never the wallpaper, which no input reaches) the HUD goes quiet
    // when nothing happens and the buttons hide (HudMode.qml: one state for every screen, the simulation's). Here,
    // per screen: what is input (a pointer move: the handler at the end of this file; a drag, scroll, wheel or pinch:
    // CameraInput; a click or a key: the lock's handlers call hudInput()), and this screen's bottom band (the lower
    // 18 %): the pointer in it brings the buttons, 2.5 s after it leaves they go. The buttons also come by a click on
    // the clock or the years, or a right click (the two-finger tap), which toggle them on every screen (hudToggle()).
    // They are only there while the HUD is not quiet: a resting pointer in the band does not keep them.
    property bool hudControls: timeStrip
    onHudControlsChanged: _wantHud()
    function _wantHud() {
        if (!hudControls || !sim) return;
        if (typeof sim.wantHudMode === "function") sim.wantHudMode();
    }
    readonly property var hudMode: hudControls && sim && sim.hudMode ? sim.hudMode : null
    readonly property real hudQuiet: hudMode ? hudMode.quiet : 0
    readonly property real hudRest: hudMode ? hudMode.restLevel : 1
    readonly property real hudKeep: hudMode ? hudMode.keepLevel : 1
    readonly property real hudBrackets: hudMode ? hudMode.bracketLevel : 1
    readonly property real hudClock: sim ? sim.runtime : 0
    readonly property real bandTop: 0.82
    readonly property real bandLinger: 2.5
    property bool bandIn: false
    property bool bandMuted: false                  // toggled off with the pointer in the band: away until it leaves
    property real bandLeftAt: -1e9
    function _band(inside) {
        if (inside === bandIn) return;
        bandIn = inside;
        if (hudMode) hudMode.bandScreens += inside ? 1 : -1;
        if (!inside) { if (bandMuted) bandMuted = false; else bandLeftAt = hudClock; }
    }
    readonly property bool buttonsShown: !hudMode ? true
        : (hudMode.buttonsOn || (!bandMuted && (bandIn || hudClock - bandLeftAt < bandLinger))) && hudQuiet < 0.5
    property real buttonsLevel: buttonsShown ? 1 : 0
    Behavior on buttonsLevel { NumberAnimation { duration: 200 } }
    // for the lock's handlers (LockSurface.qml): input; can the HUD's gestures act now (lit, not diving, not linking);
    // the clock or the years under (x, y), as drawn; the buttons' toggle
    function hudInput() { if (hudMode) hudMode.input(); }
    // switched on (TubeOn lit): what the lock's right click asks before the picture can count as on the screen
    readonly property bool pictureLit: tube.lit
    function hudLive() { return hudMode !== null && tube.lit && !simDiving && !(link !== null && link.linking) && hud.introFade > 0.5; }
    function clockAt(x, y) {
        if (!hudLive() || typeof hud.clockAt !== "function") return false;
        const q = hud.mapFromItem(picture, x, y);
        return hud.clockAt(q.x, q.y);
    }
    // (a right click puts away whatever buttons are shown; a click on the clock or the years, which sits in the
    // bottom band itself, only puts away buttons it brought: shown by the band, it makes them stay)
    function hudToggle(byClock) {
        if (!hudMode) return false;
        if (byClock ? (hudMode.buttonsOn && buttonsShown) : buttonsShown) { hudMode.setButtons(false); bandLeftAt = -1e9; if (bandIn) bandMuted = true; }
        else { bandMuted = false; hudMode.setButtons(true); }
        return true;
    }
    Connections {
        target: tube
        function onLitChanged() { if (tube.lit && picture.hudMode) picture.hudMode.wake(); }
    }
    // The LIGHT graph under the distance rows (Hud.qml, LightLog.qml): on every picture (lightGraph), the wallpaper too.
    // Where the HUD has its controls (the lock, the previews: hudLive needs the quiet HUD's state, which the wallpaper
    // never makes) a left click on it, as drawn, switches the rows between DIST and LIGHT on every screen (the log is
    // the simulation's): graphAt() for the lock's click handler (and the previews' below), graphToggle() to act. On the
    // wallpaper it is drawn and the rows stay DIST.
    property bool lightGraph: true
    onLightGraphChanged: _wantLight()
    function _wantLight() { if (lightGraph && sim && typeof sim.wantLightLog === "function") sim.wantLightLog(); }
    readonly property var lightLog: lightGraph && sim && sim.lightLog ? sim.lightLog : null
    function graphAt(x, y) {
        if (!lightLog || !hudLive() || typeof hud.lightGraphAt !== "function" || hud.restLevel <= 0.3) return false;
        const q = hud.mapFromItem(picture, x, y);
        return hud.lightGraphAt(q.x, q.y);
    }
    function graphToggle() { return !!lightLog && hudLive() && lightLog.toggle(); }
    // the satellite view's FREE chip (FreeChip.qml): on it, and holding the look free or letting it go
    function freeAt(x, y) {
        if (!satInside() || link.sinking || !freeLoader.item || typeof freeLoader.item.hit !== "function") return false;
        const p = freeLoader.mapFromItem(picture, x, y);
        return freeLoader.item.hit(p.x, p.y);
    }
    function freeAct() { return satInside() && !link.sinking && typeof link.rig.holdFree === "function" && link.rig.holdFree(); }
    readonly property var freeZones: freeLoader.status === Loader.Ready && freeLoader.item.on ? [freeLoader.item.zone] : []

    // ── the dive ─────────────────────────────────────────────────────────
    // The lock screen's way out (LockSurface.qml calls dive(ms) when the lock has been
    // opened): the driver flies the camera at the planet (SimDriver.qml), and here the HUD
    // goes (the markers at once, they were placed for the camera at rest; the rest streaks
    // out past the edges as the camera gathers speed) and the planet's light takes the
    // picture over (DiveHaze.qml), so the last frames are light whatever the camera met.
    // Nobody waits for any of this: whoever asked hands the screen over on its own clock.
    readonly property real diveP: sim && sim.diving ? sim.diveP : 0
    readonly property bool diveAimed: sim ? sim.diveAimed === true : false
    // the planet's radius on this screen, px, once the camera flies at it (0 while a star hides it)
    readonly property real diveDisc: {
        const d = sim && sim.diving && sim.diveSeen ? sim.diveDist : 0;
        if (!(d > 0)) return 0;
        const s = Math.min(0.995, radii[3] / d);
        return s / Math.sqrt(1 - s * s) * (width / 2) / Math.tan(fov / 2 * Math.PI / 180);
    }
    function dive(ms) {
        tube.settle();
        if (sim && typeof sim.dive === "function") sim.dive(ms);
    }
    function ramp(a, b, x) { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); }

    // The sky (Cosmos, in Scene.qml) needs three things from the lock: the HUD's text zones (soft dark patches
    // behind them), whether the login panel is up (the sky dims under it), and when its flicker must wait
    // (the lock-in lines, while the picture is not yet lit; the dive; the panel; and off the lock altogether). The panel is the lock's:
    // LockSurface.qml loads this picture into a Loader inside itself, and its `ctx` (LockContext.qml) says
    // whether the panel is shown. Read only; without a lock around (the wallpaper, previews) it is never up.
    readonly property var lockCtx: parent && parent.parent && parent.parent.ctx !== undefined ? parent.parent.ctx : null
    readonly property bool panelUp: lockCtx ? lockCtx.panelShown === true : false

    readonly property string depth: sim?.depth ?? ""
    readonly property real fov: sim?.fov ?? 50
    readonly property var radii: sim?.radii ?? [0.03, 0.023, 0.016, 0.01]
    readonly property int frame: sim?.frame ?? 0

    TubeOn {
        id: tube
        anchors.fill: parent
        lit: !picture.held

        Item {
            anchors.fill: parent
            // the final pass: post.frag over the scene and the HUD together
            layer.enabled: picture.post && !picture.failed
            layer.effect: ShaderEffect {
                fragmentShader: Qt.resolvedUrl("post.frag.qsb")
                property real time: picture.sim?.runtime ?? 0
                property real aspect: picture.width / Math.max(1, picture.height)
                property real aberration: 0.0016
                // (none by the end of the dive: its light fills the frame evenly, not a grey-edged one)
                property real vignette: 0.7 * (1 - picture.diveP)
                property real grain: 0.045
                property real contrast: 0.18
                // not from inside the handler: turning the layer off destroys this effect
                onStatusChanged: if (status === ShaderEffect.Error) Qt.callLater(picture._postFailed)
            }

            Scene {
                visible: picture.orbitDrawn
                width: parent.width * picture.renderScale; height: parent.height * picture.renderScale
                transformOrigin: Item.TopLeft; scale: 1 / picture.renderScale; smooth: true
                assets: picture.assets
                bodies: picture.sim?.bodies ?? []
                rotX: picture.sim?.rotX ?? 0; rotY: picture.sim?.rotY ?? 0; gjz: picture.sim?.gjz ?? 50
                runtime: picture.sim?.runtime ?? 0
                depth: picture.depth; trails: picture.sim?.trails ?? []; frame: picture.frame
                rawBodies: picture.sim?.rawBodies ?? []; viewTilt: picture.sim?.viewTilt ?? 0
                radii: picture.radii
                fov: picture.fov
                trailFor: picture.sim?.trailFor ?? [false, false, false, true]
                camPos: picture.sim?.camPos ?? Qt.vector3d(0, 0, 6)
                camYaw: picture.sim?.camYaw ?? 0; camPitch: picture.sim?.camPitch ?? 0
                camNear: picture.sim?.camNear ?? 0.01
                dive: picture.diveAimed ? picture.diveP : 0
                hudZones: hud.drawnZones
                panelUp: picture.panelUp
                skyQuiet: !tube.lit || picture.diveP > 0 || picture.panelUp
                skyFlicker: picture.lockMode            // the flicker is the lock's easter egg, not the wallpaper's
            }
            Loader {
                id: satView
                anchors.fill: parent
                asynchronous: true
                // made with its inputs (so its first frame already has them), when there is a satellite
                // (loading only where it cannot be seen; once loaded it stays)
                // (and not begun once the lock is opened: the picture goes soon, with what it has)
                readonly property bool want: picture.made && picture.link !== null && picture.link.filesOk && !picture.satViewFailed
                                             && (kept || (picture.satHeld && !(picture.lockCtx !== null && picture.lockCtx.granted === true)))
                property bool kept: false   // loaded (not on its own status: that would loop through _load())
                onWantChanged: _load()
                Component.onCompleted: _load()
                function _load() {          // (once: asked again while loading it would start over)
                    const has = source.toString() !== "";
                    if (want && !has) setSource(Qt.resolvedUrl("SatelliteView.qml"),
                                                { rig: picture.link.rig, assets: picture.assets, renderScale: picture.renderScale, radii: picture.radii, hudShown: true });
                    else if (!want && has) { kept = false; source = ""; }
                }
                visible: status === Loader.Ready && picture.satDrawn
                opacity: picture.satWarming ? 1 : picture.satShare
                onStatusChanged: if (status === Loader.Error) {
                    Qt.callLater(() => picture.satViewFailed = true);     // (not from inside the load that `want` asked for)
                    console.log("three-body: no satellite view (SatelliteView.qml did not load)");
                }
                onLoaded: {
                    kept = true;
                    const it = item, p = picture, l = picture.link;
                    it.radii = Qt.binding(() => p.radii);
                    it.runtime = Qt.binding(() => p.satDrawn && p.sim ? p.sim.runtime : 0);     // (still while hidden)
                    it.hudZones = Qt.binding(() => hud.drawnZones);
                    it.panelUp = Qt.binding(() => p.panelUp);
                    it.skyQuiet = Qt.binding(() => !tube.lit || p.diveP > 0 || p.panelUp);
                    it.skyFlicker = Qt.binding(() => p.lockMode);
                    // the living planet as the HUD tells it (SatelliteLink.qml: lore and time, once per step)
                    const w = it.world;
                    if (p.sim && p.sim.hudState) w.hudConfig = p.sim.hudState.cfg;
                    w.temperature = Qt.binding(() => typeof l.lore.temperature === "number" ? l.lore.temperature : -20);
                    w.civilized = Qt.binding(() => l.lore.civilized === true);
                    w.hydrated = Qt.binding(() => l.lore.hydrated !== false);
                    w.hudHydrated = Qt.binding(() => l.lore.hudHydrated !== false);
                    w.civCount = Qt.binding(() => l.lore.civCount || 1);
                    w.civAge = Qt.binding(() => l.lore.civAge || 0);
                    w.civCause = Qt.binding(() => l.lore.civCause || "");
                    w.civLastAge = Qt.binding(() => l.lore.civLastAge || 0);
                    w.time = Qt.binding(() => l.worldTime);
                }
            }
            Item {
                id: hudBox
                anchors.fill: parent
                // a soft halo round the HUD's glyphs over the satellite view's bright planet
                layer.enabled: picture.haloEffect !== null && picture.satDrawn
                layer.effect: picture.haloEffect
                Hud {
                    id: hud
                    anchors.fill: parent
                    light: picture.lightLog
                    trackedSun: picture.link && picture.satShare > 0 && typeof picture.link.rig.tracking === "number" ? picture.link.rig.tracking : -1
                    assets: picture.assets
                    out: picture.sim?.hudOut ?? ({})
                    bodies: picture.sim?.bodies ?? []
                    shared: picture.sim?.hudShared ?? ({})
                    spatial: picture.sim?.spatial ?? true
                    underHue: picture.depth.indexOf("grid") >= 0
                    fov: picture.fov
                    radii: picture.radii
                    frame: picture.frame
                    hideLogin: picture.lockMode
                    // the markers that follow the bodies are the orbit view's (the satellite view has its own, below)
                    markers: (1 - picture.ramp(0, 0.1, picture.diveP)) * (1 - picture.satShare)
                    extraZones: picture.timeZones
                    restLevel: picture.hudRest
                    keepLevel: picture.hudKeep
                    bracketLevel: picture.hudBrackets
                    readonly property real go: picture.ramp(0.1, 0.66, picture.diveP)
                    scale: 1 + (picture.diveAimed || picture.satDiving ? 2.6 : 0.25) * go * go
                    opacity: 1 - picture.ramp(0.3, 0.66, picture.diveP)
                    visible: opacity > 0
                }
                // the satellite view's sun markers, where its camera sees the suns
                Loader {
                    id: satMarks
                    anchors.fill: parent
                    readonly property bool want: picture.satLoaded
                    onWantChanged: {
                        const has = source.toString() !== "";
                        if (want && !has) setSource(Qt.resolvedUrl("SatelliteMarkers.qml"), { rig: picture.link.rig, assets: picture.assets, radii: picture.radii });
                        else if (!want && has) source = "";
                    }
                    visible: status === Loader.Ready && picture.satDrawn && !picture.satDiving
                    opacity: picture.satWarming ? 1 : picture.satShare
                    onStatusChanged: if (status === Loader.Error) console.log("three-body: no satellite view (SatelliteMarkers.qml did not load)")
                    onLoaded: {
                        const p = picture;
                        item.bodies = Qt.binding(() => p.link.rig.bodies);
                        item.radii = Qt.binding(() => p.radii);
                        item.zones = Qt.binding(() => hud.textZones.concat(p.timeZones, p.freeZones));
                        // the rows' LIGHT view: the labels read each sun's share of the light, as the rows do
                        if (item.light !== undefined) item.light = Qt.binding(() => p.lightLog);
                        // the quiet HUD: labels go, brackets and arrows stay faint; hidden: none of it (nor its clicks)
                        item.fade = Qt.binding(() => p.hudKeep);
                        item.labelLevel = Qt.binding(() => 1 - p.hudQuiet);
                        item.bracketLevel = Qt.binding(() => 1 - (p.hudMode ? 1 - p.hudMode.faint : 0.7) * p.hudQuiet);
                    }
                }
                Loader {
                    id: timeLoader
                    anchors.fill: parent
                    active: picture.timeStrip
                    source: "TimeStrip.qml"
                    onStatusChanged: if (status === Loader.Error) console.log("three-body: no time strip (TimeStrip.qml did not load)")
                    onLoaded: {
                        const p = picture;
                        item.assets = Qt.binding(() => p.assets);
                        item.rateSetting = Qt.binding(() => p.sim && typeof p.sim.rateSetting === "number" ? p.sim.rateSetting : 1);
                        item.paused = Qt.binding(() => p.sim ? p.sim.paused === true : false);
                        item.live = Qt.binding(() => p.timeLive);
                        item.clock = Qt.binding(() => p.sim && item.paused ? p.sim.runtime : 0);
                        // it comes with the HUD (its opening fade), goes at once when the camera leaves for the dive,
                        // is not there under the link's veil, and steps back under the login panel
                        item.fade = Qt.binding(() => (tube.lit ? 1 : 0) * hud.introFade * (1 - p.ramp(0, 0.1, p.diveP))
                                                     * (1 - linkVeil.level) * (p.panelUp ? 0.5 : 1));
                        // hidden until called (see the quiet HUD above); the PAUSED tag stays with the clock's time: it
                        // stays in the quiet HUD and goes only when the HUD is hidden
                        item.shown = Qt.binding(() => p.buttonsShown);
                        item.reveal = Qt.binding(() => p.buttonsLevel * (1 - p.hudQuiet));
                        item.tagLevel = Qt.binding(() => p.hudKeep);
                        item.hudLocked = Qt.binding(() => p.hudMode !== null && p.hudMode.lockOn);
                        item.hudHidden = Qt.binding(() => p.hudMode !== null && p.hudMode.hidden);
                    }
                }
                Loader {
                    id: freeLoader
                    anchors.fill: parent
                    active: picture.satLoaded
                    source: "FreeChip.qml"
                    onStatusChanged: if (status === Loader.Error) console.log("three-body: no FREE chip (FreeChip.qml did not load)")
                    onLoaded: {
                        const p = picture;
                        item.assets = Qt.binding(() => p.assets);
                        item.rig = Qt.binding(() => p.link ? p.link.rig : null);
                        item.fade = Qt.binding(() => (p.satDiving ? 0 : p.satShare) * hud.introFade * (1 - linkVeil.level) * p.hudRest);
                    }
                }
            }
            Loader {
                anchors.fill: parent
                active: picture.diveP > 0
                source: "DiveHaze.qml"
                onLoaded: {
                    item.p = Qt.binding(() => picture.diveP);
                    // the satellite view's dive ends in the planet's light as the orbit view's aimed one does, with
                    // no ring of air (the ground fills the view already)
                    item.aimed = Qt.binding(() => picture.diveAimed || picture.satDiving);
                    item.disc = Qt.binding(() => picture.satDiving ? 0 : picture.diveDisc);
                    if (item.sink !== undefined) item.sink = Qt.binding(() => picture.satDiving);
                }
            }
        }
    }

    // the satellite's link (SatelliteLink.qml THE LINK): the veil, and its line in the lock-in's style
    // (LockIntro.qml), over everything of the picture; a dive lifts it
    Item {
        id: linkVeil
        anchors.fill: parent
        readonly property var l: picture.link
        readonly property real level: l ? l.veil * (1 - picture.ramp(0, 0.15, picture.diveP)) : 0
        visible: level > 0
        Rectangle { anchors.fill: parent; color: "black"; opacity: linkVeil.level }
        readonly property real k: height / 1600
        FontLoader { id: linkFont; source: picture.assets ? picture.assets + "/fonts/Rajdhani-Medium.otf" : "" }
        readonly property bool faceOk: linkFont.status === FontLoader.Ready
        readonly property real px: Math.max(11, 40 * k * (faceOk ? 1 : 0.82))
        property bool caretOn: true
        Timer { interval: 50; repeat: true; running: linkVeil.visible; onTriggered: linkVeil.caretOn = Date.now() % 420 < 250 }
        component Line: Text {
            color: "#97c3ff"
            font.family: linkVeil.faceOk ? linkFont.name : "monospace"
            font.pixelSize: linkVeil.px
            font.letterSpacing: linkVeil.px * 0.06
            textFormat: Text.PlainText
        }
        Line { id: linkWidest; visible: false; text: "> LINK  satellite ...... LOST" }
        Row {
            x: Math.round((parent.width - linkWidest.implicitWidth) / 2)
            anchors.verticalCenter: parent.verticalCenter
            spacing: linkVeil.px * 0.3
            opacity: linkVeil.level
            visible: linkVeil.l !== null && linkVeil.l.linkTyped !== ""
            Line { text: linkVeil.l ? linkVeil.l.linkTyped : ""; opacity: 0.9 }
            Line {
                readonly property string word: linkVeil.l ? linkVeil.l.linkWord : ""
                visible: word !== ""
                text: word
                color: word === "OK" ? "#00ffc8" : "#ff0055"
            }
            Line { text: "_"; opacity: linkVeil.l && linkVeil.l.linkWord === "" && linkVeil.caretOn ? 0.9 : 0 }
        }
    }

    // the strip comes up while the pointer moves over or near it (TimeStrip.qml pointerAt); the quiet HUD: a move is
    // input, and the bottom band (where the pointer first shows up is in a band or not, but no movement)
    HoverHandler {
        id: hudHover
        enabled: picture.timeStrip
        property real lastX: -1
        property real lastY: -1
        onPointChanged: picture._pointer(point.position.x, point.position.y)
        onHoveredChanged: if (!hovered) picture._band(false)
    }
    function _pointer(x, y) {
        // (Qt repeats the hover on every frame while the picture animates: only a pointer that moved counts)
        if (Math.abs(x - hudHover.lastX) < 0.5 && Math.abs(y - hudHover.lastY) < 0.5) return;
        const first = hudHover.lastX < 0;
        hudHover.lastX = x; hudHover.lastY = y;
        _band(y >= bandTop * height);
        if (bandIn && hudMode) hudMode.near();
        if (first) return;
        const it = timeLoader.item;
        if (it && typeof it.pointerAt === "function") { const q = timeLoader.mapFromItem(picture, x, y); it.pointerAt(q.x, q.y); }
        hudInput();
    }
    // a press at (x, y) (the lock's click handler, before it looks what is under it): a move that came with the press
    // and has not been seen yet (the compositor can hand both over at once) counts first; a pointer resting where it
    // was changes nothing (a hidden button stays hidden)
    function hudPointer(x, y) { if (timeStrip) _pointer(x, y); }
    // off the lock nobody else owns the clicks: the strip's are taken here (a plain click, never a drag), and the
    // buttons' toggle (a right click anywhere, a click on the clock or the years)
    TapHandler {
        enabled: picture.timeStrip && !picture.lockMode
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        gesturePolicy: TapHandler.DragThreshold
        onTapped: (eventPoint, button) => {
            const x = eventPoint.position.x, y = eventPoint.position.y;
            picture.hudPointer(x, y);
            const n = picture.timeAt(x, y), onClock = picture.clockAt(x, y), onGraph = picture.graphAt(x, y);   // (what is drawn before the click wakes the HUD)
            picture.hudInput();
            if (button === Qt.RightButton) { if (picture.hudLive()) picture.hudToggle(); return; }
            if (n !== "") { if (n !== "-") picture.timeAct(n); return; }
            if (onClock) picture.hudToggle(true);
            else if (onGraph) picture.graphToggle();
        }
    }
    // the pointer steers whichever camera is on screen: the satellite's from the moment it is entered
    CameraInput {
        anchors.fill: parent
        enabled: picture.interactive
        onUsed: picture.hudInput()
        rig: picture.interactive && picture.sim ? (picture.satPresence > 0 && picture.link ? picture.link.rig : (picture.sim.rig ?? null)) : null
    }
}
