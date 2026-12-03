// What one lock is doing, shared by every screen: the password field, the two ways in
// (PAM and the fingerprint reader), which face shows (scene or panel on black) and the
// way out. LockSurface.qml only forwards keys to this and draws from it.
//
// It imports QtQuick and Quickshell only and knows nothing about the scene: it is told
// whether one is wanted (showScene, the power source) and whether it came up (pictures,
// sceneFail). Rules that keep the screen locked:
//   * `granted` is set in one place, _grant(), which is called from exactly two places:
//     PAM completing with Success, and the fingerprint provider's matched().
//   * `released` (the session lock follows it, LockScreen.qml) is set in one place,
//     _release(), and only once `granted` is true.
//   * every other outcome (wrong password, PAM error, a module asking something this
//     prompt cannot answer, the provider failing) leaves both false.
//   * what is typed is never logged and is forgotten when it has been handed to PAM.
// After a grant the risk is the other way round (staying locked on a cosmetic problem),
// so the exit steps all have time caps and one hard cap releases whatever happens.
// The two animations (the lines when the lock comes on, the scene's dive when it opens)
// are drawn elsewhere and change none of the above: the first is a flag here while the
// stage stays "locked", the second simply happens while `reveal` runs its own timer.
import QtQuick
import Quickshell
import Quickshell.Services.Pam

