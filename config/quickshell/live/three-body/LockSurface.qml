// One screen of the lock: black, then (when a simulation is handed in) the picture,
// loaded through a Loader so that nothing here depends on Qt Quick 3D, the HUD or the
// post pass; over it the dimmer and the login panel. Keys and clicks go to LockContext.
// Used by LockScreen.qml (a session-lock surface) and lock-preview.qml (a plain window).
//
// The two animations hang on the same two Loaders and on nothing else here:
//   lock-in   typed lines over the black screen (LockIntro.qml, by name behind a Loader)
//             while LockContext says `intro`. The lines come first: the scene is only
//             started once their first character is on the screen, and the picture is built
//             in the background (an asynchronous Loader) and drawn dark until it keeps a
//             steady pace (Picture.qml `ready`); the lines wait for that, then the picture
//             switches on like a tube (switchOn()). A key or click ends both at once.
//   way out   when the lock has been opened with the scene showing, the picture is told
//             so once (Picture.qml dive()) and dives at the planet for as long as the
//             context's `reveal` lasts. Nothing waits for it: the context hands the
//             screen over on its own timers, and what it grabs is whatever shows then.
import QtQuick

Item {
    id: surf
    property var ctx                    // LockContext
    property var sim: null              // the shared simulation (SimDriver.qml) or null: no picture
    property string assets
    property string screenName: ""
    property real renderScale: 0.75
    readonly property bool pictureUp: picture.status === Loader.Ready && picture.item !== null && !picture.item.failed

    Component.onCompleted: { ctx.surfaces++; _load(); _panel(); }
    Component.onDestruction: { ctx.surfaces--; if (counted) ctx.pictures--; if (readyCounted) ctx.picturesReady--; }
    property bool counted: false
    onPictureUpChanged: {
        if (pictureUp && !counted) { counted = true; ctx.pictures++; }
        else if (!pictureUp && counted) { counted = false; ctx.pictures--; }
    }
    // … and ready to be seen: drawn, and keeping a steady pace since (Picture.qml `ready`)
    readonly property bool pictureReady: pictureUp && picture.item.ready === true
    property bool readyCounted: false
    onPictureReadyChanged: {
        if (pictureReady && !readyCounted) { readyCounted = true; ctx.picturesReady++; }
        else if (!pictureReady && readyCounted) { readyCounted = false; ctx.picturesReady--; }
    }

    Rectangle { anchors.fill: parent; color: "black" }

    // This surface is on the screen, has the keyboard, and shows the first of the lock-in
    // lines: the context holds the scene back for that (LockContext.qml `shown`), so that
    // nothing it costs comes before them. It takes the second frame, not the first (keys that
    // come between the two are still lost), and nothing but this asks for a second frame of
    // a black surface; then the lines' first character (LockIntro.qml onScreen), unless
    // there are no lines.
    property int frames: 0
    Connections {
        target: surf.Window.window
        enabled: surf.frames < 2
        function onFrameSwapped() {
            if (++surf.frames < 2) surf.Window.window.update();
            else surf._report();
        }
    }
    readonly property bool linesUp: !intro.active || intro.status === Loader.Error || (intro.item !== null && intro.item.onScreen === true)
    onLinesUpChanged: _report()
    property bool reported: false
    function _report() {
        if (reported || frames < 2 || !linesUp) return;
        reported = true;
        ctx.shownOne();
    }

    // the picture is asked for by name, with its inputs, only when a simulation is there
    readonly property bool wanted: sim !== null && ctx.sceneOk
    onWantedChanged: _load()
    function _load() {
        if (wanted) picture.setSource(Qt.resolvedUrl("Picture.qml"),
                                      { sim: sim, assets: assets, renderScale: renderScale, lockMode: true, held: true });
        else picture.source = "";
    }
    Loader {
        id: picture
        anchors.fill: parent
        asynchronous: true          // built in the background: the lines keep typing meanwhile
        onStatusChanged: if (status === Loader.Error) surf.ctx.sceneFail("the picture did not load")
        // built in the background, it can have failed (the post pass missing) before it is handed over:
        // the Connections below only hear of failures after this
        onLoaded: {
            if (item && item.failed) surf.ctx.sceneFail(item.failure);
            else if (item) item.made = true;        // (Picture.qml: its satellite view is loaded after it)
        }
    }
    Connections {
        target: picture.item
        ignoreUnknownSignals: true
        function onFailedChanged() { if (picture.item.failed) surf.ctx.sceneFail(picture.item.failure); }
    }
    // The picture is loaded held (dark). It switches on when it is ready and the lock-in lines
    // are through: after them on a fresh lock, by itself when it only comes up later (the
    // power was plugged in). Opened while the lines still run, the lock leaves it dark.
    readonly property bool lit: pictureReady && !ctx.intro && (ctx.stage === "locked" || ctx.exitScene)
    onLitChanged: if (lit) picture.item.switchOn()
    function _introOver() { ctx.introEnd(); }

    // the lock-in lines: from the moment the compositor has confirmed the lock, gone with the flag
    Loader {
        id: intro
        anchors.fill: parent
        active: surf.ctx.intro && surf.ctx.armed
        source: "LockIntro.qml"
        // a missing or broken file is the animation over, not the scene failing
        onStatusChanged: if (status === Loader.Error) Qt.callLater(surf._introOver)
        onLoaded: {
            const c = surf.ctx;
            item.assets = surf.assets;
            item.scene = Qt.binding(() => c.sceneFailure !== "" ? "failed" : (c.panelOnly ? "off" : "on"));
            item.simOk = Qt.binding(() => surf.sim !== null);
            item.sceneLoaded = Qt.binding(() => c.surfaces > 0 && c.pictures >= c.surfaces);
            item.pictureOk = Qt.binding(() => c.surfaces > 0 && c.picturesReady >= c.surfaces);
            item.granted = Qt.binding(() => c.granted);
        }
    }
    Connections {
        target: intro.item
        ignoreUnknownSignals: true
        // on the next turn of the event loop: ending the animation unloads what sent this
        function onFinished() { Qt.callLater(surf._introOver); }
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.62 * panel.fade
        visible: opacity > 0
    }
    // The birthday show (LockContext.qml partyWord): a line under the clock and fireworks, over the picture and the
    // dimmer, under the panel. Loaded by name the first time the word is typed: a missing or broken file (or
    // no QtQuick.Particles) is the lock as it always is. It handles no input.
    Loader {
        id: party
        anchors.fill: parent
        active: surf.ctx.partyCount > 0
        source: "BirthdayShow.qml"
        onLoaded: {
            const c = surf.ctx;
            item.assets = surf.assets;
            item.text = Qt.binding(() => c.partyText);
            item.shown = Qt.binding(() => c.stage === "locked" && c.partyHot);
            // over the picture once it is on; on the panel's black (battery, no scene) as it is
            item.live = Qt.binding(() => c.stage === "locked" && c.partyHot && !c.partyPending && (c.panelOnly || surf.lit));
            item.delayMs = Qt.binding(() => c.partyDelayMs);
            item.pending = Qt.binding(() => c.partyPending);
        }
    }
    Connections {
        target: surf.ctx
        function onPartyCountChanged() { if (party.item) party.item.arm(); }
    }
    LoginPanel {
        id: panel
        anchors.fill: parent
        assets: surf.assets
        account: surf.ctx.account
        typed: surf.ctx.buffer.length
        caps: surf.ctx.capsOn
        line1: surf.ctx.notice || "// M31:α-Cen-TR:3:4D12.8.10T15:30"
        line1Strong: surf.ctx.notice !== ""
        line1Alert: surf.ctx.auth === "denied" || surf.ctx.auth === "error"
        line1Ok: surf.ctx.granted
        readonly property string touch: surf.ctx.fingerprint ? surf.ctx.fingerprint.status : ""
        line2: touch || "Local/1st Arm/1S-8p System/Sol-3"
        line2Strong: touch !== ""
        busy: surf.ctx.auth === "checking"
        blink: surf.ctx.typing || !surf.ctx.panelOnly
        inMs: surf.ctx.panelInMs
    }
    // the panel follows the shared state; a click's point belongs to the screen it was on
    function _panel() {
        const c = ctx;
        if (!c.panelShown) {
            if (c.granted) panel.fold(c.panelOutMs);        // the lock was opened: it folds away
            else panel.hide(c.panelHideMs);
            return;
        }
        const o = c.panelOrigin;
        panel.show(typeof o === "string" || c.panelOriginScreen === screenName ? o : "center");
    }
    Connections {
        target: surf.ctx
        function onPanelShownChanged() { surf._panel(); }
        // a key or click: a picture that is still switching on is simply there
        function onHurry() { if (surf.pictureUp) picture.item.settle(); }
    }

    // The field itself: never drawn (the panel shows one star per character). Every surface
    // has one; whichever has the keyboard feeds the shared buffer. It only ever grows or
    // shrinks at its end: the keys that would move its caret are taken away.
    TextInput {
        id: field
        x: -8; y: -8; width: 1; height: 1; opacity: 0
        focus: true
        echoMode: TextInput.NoEcho
        inputMethodHints: Qt.ImhSensitiveData | Qt.ImhHiddenText | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
        maximumLength: 512
        cursorVisible: false
        readOnly: surf.ctx.stage !== "locked" || surf.ctx.auth === "checking"
        onTextChanged: if (text !== surf.ctx.buffer) surf.ctx.buffer = text
        Connections {
            target: surf.ctx
            function onBufferChanged() { if (field.text !== surf.ctx.buffer) field.text = surf.ctx.buffer; }
        }
        Keys.onPressed: event => {
            const c = surf.ctx;
            const k = event.key;
            // The satellite view (Picture.qml): Tab goes in and out, and is never typed nor brings the panel.
            // With the panel up it is ignored (as a click on the planet then is: the panel stays, its idle
            // countdown starts again). While the picture is still on its way Tab ends the lock-in lines and
            // the picture comes on as soon as it can, without waiting for its satellite view (any other key
            // or click switches it on at once). A satellite view that is not ready when the picture is on is
            // linked first (SatelliteLink.qml THE LINK: black, a typed line, then the view); while it is black
            // (or says LOST) Tab waits, Escape calls it off (and hides the panel, if it is up), and any other
            // key or click calls it off and does what it always does. Escape climbs back out of the satellite
            // view (with the panel up it hides the panel first, as always). Where there is none (no picture:
            // on battery; a piece of it missing, on any screen), both keys do what they always did.
            const sat = surf.pictureUp && c.stage === "locked" ? picture.item : null;
            // (a key is input: the quiet HUD comes back, Picture.qml)
            if (sat && typeof sat.hudInput === "function") { try { sat.hudInput(); } catch (e) {} }
            const busy = !!sat && typeof sat.linkBusy === "function" && sat.linkBusy();
            if ((k === Qt.Key_Tab || k === Qt.Key_Backtab) && c.stage === "locked" && c.sceneExpected && !c.panelShown
                    && (!sat || (typeof sat.satPossible === "function" && sat.satPossible()))) {
                if (!sat) { c.introEnd(); c.hurry(); }
                else if (busy) {}
                else if (sat.canSatellite() || sat.needsLink() || sat.satInside()) sat.toggleSatellite();
                else c.introEnd();
                event.accepted = true; return;
            }
            if (k === Qt.Key_Escape && busy) {
                sat.cancelLink();
                if (c.panelShown) c.dismiss();
                event.accepted = true; return;
            }
            if (busy) sat.cancelLink();
            // (in two steps: a sun kept in frame is let go first, the view stays; the next Escape leaves)
            if (k === Qt.Key_Escape && !c.panelShown && sat && typeof sat.satInside === "function" && sat.satInside()) {
                if (!(typeof sat.dropTrack === "function" && sat.dropTrack())) sat.leaveSatellite();
                event.accepted = true; return;
            }
            // an arrow brings the panel in from its side and is never typed
            const side = k === Qt.Key_Left ? "left" : k === Qt.Key_Right ? "right" : k === Qt.Key_Up ? "up" : k === Qt.Key_Down ? "down" : "";
            const hidden = !c.panelShown;
            c.show(side || "center", surf.screenName);
            if (side || c.stage !== "locked") { event.accepted = true; return; }
            if (k === Qt.Key_Escape) { c.dismiss(); event.accepted = true; }
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (!hidden) c.submit(); event.accepted = true; }
            else if (k === Qt.Key_Tab || k === Qt.Key_Backtab || k === Qt.Key_Home || k === Qt.Key_End
                     || k === Qt.Key_PageUp || k === Qt.Key_PageDown) event.accepted = true;
            else if ((event.modifiers & Qt.ControlModifier) && k === Qt.Key_U) { c.buffer = ""; event.accepted = true; }
            // anything else is the field's: a character is typed, also as the first one on the bare scene
        }
    }

    // Pointer: only a plain click (pressed and released within 6 px and 0.4 s) asks for the
    // panel, which then grows out of that point. The handler grabs nothing, so presses,
    // drags, the wheel, pinches and plain movement stay free for handlers on the picture.
    TapHandler {
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        gesturePolicy: TapHandler.DragThreshold
        dragThreshold: 6
        longPressThreshold: 0.4
        // where the planet was when the button went down (it can cross a hundred px a second: the press is
        // where the eye was, the release a moment later)
        property bool planetPressed: false
        property int sunPressed: -1         // … and the sun (satellite view), the same way
        // the sun under a point, -1: none. A hit test that throws must never keep a click from the panel
        function sunHit(sat, x, y) {
            try { return sat && typeof sat.sunAt === "function" ? sat.sunAt(x, y) : -1; } catch (e) { return -1; }
        }
        // the time strip's button under a point ("-": on the strip, on no button), "": not on it. As above:
        // a hit test that throws never keeps a click from the panel
        function timeHit(sat, x, y) {
            try { return sat && typeof sat.timeAt === "function" ? sat.timeAt(x, y) : ""; } catch (e) { return ""; }
        }
        // the quiet HUD's gestures (Picture.qml): the FREE chip under a point, the clock or the years under it, can the
        // HUD act now; the same rule: a hit test that throws is no hit
        function hudHit(sat, f, x, y) {
            try { return !!sat && typeof sat[f] === "function" && sat[f](x, y) === true; } catch (e) { return false; }
        }
        // What was drawn under the press: the release is a moment later, and the press itself is input (a quiet HUD
        // comes back with it): a click acts on what could be seen, never on what was faded out
        property string stripPressed: ""
        property bool freePressed: false
        property bool clockPressed: false
        property bool graphPressed: false
        property int sunDrawnPressed: -1    // a sun drawn in the satellite view's picture (not an edge arrow, not a row)
        onPressedChanged: if (pressed) {
            const sat = surf.pictureUp ? picture.item : null;
            planetPressed = !!sat && typeof sat.planetAt === "function" && sat.planetAt(point.position.x, point.position.y);
            sunPressed = sunHit(sat, point.position.x, point.position.y);
            stripPressed = timeHit(sat, point.position.x, point.position.y);
            freePressed = hudHit(sat, "freeAt", point.position.x, point.position.y);
            clockPressed = hudHit(sat, "clockAt", point.position.x, point.position.y);
            graphPressed = hudHit(sat, "graphAt", point.position.x, point.position.y);
            try { sunDrawnPressed = sat && typeof sat.sunDrawnAt === "function" ? sat.sunDrawnAt(point.position.x, point.position.y) : -1; } catch (e) { sunDrawnPressed = -1; }
            // (then the move that came with the press, if it was not seen yet: the band, input; after the look at what
            // was drawn, so it can never make a button that was not there take this click)
            if (sat && typeof sat.hudPointer === "function") { try { sat.hudPointer(point.position.x, point.position.y); } catch (e) {} }
            if (sat && typeof sat.hudInput === "function") { try { sat.hudInput(); } catch (e) {} }
        }
        onTapped: (eventPoint, button) => {
            field.forceActiveFocus();
            const x = eventPoint.position.x, y = eventPoint.position.y;
            // a click on the planet in the orbit view goes into the satellite view (when this screen has one and
            // the panel is not up); anywhere else, and in the satellite view, a click brings the panel as always
            // (not ready yet: the click links it, see the keys above; during the link a click calls it off).
            // In the satellite view a left click on a sun (its disc, marker, label or edge arrow) keeps it in
            // frame, and on the tracked one lets it go (SatelliteRig.qml toggleTrack); with the panel up it is
            // the panel's, as the planet click is.
            // The time strip (Picture.qml timeAt: pause, slower, the speed, faster) comes before both, under the
            // same rule: with the panel up, or the lock opened, the click is not the strip's. A click on the strip
            // is the strip's whole and nothing else's: it never brings the panel, never counts as input (no
            // show(), no hurry()), never links the satellite or tracks a sun; any button but the left does nothing.
            // The strip's buttons (and the HUD lock and hide buttons beside them) are hidden until called (Picture.qml
            // the quiet HUD): a hidden strip is not there, the click is what a click there always was.
            // THE BUTTONS' TOGGLE, under the same rule (panel down, the lock not opened): a right click anywhere (the
            // two-finger tap) and a left click on the clock or the years line bring the buttons or put them away. Neither
            // ever brings the panel, counts as typing, links the satellite or tracks a sun. A RIGHT CLICK NEVER BRINGS THE
            // PANEL while the picture is on (also while the HUD is still fading in, or has no quiet HUD: then it does
            // nothing). Where there is no picture on the screen it is a click like any other (the user's answers of
            // 2026-11-25; a right click and a two-finger tap are one and the same event, Qt.RightButton):
            //   the lock-in lines, with a scene to come (mains): it ends them (and hurries the picture on), no panel;
            //   the lock-in lines, panel-only (battery; no scene, the scene failed): it ends them and brings the panel;
            //   after the lines, the picture not on yet (not built, or built but not switched on: a black screen): the panel.
            // With the panel up it is the panel's, as every click; after a grant it skips the way out, as every click.
            // THE FREE CHIP (satellite view): a left click holds the free look or lets it go (SatelliteRig.qml holdFree).
            // THE LIGHT GRAPH under the distance rows
            // (Picture.qml graphAt, as drawn at the press: not while the HUD is quiet): a left click switches the rows
            // between DIST and LIGHT, and nothing else (no panel, no typing, no link, no track; the rows themselves still
            // track their suns in the satellite view, and a sun's edge arrow passing over the graph gives way to it).
            // A SUN DRAWN OVER THE GRAPH (satellite view: its disc, brackets or label under the press) is the sun's: the
            // click tracks it (or lets it go), the graph stays as it is; off the sun the graph's click is as above.
            const sat = surf.pictureUp && surf.ctx.stage === "locked" && !surf.ctx.panelShown ? picture.item : null;
            const sun = sat ? (sunPressed >= 0 ? sunPressed : sunHit(sat, x, y)) : -1;
            const strip = sat ? stripPressed : "";
            const live = hudHit(sat, "hudLive", 0, 0);
            if (surf.pictureUp && typeof picture.item.hudInput === "function") { try { picture.item.hudInput(); } catch (e) {} }
            if (surf.pictureUp && typeof picture.item.linkBusy === "function" && picture.item.linkBusy()) {
                picture.item.cancelLink();
                if (sat && button === Qt.RightButton) return;
            }
            else if (button === Qt.RightButton && surf.ctx.stage === "locked" && !surf.ctx.panelShown) {
                const lit = surf.pictureUp && picture.item.pictureLit === true;
                if (sat && live) { try { sat.hudToggle(); } catch (e) {} return; }
                if (surf.ctx.intro && !surf.ctx.panelOnly) { surf.ctx.introEnd(); surf.ctx.hurry(); return; }
                if (!surf.ctx.intro && lit) return;
                // (on to the panel: the lines panel-only, or nothing on the screen yet)
            }
            else if (strip !== "") {
                if (button === Qt.LeftButton && strip !== "-") { try { sat.timeAct(strip); } catch (e) {} }
                return;
            }
            else if (sat && button === Qt.LeftButton && freePressed) { try { sat.freeAct(); } catch (e) {} return; }
            else if (sat && button === Qt.LeftButton && clockPressed && live) { try { sat.hudToggle(true); } catch (e) {} return; }
            else if (sat && button === Qt.LeftButton && graphPressed && live && sunDrawnPressed >= 0 && (() => { try { return sat.toggleTrack(sunDrawnPressed); } catch (e) { return false; } })()) return;
            else if (sat && button === Qt.LeftButton && graphPressed && live) { try { sat.graphToggle(); } catch (e) {} return; }
            else if (sat && button === Qt.LeftButton && sun >= 0 && sat.toggleTrack(sun)) return;
            else if (sat && typeof sat.planetAt === "function" && (sat.canSatellite() || sat.needsLink())
                     && (planetPressed || sat.planetAt(x, y)) && sat.goSatellite()) return;
            surf.ctx.show(Qt.point(x, y), surf.screenName);
        }
    }
    // the pointer shows while it moves and goes away when it rests
    HoverHandler {
        id: hover
        property bool resting: true
        property real lastX: -1
        property real lastY: -1
        cursorShape: resting ? Qt.BlankCursor : Qt.ArrowCursor
        onPointChanged: {
            // Qt repeats the hover on every frame while the picture animates, so only a
            // pointer that moved counts; where it first shows up is not a movement either
            const p = point.position;
            if (Math.abs(p.x - lastX) < 0.5 && Math.abs(p.y - lastY) < 0.5) return;
            const first = lastX < 0;
            lastX = p.x; lastY = p.y;
            if (!first) { resting = false; rest.restart(); }
        }
    }
    Timer { id: rest; interval: 3000; onTriggered: hover.resting = true }

    // The way out. reveal: the scene dives at the planet (told once; the context's timer
    // decides how long that is seen). handoff: this screen's last locked frame, for the
    // overlay that fades out over the desktop.
    Connections {
        target: surf.ctx
        function onStageChanged() {
            if (surf.ctx.stage === "reveal" && surf.ctx.exitScene && surf.pictureUp) picture.item.dive(surf.ctx.revealMs);
            if (surf.ctx.stage !== "handoff" || !surf.ctx.handoffScene) return;
            // grabbed at the surface's own pixel size (Qt applies the screen's scale itself)
            const ok = surf.grabToImage(result => surf.ctx.grabbed(surf.screenName, result));
            if (!ok) surf.ctx.grabbed(surf.screenName, null);
        }
    }
}