Scope {
    id: ctx

    // ── set by the entry file ────────────────────────────────────────────
    property string pamConfig: ""            // PAM service; the production entry gives a literal
    property string pamConfigDirectory: ""   // "" = the system's (/etc/pam.d); tests point elsewhere
    property bool showScene: true            // false: the panel on black, whatever the power source
    property QtObject power: null            // { known, onBattery } (PowerSource.qml); null = mains
    property QtObject caps: null             // { on } (CapsLock.qml); null = never shown as on
    property QtObject fingerprint: null      // { start(), stop(), matched(), status } (Fingerprint.qml)
    property string assets: ""               // "file:///…" with textures/ and fonts/
    // files the scene cannot do without: checked before it is started (see sceneOk)
    property var sceneNeeds: ["textures/sky_st2_4k.jpg", "textures/particle_halo.png", "textures/compass_circle_2y.png",
                              "textures/decor_arc_3y.png", "textures/decor_bracket_3f.png"]
    property bool armed: false               // the compositor confirmed the lock

    // ── timings, ms ──────────────────────────────────────────────────────
    property int idleMs: 15000               // the panel goes (and the field is cleared) after this long without input
    property int revealMs: 1200              // after a grant with the scene up: this long for its way out, unless a key or click ends it
    property int panelInMs: 520              // the panel coming (LoginPanel.qml)
    property int panelHideMs: 450            // … and going
    property int panelOutMs: 300             // … and going after a grant; with no scene, black then hands over
    property int sceneFadeMs: 350            // the picture fading out over the desktop
    property int blackFadeMs: 300            // the same from black
    property int handoffMs: 450              // the hand-over's overlays get this long to come up before the lock is released anyway
    property int capMs: 4000                 // from the grant to the release at the very latest
    property int introCapMs: 8000            // the lock-in animation at the very longest

    // ── state ────────────────────────────────────────────────────────────
    property string buffer: ""               // the password field. Never logged.
    property string auth: "idle"             // idle | checking | denied | error
    property bool granted: false
    property bool released: false
    property string stage: "locked"          // locked → reveal → handoff → fading → done
    property bool panelWanted: false         // a key or click asked for the panel (scene mode)
    property bool typing: false              // input in the last few seconds (the caret blinks)
    property bool sceneFailed: false
    property string sceneFailure: ""
    property int pictures: 0                 // surfaces whose picture is up
    property int picturesReady: 0            // … and drawn at a steady pace: it can be shown
    property int surfaces: 0                 // lock surfaces alive
    property var grabs: ({})                 // screen name → grab of its last locked frame, for the hand-over
    property int grabsDone: 0
    property bool overlays: false            // hand-over: the overlay windows may be created
    property int overlaysUp: 0
    property bool exitScene: false           // the way out is the scene's (set at the grant; else the plain fade from black)
    property bool handoffScene: false        // the hand-over shows the picture (else black)

    readonly property string account: Quickshell.env("USER") || Quickshell.env("LOGNAME") || "user"
    readonly property bool powerKnown: power ? power.known : true
    readonly property bool onBattery: power ? power.onBattery : false
    readonly property bool capsOn: caps ? caps.on : false

    // ── the birthday show ────────────────────────────────────────────────
    // The word typed into the password field (all of the field, any case) sets off a line and fireworks on
    // every surface (BirthdayShow.qml, through LockSurface.qml): first a countdown of partyDelayMs under the
    // words SIGNAL PENDING, then the show for partyMs. Typed again, it all starts again from the countdown.
    // It is the only thing that does. The field is only looked at: it is not cleared, changed or submitted,
    // and Return does with it what it always does, so the word can also be the start of the real password.
    readonly property string partyWord: "baba"
    readonly property string partyText: "Happy birthday, Baba"
    property int partyDelayMs: 5000          // the countdown before it
    property int partyMs: 60000
    property int partyCount: 0               // times it was set off in this lock
    property bool partyHot: false            // … and still running (the countdown included)
    property bool partyPending: false        // … in its countdown
    onBufferChanged: {
        if (stage !== "locked" || buffer.length !== partyWord.length || buffer.toLowerCase() !== partyWord) return;
        partyPending = partyDelayMs > 0; partyHot = true; partyCount++;
        partyGo.restart(); partyOff.restart();
    }
    Timer { id: partyGo; interval: Math.max(1, ctx.partyDelayMs); onTriggered: ctx.partyPending = false }
    Timer { id: partyOff; interval: Math.max(0, ctx.partyDelayMs) + ctx.partyMs; onTriggered: ctx.partyHot = false }
    property int assetState: 0               // 0 = still checking, 1 = all there, -1 = something is missing
    // the scene is the face of this lock (it may still be loading)
    readonly property bool sceneExpected: showScene && !sceneFailed && powerKnown && !onBattery && assetState >= 0
    // … and may run now: from the confirmed lock (once its surfaces have shown a frame, see `shown`)
    // until the lock is released (its last frame is the hand-over's)
    readonly property bool sceneOk: sceneExpected && armed && shown && assetState === 1 && !released
    // the panel on black is the face: always visible
    readonly property bool panelOnly: !showScene || sceneFailed || assetState < 0 || (powerKnown && onBattery)
    readonly property bool panelShown: stage === "locked" && !intro && (panelOnly || panelWanted)
    readonly property int fadeMs: handoffScene ? sceneFadeMs : blackFadeMs
    readonly property string notice: granted ? "Access granted"
        : auth === "checking" ? "Verifying…"
        : auth === "denied" ? "Access denied"
        : auth === "error" ? "Authentication unavailable" : ""

    // the reader is asked from the moment the lock is confirmed (whichever of the two is set last)
    function _listen() { if (armed && fingerprint && stage === "locked") fingerprint.start(); }
    onArmedChanged: _listen()
    onFingerprintChanged: _listen()

    // ── the first frame ──────────────────────────────────────────────────
    // A lock surface takes keys once its first frames are on the screen; keys pressed before
    // that go nowhere. So the scene (about 0.3 s of setting up, and its first frames) is not
    // started until every surface says it is there and shows the first of the lock-in lines
    // (shownOne(), from LockSurface.qml), or shownCapMs after the lock was confirmed when that
    // does not come: started at once, it would be what holds those frames back.
    property bool shown: false
    property int shownCount: 0
    property int shownCapMs: 600
    function shownOne() { if (++shownCount >= surfaces) shown = true; }
    Timer { interval: ctx.shownCapMs; running: ctx.armed && !ctx.shown; onTriggered: ctx.shown = true }

    // ── the lock-in animation ────────────────────────────────────────────
    // Cosmetic, and not a stage: the stage is "locked" from the first moment, so the field
    // and the reader work all through it. `intro` only says that the surfaces are still
    // showing their lock-in lines (LockSurface.qml, LockIntro.qml); the panel on black
    // and the picture hold back for that long. It ends when the lines are through
    // (introEnd()), at the first key or click (show()), or introCapMs after the lock was
    // confirmed, whichever comes first, and never starts again: one flag per lock, so a
    // screen or a scene that turns up later does not replay it. A grant leaves it as it
    // is: opened during the lines, the lock goes by the plain fade.
    property bool intro: true
    function introEnd() { intro = false; }
    Timer { interval: ctx.introCapMs; running: ctx.intro && ctx.armed && ctx.stage === "locked"; onTriggered: ctx.intro = false }
    // a key or click: whatever is still arriving on a surface (its picture switching on) is there at once
    signal hurry()

    // ── input (from any surface) ─────────────────────────────────────────
    // show(origin, screen): the one way the panel is asked for. origin says where it comes
    // from (LoginPanel.qml): "left" | "right" | "up" | "down" for the arrow keys, a point
    // on `screen` for a click, "center" for any other key. It only matters when the panel
    // is not up yet; either way the idle countdown starts again. It also ends the lock-in
    // animation (the key or click is then handled as always). After a grant the same call
    // ends the scene's way out: straight to the hand-over.
    property var panelOrigin: "center"
    property string panelOriginScreen: ""
    function show(origin, screen) {
        if (stage === "reveal") { _handoff(); return; }
        if (stage !== "locked") return;
        intro = false;
        hurry();
        if (!panelShown) { panelOrigin = origin || "center"; panelOriginScreen = screen || ""; }
        panelWanted = true; typing = true;
        idle.restart(); typingOff.restart();
    }
    function dismiss() {                      // Escape: clear the field, drop the panel
        if (stage !== "locked" || auth === "checking") return;
        buffer = ""; auth = "idle";
        panelWanted = false;
    }
    function submit() {
        if (stage !== "locked" || !armed || auth === "checking" || buffer.length === 0) return;
        auth = "checking"; _answered = false;
        denyOff.stop();
        if (!pam.start()) _deny("error");
    }
    // Reported from inside the handlers of the very things that then get unloaded (a Loader's
    // status, the picture's `failed`), so the switch itself happens on the next turn of the
    // event loop: destroying an object inside its own signal handler is fatal in Qt.
    function sceneFail(why) {
        if (sceneFailed || sceneFailure !== "") return;
        sceneFailure = why;
        console.log("THREE-BODY-LOCK scene off: " + why);
        failLater.start();
    }
    Timer { id: failLater; interval: 0; onTriggered: ctx.sceneFailed = true }

    // ── the two ways in ──────────────────────────────────────────────────
    property bool _answered: false
    PamContext {
        id: pam
        config: ctx.pamConfig
        configDirectory: ctx.pamConfigDirectory || "/etc/pam.d"
        onPamMessage: {
            if (!responseRequired) return;               // a module's remark: nothing to answer
            if (ctx._answered || ctx.auth !== "checking") {
                // a second question: this prompt has one field, so that is a "no"
                abort(); ctx._deny("error");
                return;
            }
            ctx._answered = true;
            const secret = ctx.buffer;
            ctx.buffer = "";
            respond(secret);
        }
        onCompleted: result => {
            if (result === PamResult.Success && ctx.auth === "checking") ctx._grant("password");
            else ctx._deny("denied");
        }
        onError: error => ctx._deny("error")
    }
    Connections {
        target: ctx.fingerprint
        ignoreUnknownSignals: true
        function onMatched() { ctx._grant("fingerprint"); }
    }

    function _deny(how) {
        if (granted) return;
        buffer = "";
        auth = how;
        denyOff.restart(); idle.restart();
    }
    function _grant(how) {
        if (granted || !armed || stage !== "locked") return;
        granted = true;
        buffer = ""; auth = "idle";
        idle.stop(); denyOff.stop();
        if (fingerprint) fingerprint.stop();
        if (how !== "password" && pam.active) pam.abort();
        console.log("THREE-BODY-LOCK granted (" + how + ")");
        cap.start(); capDue = Date.now() + capMs;
        // with the scene showing, `reveal` lasts as long as the scene's way out is given (the
        // surfaces draw it and only follow the stage); without, or with the scene still held
        // back by the lock-in lines, the panel just goes
        exitScene = picturesReady > 0 && !intro;
        stage = "reveal";
        revealT.interval = exitScene ? revealMs : panelOutMs;
        revealDue = Date.now() + revealT.interval;
        revealT.start();
    }

    // ── the way out ──────────────────────────────────────────────────────
    // reveal → handoff: every surface grabs its last frame (grabbed()), then an overlay layer
    // window per screen shows it (overlayUp()); only then the lock is released, so the desktop
    // appears under a picture that fades instead of popping in. All of it is cosmetic.
    function _handoff() {
        if (stage !== "reveal") return;
        revealT.stop();
        handoffScene = exitScene && pictures > 0;
        stage = "handoff";
        if (surfaces <= 0 || !handoffScene) overlays = true;
        handoffCap.start(); grabCap.start();
        handoffDue = Date.now() + handoffMs; grabDue = Date.now() + grabCap.interval;
    }
    function grabbed(screen, result) {
        if (stage !== "handoff") return;
        if (result) { const g = Object.assign({}, grabs); g[screen] = result; grabs = g; }
        if (++grabsDone >= surfaces) overlays = true;
    }
    function skipHandoff() {                 // for a host with nothing to hand over to (lock-preview.qml)
        if (stage === "handoff") _release();
    }
    function overlayUp() {
        if (stage !== "handoff") return;
        if (++overlaysUp >= Quickshell.screens.length) _release();
    }
    function _release() {
        if (!granted || released) return;
        released = true;
        console.log("THREE-BODY-LOCK released");
        cap.stop(); handoffCap.stop(); grabCap.stop(); revealT.stop();
        stage = "fading";
        fadeT.interval = fadeMs + 120;
        fadeT.start();
    }

    Timer { id: idle; interval: ctx.idleMs; onTriggered: if (ctx.auth !== "checking") { ctx.buffer = ""; ctx.panelWanted = false; } else restart() }
    Timer { id: typingOff; interval: 6000; onTriggered: ctx.typing = false }
    Timer { id: denyOff; interval: 4000; onTriggered: if (ctx.auth === "denied" || ctx.auth === "error") ctx.auth = "idle" }
    Timer { id: revealT; onTriggered: ctx._handoff() }
    // The way out's times on the wall clock: a QML Timer counts the animation clock, which steps one frame
    // interval per drawn frame and so runs slow while the frames do (a costly way out: the satellite view's
    // dive, Picture.qml), so revealT, grabCap, handoffCap and cap alone would hold the last frames that much
    // longer; this looks at the wall clock once a frame, from the grant to the release. (The timers stay,
    // for a way out with no frames at all.)
    property real revealDue: 0
    property real grabDue: 0
    property real handoffDue: 0
    property real capDue: 0
    Timer {
        interval: 16; repeat: true; running: ctx.granted && !ctx.released
        onTriggered: {
            const now = Date.now();
            if (now >= ctx.capDue) { ctx._release(); return; }
            if (ctx.stage === "reveal" && now >= ctx.revealDue) ctx._handoff();
            else if (ctx.stage === "handoff") {
                if (!ctx.overlays && now >= ctx.grabDue) ctx.overlays = true;
                if (now >= ctx.handoffDue) ctx._release();
            }
        }
    }
    Timer { id: grabCap; interval: 400; onTriggered: ctx.overlays = true }
    // An overlay reports itself up with its second frame. Under niri that frame does not come
    // while the session is locked, so there this timer is what releases, every time: it is
    // time spent standing on the lock's last frame, which is why it is short
    Timer { id: handoffCap; interval: ctx.handoffMs; onTriggered: ctx._release() }
    Timer { id: fadeT; onTriggered: ctx.stage = "done" }
    Timer { id: cap; interval: ctx.capMs; onTriggered: ctx._release() }

    // the scene's files, looked at (a few pixels each) before it is started
    function _checkAssets() {
        if (assetState < 0 || !showScene) return;
        let pending = needFont.status !== FontLoader.Ready || needs.count < sceneNeeds.length;
        let missing = !assets || needFont.status === FontLoader.Error ? "fonts/Rajdhani-Medium.otf" : "";
        for (let i = 0; i < needs.count && !missing; i++) {
            const it = needs.itemAt(i);
            if (it && it.status === Image.Error) missing = it.modelData;
            else if (!it || it.status !== Image.Ready) pending = true;
        }
        if (missing) { assetState = -1; sceneFail("assets missing (" + missing + ")"); }
        else if (!pending) assetState = 1;
    }
    Component.onCompleted: { _checkAssets(); _listen(); }
    FontLoader { id: needFont; source: ctx.assets ? ctx.assets + "/fonts/Rajdhani-Medium.otf" : ""; onStatusChanged: ctx._checkAssets() }
    Item {
        visible: false
        Repeater {
            id: needs
            model: ctx.showScene && ctx.assets ? ctx.sceneNeeds : []
            Image {
                required property string modelData
                asynchronous: true
                sourceSize: Qt.size(8, 8)
                source: ctx.assets + "/" + modelData
                onStatusChanged: ctx._checkAssets()
            }
            onItemAdded: ctx._checkAssets()
        }
    }
}
