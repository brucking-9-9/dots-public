.pragma library
// hud.js -- HUD logic of the Wallpaper Engine scene "Three-Body problem" (workshop 3509243656),
// ported from the SceneScripts embedded in scene.json. English branch only.
//
//   import "hud.js" as Hud
//   property var shared: ({})                 // ONE plain JS object, shared with the MAIN (physics) port
//   property var st: Hud.newState()           // optionally Hud.newState({menuinit: true, ...})
//   Hud.init(shared, st)                      // once, before the first frame
//   every frame (the original assumes a 60 Hz tick, see README):
//       var engine = {frametime: dtSeconds, runtime: secondsSinceStart}
//       Hud.stepPre(shared, engine, st)       // objects that sit BEFORE MAIN in the scene (restart button)
//       <MAIN update>                         // physics port: writes xx1..zz4, tj, num, ktime, ylll, kg, rxz, rotX/rotY
//       var out = Hud.stepPost(shared, engine, st)   // everything else, in scene order; out[id] = {text, alpha, ...}
//
// Every scripted property also has its own function (shared, engine, state), named in hud-spec.json.
// They are NOT side-effect free: like the originals they read and write `shared`, and scripts that kept
// module-level variables keep them in `state`. Call each at most once per frame, in scene order -- or
// just call stepPre/stepPost, which do exactly that. `value` (the property's previous value, which WE
// passes into update()) lives in state.el[<id>.<prop>].v.
//
// Comments marked QUIRK are behaviours of the original that look like bugs and are kept verbatim.

// ---------------------------------------------------------------------------------------------
// Configuration = scriptproperties, resolved as: project.json user property -> scene.json -> script default.
// Values below are what a fresh subscriber gets, except `english`, which is forced true (cnen2 defaults
// to false = Chinese).
// ---------------------------------------------------------------------------------------------
function defaultConfig() {
    return {
        english: true,              // cnen2 (project default: false)
        menuinit: false,            // menuinit     "菜单默认打开 Menu init"  -> shared.dd at start
        autorestart: true,          // autorestart  "自动重启 Auto Restart"
        cheatingcheck: false,       // cheatingcheck "物理真实性检查 Cheating check"
        // 日志 (civilization log) thresholds
        logInterval: 5,             // newproperty10
        survivalThreshold: 50,      // t
        lingkongDistance: 0.3,      // newproperty30
        feixingDistance: 2,         // newproperty31
        feixingTemp: -70,           // newproperty41
        collisionDistance: 0.2,     // newproperty42
        rocheLimit: 0.21,           // brfontcoloraaaaaarochelimitt
        lowTempDestruction: -100,   // newproperty43
        highTempDestruction: 200,   // newproperty44
        stableLowTemp: -55,         // newproperty45
        stableHighTemp: 70,         // newproperty46
        // time / temperature
        kt: 10,                     // newproperty26  (10 -> 1 second = 1 year at 60 fps)
        k_temp_dist: 7,             // newproperty69
        sL1: 1.5, sL2: 0.5, sL3: 0.1,   // _111lum_sun, _211lum_sun, _311lum_sun
        // opacities
        tmdyears: 0.5,              // newproperty22  "运行时间 Opacity"
        tmdML1: 1,                  // _19            State line 1
        tmdML2: 0.4,                // _25            State line 2
        tmdML34: 0.5,               // newproperty21  temperature label + value
        tmdMRbar: 0.2,              // newproperty24  distance bars
        tmdMRtext: 1,               // newproperty25  alpha/beta/gamma labels
        logAlpha: [0.3, 0.24, 0.16, 0.1, 0.07, 0.04, 0],   // t1..t7 (CIV STATE, lifetime, note1..note5)
        rankAlpha: [0.4, 0.32, 0.24, 0.16, 0.08, 0.04, 0], // t8, t9, t10, tex4..tex7opacity (static)
        blackPeak: 1,               // newproperty15  black fade opacity
        // texts of the login mock-up
        loginTitle: "<Body,3>",     // customtex1
        loginAccount: "哥白尼",      // newproperty58 (default is Chinese for "Copernicus", in both languages)
        loginPassword: "* * * * * * * *", // newproperty59
        // intro camera distance (object 383, not a HUD object; see introDistance)
        distance: 0,                // distance
        // ---- port-only switches (not in the original) ----
        fpsCompensate: false,       // true: scale the per-frame counters (elapsed years, birth counter) by frametime*60
        escapeLogFix: false,        // true: let the log see the restart edge (see logUpdate)
        // [PORT] the "State : Rehydration" range, hard-coded in the original's text script (9b099e02); named here so
        // the planet (world.js) reads the same numbers
        hydrationLowTemp: -50,
        hydrationHighTemp: 70
    };
}

function newState(overrides) {
    var cfg = defaultConfig();
    if (overrides) { for (var k in overrides) cfg[k] = overrides[k]; }
    return {
        cfg: cfg,
        el: {},                     // per (element id, property): {v: previous value, started/initialized flags, ...}
        time: { xntime: 0, lag: 0 },   // script ee90a762 (elapsed-time text); lag: port-only, see _simRate
        load: { frameCount: 0, universeCount: 0, prevNum: 0, typingFrameCount: 0, currentLine: 0, startFrame: 0 }, // a0f32ef0
        ip:   { frameCount: 0, prevNum: 0, typingFrameCount: 0, currentLine: 0 },                                  // a39f9ad9
        audio: { lastL: 0, lastM: 0, lastH: 0, bands: null },   // 5488f070; bands = 16 floats you provide (see audioUpdate)
        clockHover: false,          // set by clockEnter/clockLeave
        rstLatched: 0,              // port-only, used when cfg.escapeLogFix
        nowMs: null,                // port-only: set to a number to replace Date.now() in the eased fade-ins (tests)
        out: {}
    };
}

// Module-level statements of the original scripts + applyUserProperties of the clock.
function init(shared, state) {
    // 日志 (3e7057a9)
    if (typeof shared.logEntries === 'undefined') {
        shared.logEntries = [];
        shared.civilizationCount = 1;
        shared.lastLogYear = 0;
        shared.suitablePeriodCount = 0;
        shared.civilizationAlive = false;
        shared.lastStates = { lingkong: "", feixing: "", planetCollision: "", starCollision: "", rocheLimit: "", destruction: "", civilizationStart: false };
        shared.civilizationStartTime = 0;
        shared.lastCivilizationLifespan = 0;
        shared.civilizationRecords = [];
        shared.lastRst = 0;
    }
    // 加载信息 (a0f32ef0), uccp (a39f9ad9)
    shared.lot1 = ""; shared.lot2 = ""; shared.lot3 = ""; shared.lot4 = ""; shared.lot5 = ""; shared.lot6 = "";
    shared.ip1 = ""; shared.ip2 = "";
    // 音频按钮 (0dce92e9)
    shared.yp = 1;
    // clock BT visible script (945b4dd6): applyUserProperties runs once at load
    shared.dd = state.cfg.menuinit ? 1 : 0;
    // MAIN does these itself; only filled in here so the HUD can run without it
    if (typeof shared.num === 'undefined') shared.num = 0;
    if (typeof shared.rst === 'undefined') shared.rst = 0;
    if (typeof shared.cfw === 'undefined') shared.cfw = 0;
}

// ---------------------------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------------------------
function _slot(state, key, v0) {
    var s = state.el[key];
    if (!s) { s = { v: v0, started: false, initialized: false, startTime: null, frameCount: 0, cnt: 0 }; state.el[key] = s; }
    return s;
}
function _smoothstepClamped(t) { t = Math.max(0, Math.min(1, t)); return t * t * (3 - 2 * t); }
function _smoothstepRaw(t) { return t * t * (3 - 2 * t); }
function _easeOutCubic(t) { return 1 - Math.pow(1 - t, 3); }
function _easeOutQuart(t) { return 1 - Math.pow(1 - t, 4); }
function _frames(engine, state) { return state.cfg.fpsCompensate ? engine.frametime * 60 : 1; }
// Speed control (port-only). The physics port publishes its speed in shared.simRate (sim.js setRate():
// 1 = the creator's, 0 = paused, 1/64 .. 16). The scripts count SIMULATED time in frames, so the three
// places that do (elapsed years, the civilization birth counter, the phase of the temperature swing)
// advance by that many frames per frame. Everything else in here is the HUD's own animation (fades,
// typing, spinners, the restart sequence on shared.num) and stays on the wall clock. At 1 nothing changes.
function _simRate(shared) { var r = shared.simRate; return (typeof r === 'number' && r >= 0) ? r : 1; }

// Colour helpers for QML: scripts return {x,y,z} in 0..1 like WE's Vec3.
function rgb(c) {
    function h(v) { v = Math.round(Math.max(0, Math.min(1, v)) * 255); return (v < 16 ? "0" : "") + v.toString(16); }
    return "#" + h(c.x) + h(c.y) + h(c.z);
}

// Perspective projection used for every on-screen position in hud-spec.json.
// Camera object 443: eye (0,0,6) looking down -Z, vertical fov 50 deg. Returns fractions of width/height
// (0,0 = top-left). aspect = width/height. See README for the confidence in these constants.
var CAMERA = { z: 6, fovDeg: 50 };
function project(x, y, z, aspect) {
    var d = CAMERA.z - z;
    var hh = d * Math.tan(CAMERA.fovDeg * Math.PI / 360);
    return { x: 0.5 + x / (2 * hh * aspect), y: 0.5 - y / (2 * hh), depth: d, pxPerUnit: 1 / (2 * hh) /* x screenHeight */ };
}

// A) fade gated by shared.dd only (scripts 9ff8a5f2, 3d721fc8, 0d2b2f27, 10752340, 2a472fbb)
function _fadeDd(s, shared, engine, step, cap, atCap) {
    var value = s.v;
    var k = 1 * 1000 * engine.frametime / 30;
    if (!s.started) {
        if (shared.dd !== 1) return (s.v = 0);   // original returns 0 without touching `value`; WE stores the return
        s.started = true;
        value = 0;
    }
    if (shared.dd == 0) {
        if (value > 0) { value -= step * k; }
        else { value = 0; }
    } else {
        if (value < cap) { value += step * k; }
        else { value = atCap; }
    }
    return (s.v = value);
}

// B) menu fade: needs dd===1 (and yp===1 when needYp); step 0.04 (adfe7709 and its twins, fb0f8232, ff1e84f9, 1e33e401)
function _fadeMenu(s, shared, engine, b, needYp) {
    var value = s.v;
    var k = 1 * 1000 * engine.frametime / 30;
    if (!s.started) {
        if (shared.dd !== 1) return (s.v = 0);
        s.started = true;
        value = 0;
    }
    var step = 0.04;
    if (shared.dd === 1 && (!needYp || shared.yp === 1)) {
        if (value < b) { value += step * k; value = Math.min(value, b); }
        else { value = b; }
    } else {
        if (value > 0) { value -= step * k; value = Math.max(value, 0); }
        else { value = 0; }
    }
    return (s.v = value);
}

// B') same, but armed by the first mouse press instead of dd (3cdfd151)
function _fadeMenuArmedByPress(s, shared, engine, b) {
    var value = s.v;
    if (!s.started) {
        if (shared.c_down !== 1) return (s.v = 0);
        s.started = true;
        value = 0;
    }
    var k = 1 * 1000 * engine.frametime / 30;
    var step = 0.04;
    if (shared.dd === 1) {
        if (value < b) { value += step * k; value = Math.min(value, b); }
        else { value = b; }
    } else {
        if (value > 0) { value -= step * k; value = Math.max(value, 0); }
        else { value = 0; }
    }
    return (s.v = value);
}

// C) "while the mouse button is held" fade (56eddddf: plain; e1716525/799dd7bc/5df9fb6c: menuShortcut)
function _fadeDrag(s, shared, engine, step, b, menuShortcut) {
    var value = s.v;
    var k = 1 * 1000 * engine.frametime / 30;
    var a = 0;
    if (menuShortcut) {
        if (shared.dd === 1 && shared.yp === 1) { s.initialized = true; return (s.v = b); }
        if (!s.initialized && shared.c_down !== 1) return (s.v = a);
        if (shared.c_down === 1) s.initialized = true;
    }
    if (shared.c_down === 1) {
        if (value < b) { value += step * k; value = Math.min(value, b); }
    } else {
        if (value > a) { value -= step * k; value = Math.max(value, a); }
    }
    return (s.v = value);
}

// D) hover fade of the body call-outs (8f553311 and twins; ddShortcut for the planet: a0a8fad4, ec007286)
function _fadeHover(s, shared, engine, cretName, ddShortcut) {
    var value = s.v;
    if (engine.runtime < 5) return (s.v = 0);
    var k = 1 * 1000 * engine.frametime / 30;
    if (!s.started) {
        if (shared[cretName] !== 1) return (s.v = 0);
        s.started = true;
        value = 0;
    }
    var step = 0.04;
    var a = 0;
    var b = 0.5;
    if (ddShortcut) {
        if (shared.dd === 1) return (s.v = b);
    }
    if (shared[cretName] == 1) {
        if (value < b) { value += step * k; value = Math.min(value, b); }
    } else {
        if (shared[cretName] == 0 && engine.runtime > 3) { value -= step * k; value = Math.max(value, a); }
        else { value = 0; }
    }
    return (s.v = value);
}

// E) wall-clock eased fade-in, timed from the first call (bd5aaa93 and twins, a26337eb). Uses Date.now().
function _easeDate(state, s, startSec, endSec, a, b) {
    var now = (state.nowMs !== null && state.nowMs !== undefined) ? state.nowMs : Date.now();
    if (s.startTime === null) s.startTime = now;
    var animationStartTime = startSec * 1000;
    var animationEndTime = endSec * 1000;
    var elapsed = now - s.startTime;
    var duration = Math.max(animationEndTime - animationStartTime, 1);
    var value;
    if (elapsed < animationStartTime) value = a;
    else if (elapsed > animationEndTime) value = b;
    else value = a + (b - a) * _easeOutCubic((elapsed - animationStartTime) / duration);
    return (s.v = value);
}

// F1) runtime fade-out: `peak` until startTime, smoothstep to 0 over fadeTime (0dd130ac, 79588a10, f67d78cf, f0239921)
function _fadeOutRuntime(engine, startTime, fadeTime, peak) {
    var currentTime = engine.runtime;
    if (currentTime < startTime) return peak;
    var progress = (currentTime - startTime) / fadeTime;
    if (progress < 1) return peak * (1 - _smoothstepClamped(progress));
    return 0;
}

// F2) shared.num plateau used by the loading screen (71ae40ca, 6486eecc, c482c5bc): 0 -> k over (a-dt..a), hold to b, back over dt
function _numPlateauLoad(shared, k) {
    var a = 90, b = 180, dt = 80;
    var numTransitionX = 0;
    if (shared.num < a && shared.num > (a - dt)) {
        numTransitionX = k * _smoothstepRaw((shared.num - (a - dt)) / dt);
    } else if (shared.num >= a && shared.num < b) {
        numTransitionX = k;
    } else if (shared.num >= b && shared.num <= (b + dt)) {
        numTransitionX = k * (1 - _smoothstepRaw((shared.num - b) / dt));
    }
    return numTransitionX;
}

// ---------------------------------------------------------------------------------------------
// Restart button (objects 1237 / 2054) -- these run BEFORE MAIN in scene order
// ---------------------------------------------------------------------------------------------
// 1237 RST按钮.visible (4694b905). The layer itself is never drawn (visible=false); the script is the
// auto-restart logic. Returns the unchanged `visible` value (false).
function rstButtonUpdate(shared, engine, state) {
    if (!state.cfg.autorestart) { shared.auto = 0; }
    else { shared.auto = 1; }

    if (shared.auto == 1) {            // automatic
        shared.cfw = 0;                // no prompt
        if (shared.tj == 1) { shared.rst = 1; }
        else { shared.rst = 0; }
    } else {                           // manual
        if (shared.tj == 1) { shared.cfw = 1; }   // show the prompt
        else { shared.cfw = 0; }
    }
    if (shared.rst === 1) state.rstLatched = 1;   // port-only bookkeeping for cfg.escapeLogFix
    return false;
}
// 1237 cursorClick
function rstButtonClick(shared) {
    if (shared.cfw == 1) { shared.rst = 1; }
    else { shared.rst = 0; }
}
// 2054 RST文字.alpha (85af5422)
function rstTextAlpha(shared, engine, state) {
    var value;
    if (shared.cfw == 1 && shared.auto == 0) { value = 0.5 + 0.4 * Math.sin(1.3 * engine.runtime); }
    else { value = 0; }
    return value;
}
// 2054 RST文字.text (d6830f33)
function rstText(shared, engine, state) { return '-Restart-'; }

// 317 光标旋转后处理 (0fb71e3e): fullscreen layer, press/release anywhere
function cursorDown(shared) { shared.c_down = 1; shared.c_up = 0; }
function cursorUp(shared) { shared.c_down = 0; shared.c_up = 1; }

// ---------------------------------------------------------------------------------------------
// 345 time -- elapsed simulation time, bottom centre
// ---------------------------------------------------------------------------------------------
// alpha (9ff8a5f2). QUIRK: at the cap the value is set to 0.3, not to the cap, so with the default cap 0.5
// the opacity saw-tooths 0.3 -> 0.5 forever (about 3 Hz at 60 fps) while the menu is open.
function timeAlpha(shared, engine, state) {
    return _fadeDd(_slot(state, "345.alpha", 1.0), shared, engine, 0.02, state.cfg.tmdyears, 0.3);
}
// text (ee90a762). Writes shared.kt and shared.xntime (years). Frame-counted: 1 unit per call
// (times the simulation's speed, see _simRate).
function timeText(shared, engine, state) {
    var TIME_PER_FRAME = 1;
    shared.kt = state.cfg.kt;
    if (typeof shared.xntime === 'undefined') { state.time.xntime = 0; }
    var frameTime = TIME_PER_FRAME * shared.kt / 10 * shared.ktime;
    var simRate = _simRate(shared);
    state.time.xntime += frameTime * _frames(engine, state) * simRate;   // [speed] was without * simRate
    // seconds the simulated clock is behind (below 1x) or ahead of (above) the wall clock; 0 for good at 1x
    state.time.lag = (state.time.lag || 0) + engine.frametime * (1 - simRate);
    shared.xntime = shared.kt / 10 * state.time.xntime * shared.ktime / 60;
    var displayTime;
    if (shared.xntime < 1e8) { displayTime = shared.xntime.toFixed(2); }
    else { displayTime = shared.xntime.toExponential(2); }
    return displayTime + ' Years';
}

// Object 383 (origin script 6eeb0a34) is not a HUD layer, but it owns shared.gjz (MAIN only defaults it to -9):
// the fly-in distance, 50 -> cfg.distance over 8 s, easeOutQuart. Included so the contract is complete.
function introDistance(shared, engine, state) {
    var currentTime = engine.runtime, startTime = 0, duration = 8, startValue = 50, endValue = state.cfg.distance;
    var currentValue;
    if (currentTime < startTime) currentValue = startValue;
    else if (currentTime > startTime + duration) currentValue = endValue;
    else currentValue = startValue + (endValue - startValue) * _easeOutQuart((currentTime - startTime) / duration);
    shared.gjz = currentValue;
    return currentValue;
}

// ---------------------------------------------------------------------------------------------
// 525 罗盘 (compass group) + drag indicators
// ---------------------------------------------------------------------------------------------
// 525.angles (72b6fe50), degrees. Same script rotates the background group 245.
function compassAngles(shared, engine, state) {
    if (!shared.rxz) return { x: 0, y: 0, z: 0 };
    return { x: -shared.rotX, y: shared.rotY, z: 0 };
}
// 2173 / 2192 导航盘 Y轴 (56eddddf) -- layers are visible=false in the scene (dead)
function compassAxisAlpha(shared, engine, state, id) {
    return _fadeDrag(_slot(state, (id || 2173) + ".alpha", 1.0), shared, engine, 0.02, 0.3, false);
}
// 433 导航盘 赤道 color (e1716525) -- visible=false (dead)
function compassEquatorAlpha(shared, engine, state) {
    return _fadeDrag(_slot(state, "433.alpha", 1.0), shared, engine, 0.03, 0.6, true);
}
// 405 sz00png (799dd7bc) -- visible=false (dead)
function compassDotAlpha(shared, engine, state) {
    return _fadeDrag(_slot(state, "405.alpha", 1.0), shared, engine, 0.03, 0.5, true);
}
// 2158 2y ring around the centre (5df9fb6c): 0.3 while the menu is open, otherwise fades in while a button is held
function ringSmallAlpha(shared, engine, state) {
    return _fadeDrag(_slot(state, "2158.alpha", 1.0), shared, engine, 0.03, 0.3, true);
}

// ---------------------------------------------------------------------------------------------
// 1227 日志 -- the civilization engine (3e7057a9). Layer is invisible; its text script fills
// shared.txt1..txt14, shared.userset and the civilization bookkeeping.
// ---------------------------------------------------------------------------------------------
function _formatYear(year) {
    if (year === 0) return "0";
    if (year >= 1e8) {
        var formatted = year.toExponential(2);
        return formatted.replace('e+', '×10⁺').replace('e-', '×10⁻');
    }
    return year.toString();
}
function _formatValue(value) {
    if (Number.isInteger(value)) { return value.toString(); }
    else { return value.toFixed(2); }
}
var _translations = {
    '三日凌空': 'Three Suns Overhead',
    '双日凌空': 'Double Suns Overhead',
    '巨日凌空': 'Giant Sun Overhead',
    '三飞星': 'Three Flying Stars',
    '双飞星': 'Double Flying Stars',
    '飞星': 'Flying Star',
    '恒星1': 'Star 1',
    '恒星2': 'Star 2',
    '恒星3': 'Star 3',
    '行星与{{stars}}相撞': 'Planet collided with {{stars}}',
    '{{stars}}': '{{stars}}',
    '低温': 'Low Temperature',
    '高温': 'High Temperature',
    '未知原因': 'Unknown Cause',
    '天体逃逸': 'Celestial Escape',
    '大撕裂{{stars}}': 'Great Tear by {{stars}}',
    '第{{number}}号文明启动': 'Civilization {{number}} started',
    '第{{number}}号文明毁灭于{{cause}}': 'Civilization {{number}} destroyed by {{cause}}',
    '第{{number}}号文明正在运行': 'Civilization {{number}} active',
    '文明无法生存': 'Civilization cannot survive',
    '文明已存活': 'Civilization survived',
    '上个文明寿命': 'Last civilization lifespan',
    '年': ' years',
    '第{{number}}号文明，存活{{lifespan}}年，毁灭于{{cause}}': 'Civilization {{number}}, survived {{lifespan}} years, destroyed by {{cause}}',
    '文明存活时间排行榜': 'Civilization Longevity Ranking',
    '第{{year}}年，{{event}}': 'Year {{year}}, {{event}}',
    '、': ', ',
    '，': ', '
};
// QUIRK: keys without an English entry come back untranslated ('恒星1与恒星2' etc. -- star/star collisions;
// unreachable anyway because nothing ever writes shared.d12/d13/d23).
function _tr(key, isEnglish, params) {
    var result = (isEnglish && _translations[key]) ? _translations[key] : key;
    if (params) { for (var param in params) result = result.replace('{{' + param + '}}', params[param]); }
    return result;
}

function logUpdate(shared, engine, state) {
    var cfg = state.cfg;
    var currentYear = Math.floor(shared.xntime);
    var logInterval = cfg.logInterval;
    var survivalThreshold = cfg.survivalThreshold;
    var isEnglish = cfg.english;

    var lingkongDistance = cfg.lingkongDistance;
    var feixingDistance = cfg.feixingDistance;
    var feixingTemp = cfg.feixingTemp;
    var collisionDistance = cfg.collisionDistance;
    var rocheLimit = cfg.rocheLimit;
    var lowTempDestruction = cfg.lowTempDestruction;
    var highTempDestruction = cfg.highTempDestruction;

    var userSetParts = [
        'Ht:' + _formatValue(highTempDestruction) + ' Lt:' + _formatValue(lowTempDestruction),
        'O:' + _formatValue(lingkongDistance) + ' F:' + _formatValue(feixingDistance) + ' Ft:' + _formatValue(feixingTemp),
        'Ro:' + _formatValue(rocheLimit) + ' Cd:' + _formatValue(collisionDistance),
        'dt:' + _formatValue(logInterval) + ' n:' + _formatValue(survivalThreshold)
    ];
    if (typeof shared.kt !== 'undefined') { userSetParts.push('KT:' + _formatValue(shared.kt)); }
    else { userSetParts.push('KT:0'); }
    shared.userset = userSetParts.join(" / ");

    // restart edge (0 -> 1).
    // QUIRK: in scene order RST按钮 sets shared.rst=1, MAIN consumes it (rst=0) and only then this script runs,
    // so it never sees the edge and "Celestial Escape" is never logged. cfg.escapeLogFix=true feeds it the
    // value latched in rstButtonUpdate/rstButtonClick instead (what the code evidently intends).
    var rstNow = shared.rst;
    if (cfg.escapeLogFix) { rstNow = (state.rstLatched === 1 || shared.rst === 1) ? 1 : 0; state.rstLatched = 0; }
    var rstJump = false;
    if (shared.lastRst === 0 && rstNow === 1) { rstJump = true; }
    shared.lastRst = rstNow;

    // shared.tem is a STRING here ("-12.34", written by temValueText); the comparisons coerce it.
    var isSuitable = (shared.tem >= lowTempDestruction) && (shared.tem <= highTempDestruction);

    var civilizationStateChanged = false;
    var civilizationStarted = false;
    var destructionEvent = "";

    function recordDeath(cause) {
        destructionEvent = cause;
        shared.civilizationAlive = false;
        shared.lastCivilizationLifespan = currentYear - shared.civilizationStartTime;
        shared.civilizationRecords.push({
            number: shared.civilizationCount,
            lifespan: shared.lastCivilizationLifespan,
            destructionEvent: destructionEvent,
            text: shared.text
        });
        shared.civilizationCount++;
        civilizationStateChanged = true;
    }

    if (rstJump && shared.civilizationAlive) {
        recordDeath(_tr('天体逃逸', isEnglish));
        shared.suitablePeriodCount = 0;
    }

    if (isSuitable && !rstJump) {
        shared.suitablePeriodCount += _frames(engine, state) * _simRate(shared);   // [speed] was without * _simRate
        if (!shared.civilizationAlive && shared.suitablePeriodCount >= survivalThreshold) {
            shared.civilizationAlive = true;
            shared.suitablePeriodCount = 0;
            civilizationStateChanged = true;
            civilizationStarted = true;
            shared.civilizationStartTime = currentYear;
        }
    } else if (!rstJump) {
        shared.suitablePeriodCount = 0;
    }

    var currentStates = { lingkong: "", feixing: "", planetCollision: "", starCollision: "", rocheLimit: "", destruction: "" };

    // 0. Roche limit ("great tear") -- immediate destruction
    // QUIRK: a civilization born this very frame (above) can die here in the same frame; the log then says
    // "Civilization N+1 started" for it, and this repeats every survivalThreshold frames while the planet
    // stays inside the limit at a tolerable temperature.
    var rocheEvents = [];
    if (shared.d14 < rocheLimit) rocheEvents.push(_tr('恒星1', isEnglish));
    if (shared.d24 < rocheLimit) rocheEvents.push(_tr('恒星2', isEnglish));
    if (shared.d34 < rocheLimit) rocheEvents.push(_tr('恒星3', isEnglish));
    if (rocheEvents.length > 0) {
        currentStates.rocheLimit = _tr('大撕裂{{stars}}', isEnglish, { stars: rocheEvents.join(_tr('、', isEnglish)) });
        if (shared.civilizationAlive) { recordDeath(currentStates.rocheLimit); }
    }

    // 1. planet/star collision -- immediate destruction
    var collisionEvents = [];
    if (shared.d14 < collisionDistance) collisionEvents.push(_tr('恒星1', isEnglish));
    if (shared.d24 < collisionDistance) collisionEvents.push(_tr('恒星2', isEnglish));
    if (shared.d34 < collisionDistance) collisionEvents.push(_tr('恒星3', isEnglish));
    if (collisionEvents.length > 0 && !destructionEvent) {
        currentStates.planetCollision = _tr('行星与{{stars}}相撞', isEnglish, { stars: collisionEvents.join(_tr('、', isEnglish)) });
        if (shared.civilizationAlive) { recordDeath(currentStates.planetCollision); }
    }

    // 2. suns overhead
    var lingkongCount = [shared.d14, shared.d24, shared.d34].filter(function (d) { return d < lingkongDistance; }).length;
    if (lingkongCount > 0 && !destructionEvent) {
        if (lingkongCount === 3) currentStates.lingkong = _tr('三日凌空', isEnglish);
        else if (lingkongCount === 2) currentStates.lingkong = _tr('双日凌空', isEnglish);
        else currentStates.lingkong = _tr('巨日凌空', isEnglish);
    }

    // 3. flying stars
    var feixingCount = (shared.tem < feixingTemp) ?
        [shared.d14, shared.d24, shared.d34].filter(function (d) { return d > feixingDistance; }).length : 0;
    if (feixingCount > 0 && !destructionEvent) {
        if (feixingCount === 3) currentStates.feixing = _tr('三飞星', isEnglish);
        else if (feixingCount === 2) currentStates.feixing = _tr('双飞星', isEnglish);
        else currentStates.feixing = _tr('飞星', isEnglish);
    }

    // 4. star/star collision (QUIRK: shared.d12/d13/d23 are never written -> never fires)
    var starCollisions = [];
    if (shared.d12 < collisionDistance) starCollisions.push(_tr('恒星1与恒星2', isEnglish));
    if (shared.d13 < collisionDistance) starCollisions.push(_tr('恒星1与恒星3', isEnglish));
    if (shared.d23 < collisionDistance) starCollisions.push(_tr('恒星2与恒星3', isEnglish));
    if (starCollisions.length > 0 && !destructionEvent) {
        currentStates.starCollision = starCollisions.join(_tr('，', isEnglish));
        if (shared.civilizationAlive) { recordDeath(currentStates.starCollision); }
    }

    // 5. temperature
    if (!rstJump && shared.civilizationAlive && !destructionEvent &&
        (shared.tem < lowTempDestruction || shared.tem > highTempDestruction)) {
        var tempDestruction = "";
        if (shared.tem < lowTempDestruction) { tempDestruction = _tr('低温', isEnglish); }
        else if (shared.tem > highTempDestruction) { tempDestruction = _tr('高温', isEnglish); }
        if (currentStates.lingkong) { recordDeath(currentStates.lingkong); }
        else if (currentStates.feixing) { recordDeath(currentStates.feixing); }
        else { recordDeath(tempDestruction); }
    }

    // log entries
    if (currentYear >= shared.lastLogYear + logInterval || civilizationStateChanged) {
        var shouldLog = false;
        var stateChanges = [];
        if (shared.civilizationAlive || civilizationStateChanged) {
            var keys = ['rocheLimit', 'lingkong', 'feixing', 'planetCollision', 'starCollision'];
            for (var ki = 0; ki < keys.length; ki++) {
                var key = keys[ki];
                if (currentStates[key] !== shared.lastStates[key]) {
                    if (currentStates[key]) stateChanges.push(currentStates[key]);
                    shared.lastStates[key] = currentStates[key];
                    shouldLog = true;
                }
            }
        }
        if (civilizationStateChanged) {
            if (civilizationStarted) {
                stateChanges.push(_tr('第{{number}}号文明启动', isEnglish, { number: shared.civilizationCount }));
            } else {
                stateChanges.push(_tr('第{{number}}号文明毁灭于{{cause}}', isEnglish, {
                    number: shared.civilizationCount - 1,
                    cause: destructionEvent || _tr('未知原因', isEnglish)
                }));
            }
            shouldLog = true;
        }
        if (shouldLog && stateChanges.length > 0) {
            var logEntry = _tr('第{{year}}年，{{event}}', isEnglish, {
                year: _formatYear(currentYear),
                event: stateChanges.join(_tr('，', isEnglish))
            });
            shared.logEntries.unshift(logEntry);
            if (shared.logEntries.length > 5) { shared.logEntries.pop(); }
        }
        shared.lastLogYear = currentYear;
    }

    // [PORT] The records only grow (a civilization is recorded when it dies, and a record never
    // changes after that), and over a long lock they number in the thousands: the lookup below
    // and the leaderboard further down are redone only when the records or the count change,
    // not at every logic frame. Same results: a record that matches the running civilization
    // (none does, it gets its record when it dies) still has its lifespan updated, and the
    // leaderboard is then redone every frame as before.
    var lb = state.leaderboard || (state.leaderboard = { recs: null, n: -1, count: -1, current: null, top: [] });
    var recs = shared.civilizationRecords;
    var recsChanged = lb.recs !== recs || lb.n !== recs.length || lb.count !== shared.civilizationCount;
    if (recsChanged) {
        lb.recs = recs; lb.n = recs.length; lb.count = shared.civilizationCount;
        lb.current = recs.find(function (record) { return record.number === shared.civilizationCount; }) || null;
    }
    if (shared.civilizationAlive) {
        var currentRecord = lb.current;
        if (currentRecord) { currentRecord.lifespan = currentYear - shared.civilizationStartTime; }
    }

    var output = "";
    if (shared.civilizationAlive) {
        output = _tr('第{{number}}号文明正在运行', isEnglish, { number: shared.civilizationCount }) + '\n';
    } else {
        output = _tr('文明无法生存', isEnglish) + '\n';
    }
    shared.logEntries.forEach(function (entry) { output += entry + '\n'; });

    var lines = output.split('\n');
    for (var i = 0; i < 6; i++) { shared['txt' + (i + 1)] = lines[i] || ''; }

    if (shared.civilizationAlive) {
        shared.txt7 = _tr('文明已存活', isEnglish) + ": " + _formatYear(currentYear - shared.civilizationStartTime) + _tr('年', isEnglish);
    } else {
        shared.txt7 = _tr('上个文明寿命', isEnglish) + ": " + _formatYear(shared.lastCivilizationLifespan) + _tr('年', isEnglish);
    }

    // (V8's sort is stable, V4's is not guaranteed to be: ties keep insertion order via the index)
    if (recsChanged || lb.current) {
        lb.top = shared.civilizationRecords
            .filter(function (record) { return record.destructionEvent; })
            .map(function (record, idx) { return { r: record, i: idx }; })
            .sort(function (a, b) { return (b.r.lifespan - a.r.lifespan) || (a.i - b.i); })
            .slice(0, 6)
            .map(function (e) { return e.r; });
    }
    var leaderboard = lb.top;
    shared.txt8 = _tr('文明存活时间排行榜', isEnglish);
    for (var j = 0; j < 6; j++) {
        if (j < leaderboard.length) {
            var record = leaderboard[j];
            shared['txt' + (9 + j)] = _tr('第{{number}}号文明，存活{{lifespan}}年，毁灭于{{cause}}', isEnglish, {
                number: record.number,
                lifespan: _formatYear(record.lifespan),
                cause: record.destructionEvent
            }) + " " + (record.text || "");
        } else {
            shared['txt' + (9 + j)] = '';
        }
    }
    return output;
}

// 2051 日志 group -- seven lines. Texts are plain reads of shared.txtN.
function civStateText(shared, engine, state) { return shared.txt1; }   // 1230 CIV STATE
function lifetimeText(shared, engine, state) { return shared.txt7; }   // 1244 lifetime
function note1Text(shared, engine, state) { return shared.txt2; }      // 1232
function note2Text(shared, engine, state) { return shared.txt3; }      // 1234
function note3Text(shared, engine, state) { return shared.txt4; }      // 1236
function note4Text(shared, engine, state) { return shared.txt5; }      // 1238
function note5Text(shared, engine, state) { return shared.txt6; }      // 1241
// alpha (bd5aaa93 + 6 twins): 0 until 5 s after first call, easeOutCubic to the user opacity at 11 s
function _logAlpha(state, id, i) { return _easeDate(state, _slot(state, id + ".alpha", 0), 5, 11, 0, state.cfg.logAlpha[i]); }
function civStateAlpha(shared, engine, state) { return _logAlpha(state, 1230, 0); }
function lifetimeAlpha(shared, engine, state) { return _logAlpha(state, 1244, 1); }
function note1Alpha(shared, engine, state) { return _logAlpha(state, 1232, 2); }
function note2Alpha(shared, engine, state) { return _logAlpha(state, 1234, 3); }
function note3Alpha(shared, engine, state) { return _logAlpha(state, 1236, 4); }
function note4Alpha(shared, engine, state) { return _logAlpha(state, 1238, 5); }
function note5Alpha(shared, engine, state) { return _logAlpha(state, 1241, 6); }

// 263 排行榜 group (hidden by default). Alphas are static (cfg.rankAlpha).
function rankTitleText(shared, engine, state) { return shared.txt8; }  // 252 RANK
function rank1Text(shared, engine, state) { return shared.txt9; }      // 259
function rank2Text(shared, engine, state) { return shared.txt10; }     // 261
function rank3Text(shared, engine, state) { return shared.txt11; }     // 464
function rank4Text(shared, engine, state) { return shared.txt12; }     // 465
function rank5Text(shared, engine, state) { return shared.txt13; }     // 466
function rank6Text(shared, engine, state) { return shared.txt14; }     // 467
// 401 userset (8a68ea45)
function usersetText(shared, engine, state) {
    var displayTime;
    if (shared.xntime < 1e8) { displayTime = shared.xntime.toFixed(0); }
    else { displayTime = shared.xntime.toExponential(0); }
    var txtx;
    if (shared.user_phy_check == true) { txtx = shared.userset; }
    else { txtx = "Universe " + shared.universeCount + ", the system has been running for " + displayTime + " years"; }
    return txtx;
}

// ---------------------------------------------------------------------------------------------
// 1226 Menu Left -- era / state / temperature
// ---------------------------------------------------------------------------------------------
// 337 State2
function eraAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "337.alpha", 0.56), shared, engine, state.cfg.tmdML1, true); }
// text (467ea2a1)
function eraText(shared, engine, state) {
    var cfg = state.cfg;
    var lingkongDistance = cfg.lingkongDistance, feixingDistance = cfg.feixingDistance, feixingTemp = cfg.feixingTemp;
    var stableLowTemp = cfg.stableLowTemp, stableHighTemp = cfg.stableHighTemp;
    var st = '';
    var lingkongCount = [shared.d14, shared.d24, shared.d34].filter(function (d) { return d < lingkongDistance; }).length;
    if (lingkongCount > 0) {
        if (lingkongCount === 3) { st = 'Tri-Solar Day'; }
        else if (lingkongCount === 2) { st = 'Dual-Solar Day'; }
        else { st = 'Giant Solar Day'; }
    }
    if (!st) {
        var feixingCount = (shared.tem < feixingTemp) ?
            [shared.d14, shared.d24, shared.d34].filter(function (d) { return d > feixingDistance; }).length : 0;
        if (feixingCount > 0) {
            if (feixingCount === 3) { st = 'Three Flying Stars'; }
            else if (feixingCount === 2) { st = 'Dual Flying Stars'; }
            else { st = 'Flying Star'; }
        }
    }
    if (!st) {
        if (shared.tem >= stableLowTemp && shared.tem <= stableHighTemp) { st = 'Stable Era'; }
        else { st = 'Chaotic Era'; }
    }
    return st;
}
// 323 State脱水
function hydrationAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "323.alpha", 1.0), shared, engine, state.cfg.tmdML2, true); }
// color (b50f1ccb): blue (cold) -> white (-10..10 C) -> red (hot). Returns {x,y,z}; use rgb() (it clamps).
function hydrationColor(shared, engine, state) {
    var MIN_TEMP = -210, MAX_TEMP = 1000, LOW_WHITE_THRESHOLD = -10, HIGH_WHITE_THRESHOLD = 10;
    var temp = shared.tem;
    var color = { x: 1, y: 1, z: 1 };
    var t;
    if (temp <= LOW_WHITE_THRESHOLD) {
        t = (temp - MIN_TEMP) / (LOW_WHITE_THRESHOLD - MIN_TEMP);
        color.x = t; color.y = t; color.z = 1;
    } else if (temp >= HIGH_WHITE_THRESHOLD) {
        t = (temp - HIGH_WHITE_THRESHOLD) / (MAX_TEMP - HIGH_WHITE_THRESHOLD);
        color.x = 1; color.y = 1 - t; color.z = 1 - t;
    }
    return color;
}
// text (9b099e02). The 70 / -50 limits are hard-coded (not the stable-era user thresholds).
function hydrationText(shared, engine, state) {
    var hi = state.cfg.hydrationHighTemp, lo = state.cfg.hydrationLowTemp;    // [PORT] were the literals 70 and -50
    var st = 'Rehydration';
    if (shared.tem > hi) { st = 'Dehydration'; }
    else if (shared.tem <= hi && shared.tem >= lo) { st = 'Rehydration'; }
    else { st = 'Dehydration'; }
    return 'State : ' + st;
}
// 314 Tx -- the label
function temLabelAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "314.alpha", 1.0), shared, engine, state.cfg.tmdML34, true); }
// text (4e654d0d). QUIRK: also writes a legacy numeric shared.tem, which temValueText overwrites right after.
function temLabelText(shared, engine, state) {
    var te = 0.4 / Math.sqrt(shared.d14) + 0.3 / Math.sqrt(shared.d24) + 0.3 / Math.sqrt(shared.d34);
    if (te < 0.1) { te = 0.1; }
    else if (te > 2) { te = 2; }
    te = (1000 + 190) * (te / 1.9) * (te / 1.9) - 220;
    shared.tem = te;
    return 'Temperature : ';
}
// 220 Tem -- the value
function temValueAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "220.alpha", 1.0), shared, engine, state.cfg.tmdML34, true); }
// text (aaf974d8). Writes shared.k_temp_dist and shared.tem (a STRING, two decimals, deg C).
function temValueText(shared, engine, state) {
    var cfg = state.cfg;
    shared.k_temp_dist = cfg.k_temp_dist;
    var SIGMA = 5.67e-8;
    var SOLAR_CONSTANT = 1361;
    var BASE_ALBEDO = 0.3;
    var AU = 1.496e11;
    var STAR_LUMINOSITY = { star1: cfg.sL1, star2: cfg.sL2, star3: cfg.sL3 };
    function toAU(distance) {
        var minDistance = 0.01;
        var safeDistance = Math.max(distance, minDistance);
        return safeDistance * (1e12 / cfg.k_temp_dist / AU);
    }
    function fluxFromStar(distance, luminosity) {
        var dAU = toAU(distance);
        return SOLAR_CONSTANT * luminosity / (dAU * dAU);
    }
    var totalFlux = fluxFromStar(shared.d14, STAR_LUMINOSITY.star1) +
                    fluxFromStar(shared.d24, STAR_LUMINOSITY.star2) +
                    fluxFromStar(shared.d34, STAR_LUMINOSITY.star3);
    var dynamicAlbedo = BASE_ALBEDO;
    if (totalFlux > 0) {
        var baseTemp = Math.pow(totalFlux * (1 - BASE_ALBEDO) / (4 * SIGMA), 0.25) - 273.15;
        if (baseTemp < 0) {
            var snowCover = Math.min(1, -baseTemp / 20);
            dynamicAlbedo = BASE_ALBEDO + (0.6 - BASE_ALBEDO) * snowCover;
        }
    }
    var absorbedFlux = totalFlux * (1 - dynamicAlbedo);
    var tempKelvin = Math.pow(absorbedFlux / (4 * SIGMA), 0.25);
    // [speed] was Math.sin(engine.runtime): the 6.3 s swing is the planet's, so it runs on the simulated
    // clock (it stands still in a pause instead of ending a civilization while nothing moves)
    var oscillation = 10 * Math.sin(engine.runtime - (state.time.lag || 0));
    var tempCelsius = tempKelvin - 273.15 + oscillation;
    if (tempCelsius < -270) tempCelsius = -270;
    if (tempCelsius > 1500) tempCelsius = 1500;
    // [PORT] the same temperature without the +-10 swing, as a number: what the planet's surface follows
    // (world.js lore()); the swing is the HUD's flicker, and at 16x speed it would pulse the ice line
    shared.temSteady = Math.max(-270, Math.min(1500, tempKelvin - 273.15));
    shared.tem = tempCelsius.toFixed(2);
    return shared.tem + '°C';
}

// ---------------------------------------------------------------------------------------------
// 352 Menu Right -- three distance bars (planet to star 3 / 2 / 1) with labels gamma / beta / alpha
// ---------------------------------------------------------------------------------------------
function bar3Alpha(shared, engine, state) { return _fadeMenu(_slot(state, "273.alpha", 0.49), shared, engine, state.cfg.tmdMRbar, true); } // tt3 (track)
function bar2Alpha(shared, engine, state) { return _fadeMenu(_slot(state, "256.alpha", 0.49), shared, engine, state.cfg.tmdMRbar, true); } // tt2
function bar1Alpha(shared, engine, state) { return _fadeMenu(_slot(state, "224.alpha", 0.49), shared, engine, state.cfg.tmdMRbar, true); } // tt1
function bar3FillAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "278.alpha", 0.49), shared, engine, 0.49, true); }  // tt3d (fb0f8232)
function bar2FillAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "266.alpha", 0.49), shared, engine, 0.49, true); }  // tt2d
function bar1FillAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "242.alpha", 0.49), shared, engine, 0.49, true); }  // tt1d
function _dist(shared, a, b) {
    return Math.sqrt((shared['xx' + a] - shared['xx' + b]) * (shared['xx' + a] - shared['xx' + b]) +
                     (shared['yy' + a] - shared['yy' + b]) * (shared['yy' + a] - shared['yy' + b]) +
                     (shared['zz' + a] - shared['zz' + b]) * (shared['zz' + a] - shared['zz' + b]));
}
function _barLen(d) {
    if (d > 5 && d <= 10) { d = 5 + 0.5 * (d - 5); }
    else if (d > 10) { d = 7.5; }
    return d / 10;
}
// scale.x of the fill = fraction of the 256 px track (0..0.75). These three scripts are also the ONLY writers
// of shared.d34 / d24 / d14 (planet-star distances), which the log, era and temperature read.
function bar3FillScaleX(shared, engine, state) {   // 278 tt3d (db895f56) -- row gamma
    shared.d34 = _dist(shared, 3, 4);
    var v = _barLen(shared.d34);
    shared.t3 = v;
    return v;
}
function bar2FillScaleX(shared, engine, state) {   // 266 tt2d (7286d2b3) -- row beta
    shared.d24 = _dist(shared, 2, 4);
    var v = _barLen(shared.d24);
    shared.t2 = v;
    return v;
}
function bar1FillScaleX(shared, engine, state) {   // 242 tt1d (eeffe3bb) -- row alpha
    shared.d14 = _dist(shared, 1, 4);
    return _barLen(shared.d14);
}
function gammaAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "305.alpha", 0.4), shared, engine, state.cfg.tmdMRtext, true); }
function betaAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "303.alpha", 1.0), shared, engine, state.cfg.tmdMRtext, true); }
function alphaAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "299.alpha", 1.0), shared, engine, state.cfg.tmdMRtext, true); }

// ---------------------------------------------------------------------------------------------
// 368 clock
// ---------------------------------------------------------------------------------------------
function clockAlpha(shared, engine, state) { return _easeDate(state, _slot(state, "400.alpha", 0), 3.5, 8, 0, 0.8); }
function dayAlpha(shared, engine, state) { return _easeDate(state, _slot(state, "391.alpha", 0), 4, 8.5, 0, 0.7); }
function dateAlpha(shared, engine, state) { return _easeDate(state, _slot(state, "387.alpha", 0), 4.5, 9, 0, 0.7); }
// 400 clock BT.scale (e6100138): hover grow. Returns the factor (1 .. 1.1) to multiply the clock size with.
function clockScale(shared, engine, state) {
    var s = _slot(state, "400.scale", 1);
    var target = state.clockHover ? 1.1 : 1;
    var speed = 50 * 0.01;
    s.v = target + (s.v - target) * Math.exp(-speed * engine.frametime * 25);
    return s.v;
}
function clockEnter(shared, state) { state.clockHover = true; }
function clockLeave(shared, state) { state.clockHover = false; }
// 400 clock BT.visible (945b4dd6): clicking the clock toggles the menu
function clockClick(shared) {
    if (shared.dd == 0) { shared.dd = 1; }
    else { shared.dd = 0; }
}
// text (cd281530)
function clockText(shared, engine, state) {
    var time = new Date();
    var hour = time.getHours();
    var minutes = time.getMinutes();
    if (hour < 10) { hour = '0' + hour; }
    if (minutes < 10) { minutes = '0' + minutes; }
    return hour + ':' + minutes;
}
// 391 day.text (8798d56e)
function dayText(shared, engine, state) {
    var date = new Date().getDay();
    return ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'][date];
}
// 387 date.text (f4671533). Writes shared.user_phy_check and shared.text (the "/T/F/D/C" realism suffix;
// empty with the default cheatingcheck=false).
function dateText(shared, engine, state) {
    var time = new Date();
    var date = time.getDate();
    var month = time.getMonth() + 1;
    var year = time.getFullYear();
    var text1 = "N", text2 = "N", text3 = "N", textall = "N";
    if (date < 10) { date = '0' + date; }
    if (month < 10) { month = '0' + month; }
    if (year < 10) { year = '0' + year; }
    if (shared.kt == 10) { text1 = "T"; } else { text1 = "F"; }
    if (shared.ylll == false) { text2 = "T"; } else { text2 = "F"; }
    if (shared.k_temp_dist == 1) { text3 = "T"; }
    else if (shared.k_temp_dist > 1 && shared.k_temp_dist < 6) { text3 = "C"; }
    else if (shared.k_temp_dist <= 7 && shared.k_temp_dist >= 6) { text3 = "D"; }
    else { text3 = "F"; }
    if (shared.userset === "Ht:200 Lt:-100 / O:0.30 F:2 Ft:-70 / Ro:0.21 Cd:0.20 / dt:5 n:50 / KT:10") { textall = "D"; }
    else { textall = "C"; }
    shared.user_phy_check = state.cfg.cheatingcheck;
    if (shared.user_phy_check == true) { shared.text = "/" + text1 + "/" + text2 + "/" + text3 + "/" + textall; }
    else { shared.text = ""; }
    return year + '-' + month + '-' + date + shared.text;
}

// ---------------------------------------------------------------------------------------------
// 222 audio -- three stacked wave lines + end ticks
// ---------------------------------------------------------------------------------------------
// 222.visible (5488f070). STUB: engine.registerAudioBuffers(16) does not exist here. Put 16 band levels
// (WE's audioBuffer.average: bass -> treble, roughly 0..1) into state.audio.bands each frame, or leave it
// null for silence (then vbass/vmids/vhighs stay 0 and the lines are flat).
function audioUpdate(shared, engine, state) {
    var a = state.audio;
    var RESPONSE_SMOOTHING = 0.05;
    function getBandEnergy(startBand, endBand) {
        var sum = 0;
        var count = endBand - startBand + 1;
        for (var i = startBand; i <= endBand; i++) {
            var raw = a.bands ? (a.bands[i] || 0) : 0;
            var scaled = Math.log(1 + Math.max(raw, 0.01) * 20);
            sum += scaled;
        }
        return Math.min(sum / count * 0.5, 1.0);
    }
    function compress(v) {
        if (v <= 0.7) return 0;
        else if (v > 0.7 && v <= 0.9) return 5 * 0.3 * (v - 0.7);
        return 0.3;
    }
    a.lastL = a.lastL * (1 - RESPONSE_SMOOTHING) + getBandEnergy(1, 6) * RESPONSE_SMOOTHING;
    a.lastM = a.lastM * (1 - RESPONSE_SMOOTHING) + getBandEnergy(7, 11) * RESPONSE_SMOOTHING;
    a.lastH = a.lastH * (1 - RESPONSE_SMOOTHING) + getBandEnergy(12, 15) * RESPONSE_SMOOTHING;
    shared.vbass = compress(a.lastL);
    shared.vmids = 1 * compress(a.lastM);
    shared.vhighs = 1 * compress(a.lastH);
    return true;
}
// 215 / 212 纯色占位符 (ff1e84f9 / ff1683fe) -- hidden by default (Decor2 = "none")
function audioSideLineAlpha(shared, engine, state, id) {
    return _fadeMenu(_slot(state, (id || 215) + ".alpha", id === 212 ? 1.0 : 0.49), shared, engine, 0.3, false);
}
// 223 / 234 纯色 end ticks (3d721fc8)
function audioTickLeftAlpha(shared, engine, state) { return _fadeDd(_slot(state, "223.alpha", 1.0), shared, engine, 0.02, 0.53, 0.53); }
function audioTickRightAlpha(shared, engine, state) { return _fadeDd(_slot(state, "234.alpha", 1.0), shared, engine, 0.02, 0.53, 0.53); }
// 249 llL / 264 llM / 281 llH: line opacity + waterwaves "strength" (wave amplitude) per band
function waveLowAlpha(shared, engine, state) { return _fadeDd(_slot(state, "249.alpha", 0.3), shared, engine, 0.01, 0.3, 0.3); }
function waveMidAlpha(shared, engine, state) { return _fadeDd(_slot(state, "264.alpha", 1.0), shared, engine, 0.02, 0.3, 0.3); }
function waveHighAlpha(shared, engine, state) { return _fadeDd(_slot(state, "281.alpha", 0.3), shared, engine, 0.03, 1, 1); }
function waveLowStrength(shared, engine, state) { return shared.vbass; }
function waveMidStrength(shared, engine, state) { return shared.vmids; }
function waveHighStrength(shared, engine, state) { return shared.vhighs; }
// 3815 音频按钮 (0dce92e9) cursorClick: toggles shared.yp (hides/shows Menu Left + Menu Right)
function audioButtonClick(shared) {
    if (shared.yp == 0) { shared.yp = 1; }
    else { shared.yp = 0; }
}

// ---------------------------------------------------------------------------------------------
// 455 装饰 (decoration)
// ---------------------------------------------------------------------------------------------
// 2104 3y big ring (1e33e401)
function ringBigAlpha(shared, engine, state) { return _fadeMenu(_slot(state, "2104.alpha", 1.0), shared, engine, 0.1, false); }
// 2127 / 2126 side lines, 342 3f brackets (3cdfd151) -- hidden by default
function decorLineAlpha(shared, engine, state, id) { return _fadeMenuArmedByPress(_slot(state, (id || 2127) + ".alpha", 1.0), shared, engine, 0.4); }
function decorBracketAlpha(shared, engine, state) { return _fadeMenuArmedByPress(_slot(state, "342.alpha", 1.0), shared, engine, 0.5); }

// ---------------------------------------------------------------------------------------------
// 521 O-[] -- call-outs that follow the four bodies (i = 1..3 stars, 4 planet). World-space layers.
// ---------------------------------------------------------------------------------------------
var _body = {
    1: { marker: 340, coords: 408, name: 396, dx: 0.4, dyCoords: 0.24, dyName: 0.17, label: "L/1st-Arm/3S-S1" },
    2: { marker: 522, coords: 536, name: 398, dx: 0.4, dyCoords: 0.24, dyName: 0.17, label: "L/1st-Arm/3S-S2" },
    3: { marker: 524, coords: 538, name: 402, dx: 0.4, dyCoords: 0.24, dyName: 0.17, label: "L/1st-Arm/3S-S3" },
    4: { marker: 527, coords: 540, name: 410, dx: 0.26, dyCoords: 0.18, dyName: 0.11, label: "L/1st-Arm/3S:1P" }
};
// hover areas (纯色 424 / 423 / 425 / 428): cursorEnter / cursorLeave
function bodyEnter(shared, i) { shared['cret' + i] = 1; }
function bodyLeave(shared, i) { shared['cret' + i] = 0; }
// origins in world space (feed through project())
function bodyMarkerOrigin(shared, i) { return { x: shared['xx' + i], y: shared['yy' + i], z: shared['zz' + i] }; }
function bodyCoordsOrigin(shared, i) { var b = _body[i]; return { x: shared['xx' + i] + b.dx, y: shared['yy' + i] + b.dyCoords, z: shared['zz' + i] }; }
function bodyNameOrigin(shared, i) { var b = _body[i]; return { x: shared['xx' + i] + b.dx, y: shared['yy' + i] + b.dyName, z: shared['zz' + i] }; }
// alphas: marker ring, coordinate text, name text (same curve, separate state each)
function bodyMarkerAlpha(shared, engine, state, i) { return _fadeHover(_slot(state, _body[i].marker + ".alpha", 0.5), shared, engine, 'cret' + i, i === 4); }
function bodyCoordsAlpha(shared, engine, state, i) { return _fadeHover(_slot(state, _body[i].coords + ".alpha", 0.73), shared, engine, 'cret' + i, i === 4); }
function bodyNameAlpha(shared, engine, state, i) { return _fadeHover(_slot(state, _body[i].name + ".alpha", 0.73), shared, engine, 'cret' + i, i === 4); }
// text of the coordinate line (2a5b8901 and twins)
function bodyCoordsText(shared, engine, state, i) {
    return "[" + shared['xx' + i].toFixed(2) + "," + shared['yy' + i].toFixed(2) + "," + shared['zz' + i].toFixed(2) + "]";
}
function bodyNameText(shared, engine, state, i) { return _body[i].label; }

// ---------------------------------------------------------------------------------------------
// 449 black fade (c765db9b): opaque at start (until 2 s, gone at 5 s) and around a restart (shared.num)
// ---------------------------------------------------------------------------------------------
function blackAlpha(shared, engine, state) {
    var currentTime = engine.runtime;
    var startTime = 2, fadeTime = 3;
    var peakValue = state.cfg.blackPeak;
    if (typeof shared.num === 'undefined') { shared.num = 0; }
    var initTransition = peakValue;
    if (currentTime > startTime) {
        var progress = (currentTime - startTime) / fadeTime;
        if (progress < 1) { initTransition = peakValue * (1 - _smoothstepClamped(progress)); }
        else { initTransition = 0; }
    }
    var a = 90, b = 180, dt = 90;
    var numTransition = 0;
    if (shared.num > (a - dt) && shared.num < (b + dt)) {
        if (shared.num < a) { numTransition = peakValue * _smoothstepClamped((shared.num - (a - dt)) / dt); }
        else if (shared.num <= b) { numTransition = peakValue * 1; }
        else { numTransition = peakValue * (1 - _smoothstepClamped((shared.num - b) / dt)); }
    }
    return Math.max(initTransition, numTransition);
}

// ---------------------------------------------------------------------------------------------
// 489 加载信息 -- "Universe[n] is being constructed" screen shown during a restart
// ---------------------------------------------------------------------------------------------
var _loadTexts = [
    "<1>.Civilization level evaluation completed.Civilization archive saved.",
    "<2>.Celestial body mass, position, velocity... loaded;Celestial body initialized successfully!",
    "<3>.Gravity construction successful. Physics simulation test passed!",
    "<4>.Civilization seed extraction completed. Civilization is loading. Universe"
];
// 489.visible (a0f32ef0): writes shared.en_en, universeCount, lot1..lot6. Returns the group's visibility (true).
function loadInfoUpdate(shared, engine, state) {
    var L = state.load;
    var typingSpeed = 1;
    L.frameCount++;
    shared.en_en = state.cfg.english;
    if (L.prevNum === 0 && shared.num !== 0) {
        L.universeCount++;
        L.startFrame = L.frameCount;
        L.currentLine = 0;
        shared.lot3 = ""; shared.lot4 = ""; shared.lot5 = ""; shared.lot6 = "";
        L.typingFrameCount = 0;
    }
    L.prevNum = shared.num;
    shared.universeCount = L.universeCount + 1;
    shared.lot1 = 'Universe[' + (L.universeCount + 1) + '] is being constructed';
    if (L.universeCount > 0) {
        var elapsedFrames = L.frameCount - L.startFrame;
        var progress = Math.min(100, (elapsedFrames / 240) * 100);
        shared.lot2 = progress.toFixed(2) + '%';
    } else {
        shared.lot2 = 'Generation progress: 0.00%';
    }
    if (L.universeCount > 0) {
        L.typingFrameCount++;
        var texts = _loadTexts;
        if (L.typingFrameCount >= typingSpeed && L.currentLine < texts.length) {
            L.typingFrameCount = 0;
            var currentText = texts[L.currentLine];
            var currentLineVar = 'lot' + (L.currentLine + 3);
            var currentLineLength = shared[currentLineVar] ? shared[currentLineVar].length : 0;
            if (currentLineLength < currentText.length) {
                shared[currentLineVar] = currentText.substring(0, currentLineLength + 1);
            } else {
                L.currentLine++;
                if (L.currentLine < texts.length) {
                    shared['lot' + (L.currentLine + 3)] = texts[L.currentLine].substring(0, 1);
                }
            }
        }
    }
    return true;
}
// 479 LOAD2 spinner alpha (71ae40ca), lot1/3/4/5/6 alpha (6486eecc, k=0.2), lot2 alpha (c482c5bc, k=0.8)
function loadSpinnerAlpha(shared, engine, state) { return _numPlateauLoad(shared, 1); }
function loadLineAlpha(shared, engine, state) { return _numPlateauLoad(shared, 0.2); }       // lot1, lot3..lot6
function loadPercentAlpha(shared, engine, state) { return _numPlateauLoad(shared, 0.8); }    // lot2
// 479 LOAD2 / 482 LOAD1 .angles (caa2976d): every 5th call rotate by -30 deg about z (12-step spinner). Degrees.
function _spinner(state, id) {
    var s = _slot(state, id + ".angles", 0);
    if (s.cnt < 4) { s.cnt++; }
    else { s.cnt = 0; s.v -= 30; }
    return s.v;
}
function loadSpinnerAngle(shared, engine, state) { return _spinner(state, 479); }
function loginSpinnerAngle(shared, engine, state) { return _spinner(state, 482); }
function lot1Text(shared, engine, state) { return shared.lot1; }
function lot2Text(shared, engine, state) { return shared.lot2; }
function lot3Text(shared, engine, state) { return shared.lot3; }
function lot4Text(shared, engine, state) { return shared.lot4; }
function lot5Text(shared, engine, state) { return shared.lot5; }
function lot6Text(shared, engine, state) { return shared.lot6; }

// ---------------------------------------------------------------------------------------------
// 507 DL -- fake login screen during the first seconds (all keyed on engine.runtime)
// ---------------------------------------------------------------------------------------------
function loginPowerAlpha(shared, engine, state) { return _fadeOutRuntime(engine, 0.5, 0.75, 1); }   // 534 LOAD-S (0dd130ac)
function loginSpinnerAlpha(shared, engine, state) {                                                  // 482 LOAD1 (8536c5a4)
    if (engine.runtime < 1) return 0;
    return _fadeOutRuntime(engine, 1.5, 2.0, 1);
}
// 251 /Vector, 506 <Body,3> (83c517f3): also reappear during a restart (num 10..230)
function loginTitleAlpha(shared, engine, state) {
    var currentTime = engine.runtime;
    var startTime = 1, fadeTime = 2;
    if (typeof shared.num === 'undefined') { shared.num = 0; }
    var initTransition = 1;
    if (currentTime > startTime) {
        var progress0 = (currentTime - startTime) / fadeTime;
        if (progress0 < 1) { initTransition = 1 - _smoothstepClamped(progress0); }
        else { initTransition = 0; }
    }
    var numTransition = 0;
    if (shared.num >= 10 && shared.num <= 230) {
        var progress = (shared.num - 10) / 220;
        if (progress < 0.4) { numTransition = _smoothstepClamped(progress / 0.4); }
        else if (progress < 0.6) { numTransition = 1; }
        else { numTransition = 1 - _smoothstepClamped((progress - 0.6) / 0.4); }
    }
    return Math.max(initTransition, numTransition);
}
function loginInfoLabelAlpha(shared, engine, state) { return _fadeOutRuntime(engine, 1.5, 2.0, 1); }    // 386 ucp, 253 ip (79588a10)
function loginInfoValueAlpha(shared, engine, state) { return _fadeOutRuntime(engine, 1.5, 2.0, 0.2); }  // 395 uccp, 509 ymd (f67d78cf)
function loginFieldAlpha(shared, engine, state) { return _fadeOutRuntime(engine, 1.0, 2.0, 0.75); }     // 515,508,486,514,519,512,490,475 (f0239921)
// 484 "|" caret (fb2a047e). Goes negative half of the time -> clamp to 0 when drawing.
function loginCaretAlpha(shared, engine, state) {
    var currentTime = engine.runtime;
    var baseTransition = 1;
    if (currentTime > 1) {
        var progress = (currentTime - 1) / 2;
        if (progress < 1) { baseTransition = 1 * (1 - _smoothstepClamped(progress)); }
        else { baseTransition = 0; }
    }
    return baseTransition * Math.sin(8 * currentTime);
}
var _ipTexts = [
    "// M31:α-Cen-TR:3:4D12.8.10T15:30",
    "Local/1st Arm/1S-8p System/Sol-3"
];
// 395 uccp.text (a39f9ad9): typewriter, one character every 3 frames. Writes shared.ip1 / ip2.
function loginUcpText(shared, engine, state) {
    var P = state.ip;
    var typingSpeed = 3;
    P.frameCount++;
    if (P.prevNum === 0 && shared.num !== 0) {
        shared.ip1 = ""; shared.ip2 = "";
        P.typingFrameCount = 0;
        P.currentLine = 0;
    }
    P.prevNum = shared.num;
    if (P.currentLine < _ipTexts.length) {
        P.typingFrameCount++;
        if (P.typingFrameCount >= typingSpeed) {
            P.typingFrameCount = 0;
            var targetVar = 'ip' + (P.currentLine + 1);
            var currentText = _ipTexts[P.currentLine];
            var currentLength = shared[targetVar].length;
            if (currentLength < currentText.length) { shared[targetVar] = currentText.substring(0, currentLength + 1); }
            else { P.currentLine++; }
        }
    }
    return shared.ip1;
}
// 509 ymd.text (53602f04). QUIRK: repeats ip1 (ip2 is typed but never shown) and prints getMonth() without +1.
function loginEtpText(shared, engine, state) {
    var time = new Date();
    var y = time.getFullYear();
    var m = time.getMonth();
    var d = time.getDate();
    return shared.ip1 + y + "/" + m + "/" + d;
}

// ---------------------------------------------------------------------------------------------
// Per-frame drivers (scene order)
// ---------------------------------------------------------------------------------------------
function _o(state, id) { var o = state.out[id]; if (!o) { o = {}; state.out[id] = o; } return o; }

// Objects 1237 and 2054 precede MAIN (1326) in the scene.
function stepPre(shared, engine, state) {
    rstButtonUpdate(shared, engine, state);
    var o = _o(state, 2054);
    o.alpha = rstTextAlpha(shared, engine, state);
    o.text = rstText(shared, engine, state);
    return state.out;
}

function stepPost(shared, engine, state) {
    var o, i, b;
    // 345 time
    o = _o(state, 345); o.alpha = timeAlpha(shared, engine, state); o.text = timeText(shared, engine, state);
    // 525 compass group, 2158 ring
    _o(state, 525).angles = compassAngles(shared, engine, state);
    // 1227 log engine, 2051 lines, 263 leaderboard
    logUpdate(shared, engine, state);
    o = _o(state, 1230); o.alpha = civStateAlpha(shared, engine, state); o.text = civStateText(shared, engine, state);
    o = _o(state, 1244); o.alpha = lifetimeAlpha(shared, engine, state); o.text = lifetimeText(shared, engine, state);
    o = _o(state, 1232); o.alpha = note1Alpha(shared, engine, state); o.text = note1Text(shared, engine, state);
    o = _o(state, 1234); o.alpha = note2Alpha(shared, engine, state); o.text = note2Text(shared, engine, state);
    o = _o(state, 1236); o.alpha = note3Alpha(shared, engine, state); o.text = note3Text(shared, engine, state);
    o = _o(state, 1238); o.alpha = note4Alpha(shared, engine, state); o.text = note4Text(shared, engine, state);
    o = _o(state, 1241); o.alpha = note5Alpha(shared, engine, state); o.text = note5Text(shared, engine, state);
    o = _o(state, 252); o.alpha = state.cfg.rankAlpha[0]; o.text = rankTitleText(shared, engine, state);
    _o(state, 401).text = usersetText(shared, engine, state);
    o = _o(state, 259); o.alpha = state.cfg.rankAlpha[1]; o.text = rank1Text(shared, engine, state);
    o = _o(state, 261); o.alpha = state.cfg.rankAlpha[2]; o.text = rank2Text(shared, engine, state);
    o = _o(state, 464); o.alpha = state.cfg.rankAlpha[3]; o.text = rank3Text(shared, engine, state);
    o = _o(state, 465); o.alpha = state.cfg.rankAlpha[4]; o.text = rank4Text(shared, engine, state);
    o = _o(state, 466); o.alpha = state.cfg.rankAlpha[5]; o.text = rank5Text(shared, engine, state);
    o = _o(state, 467); o.alpha = state.cfg.rankAlpha[6]; o.text = rank6Text(shared, engine, state);
    // 1226 Menu Left
    o = _o(state, 337); o.alpha = eraAlpha(shared, engine, state); o.text = eraText(shared, engine, state);
    o = _o(state, 323); o.alpha = hydrationAlpha(shared, engine, state); o.color = hydrationColor(shared, engine, state); o.text = hydrationText(shared, engine, state);
    o = _o(state, 314); o.alpha = temLabelAlpha(shared, engine, state); o.text = temLabelText(shared, engine, state);
    o = _o(state, 220); o.alpha = temValueAlpha(shared, engine, state); o.text = temValueText(shared, engine, state);
    // 352 Menu Right
    _o(state, 273).alpha = bar3Alpha(shared, engine, state);
    o = _o(state, 278); o.alpha = bar3FillAlpha(shared, engine, state); o.scaleX = bar3FillScaleX(shared, engine, state);
    _o(state, 256).alpha = bar2Alpha(shared, engine, state);
    o = _o(state, 266); o.alpha = bar2FillAlpha(shared, engine, state); o.scaleX = bar2FillScaleX(shared, engine, state);
    _o(state, 224).alpha = bar1Alpha(shared, engine, state);
    o = _o(state, 242); o.alpha = bar1FillAlpha(shared, engine, state); o.scaleX = bar1FillScaleX(shared, engine, state);
    _o(state, 305).alpha = gammaAlpha(shared, engine, state);
    _o(state, 303).alpha = betaAlpha(shared, engine, state);
    _o(state, 299).alpha = alphaAlpha(shared, engine, state);
    // 368 clock
    o = _o(state, 400); o.alpha = clockAlpha(shared, engine, state); o.scale = clockScale(shared, engine, state); o.text = clockText(shared, engine, state);
    o = _o(state, 391); o.alpha = dayAlpha(shared, engine, state); o.text = dayText(shared, engine, state);
    o = _o(state, 387); o.alpha = dateAlpha(shared, engine, state); o.text = dateText(shared, engine, state);
    // 222 audio
    audioUpdate(shared, engine, state);
    _o(state, 215).alpha = audioSideLineAlpha(shared, engine, state, 215);
    _o(state, 212).alpha = audioSideLineAlpha(shared, engine, state, 212);
    _o(state, 223).alpha = audioTickLeftAlpha(shared, engine, state);
    _o(state, 234).alpha = audioTickRightAlpha(shared, engine, state);
    o = _o(state, 249); o.alpha = waveLowAlpha(shared, engine, state); o.strength = waveLowStrength(shared, engine, state);
    o = _o(state, 264); o.alpha = waveMidAlpha(shared, engine, state); o.strength = waveMidStrength(shared, engine, state);
    o = _o(state, 281); o.alpha = waveHighAlpha(shared, engine, state); o.strength = waveHighStrength(shared, engine, state);
    // 455 decoration
    _o(state, 2158).alpha = ringSmallAlpha(shared, engine, state);
    _o(state, 2127).alpha = decorLineAlpha(shared, engine, state, 2127);
    _o(state, 2126).alpha = decorLineAlpha(shared, engine, state, 2126);
    _o(state, 2104).alpha = ringBigAlpha(shared, engine, state);
    _o(state, 342).alpha = decorBracketAlpha(shared, engine, state);
    // 521 body call-outs
    for (i = 1; i <= 4; i++) {
        b = _body[i];
        o = _o(state, b.marker); o.origin = bodyMarkerOrigin(shared, i); o.alpha = bodyMarkerAlpha(shared, engine, state, i);
        o = _o(state, b.coords); o.alpha = bodyCoordsAlpha(shared, engine, state, i); o.origin = bodyCoordsOrigin(shared, i); o.text = bodyCoordsText(shared, engine, state, i);
        o = _o(state, b.name); o.alpha = bodyNameAlpha(shared, engine, state, i); o.origin = bodyNameOrigin(shared, i); o.text = bodyNameText(shared, engine, state, i);
    }
    // 449 black fade
    _o(state, 449).alpha = blackAlpha(shared, engine, state);
    // 489 loading info
    _o(state, 489).visible = loadInfoUpdate(shared, engine, state);
    o = _o(state, 479); o.alpha = loadSpinnerAlpha(shared, engine, state); o.angle = loadSpinnerAngle(shared, engine, state);
    o = _o(state, 491); o.alpha = loadLineAlpha(shared, engine, state); o.text = lot1Text(shared, engine, state);
    o = _o(state, 488); o.alpha = loadPercentAlpha(shared, engine, state); o.text = lot2Text(shared, engine, state);
    o = _o(state, 493); o.alpha = loadLineAlpha(shared, engine, state); o.text = lot3Text(shared, engine, state);
    o = _o(state, 495); o.alpha = loadLineAlpha(shared, engine, state); o.text = lot4Text(shared, engine, state);
    o = _o(state, 497); o.alpha = loadLineAlpha(shared, engine, state); o.text = lot5Text(shared, engine, state);
    o = _o(state, 499); o.alpha = loadLineAlpha(shared, engine, state); o.text = lot6Text(shared, engine, state);
    // 507 login mock-up
    _o(state, 534).alpha = loginPowerAlpha(shared, engine, state);
    o = _o(state, 482); o.alpha = loginSpinnerAlpha(shared, engine, state); o.angle = loginSpinnerAngle(shared, engine, state);
    _o(state, 251).alpha = loginTitleAlpha(shared, engine, state);
    _o(state, 386).alpha = loginInfoLabelAlpha(shared, engine, state);
    o = _o(state, 395); o.alpha = loginInfoValueAlpha(shared, engine, state); o.text = loginUcpText(shared, engine, state);
    _o(state, 253).alpha = loginInfoLabelAlpha(shared, engine, state);
    o = _o(state, 509); o.alpha = loginInfoValueAlpha(shared, engine, state); o.text = loginEtpText(shared, engine, state);
    o = _o(state, 506); o.alpha = loginTitleAlpha(shared, engine, state); o.text = state.cfg.loginTitle;
    var f = loginFieldAlpha(shared, engine, state);
    _o(state, 515).alpha = f; _o(state, 508).alpha = f; _o(state, 514).alpha = f; _o(state, 519).alpha = f; _o(state, 512).alpha = f; _o(state, 475).alpha = f;
    o = _o(state, 486); o.alpha = f; o.text = state.cfg.loginAccount;
    o = _o(state, 490); o.alpha = f; o.text = state.cfg.loginPassword;
    _o(state, 484).alpha = loginCaretAlpha(shared, engine, state);
    return state.out;
}

// ---------------------------------------------------------------------------------------------
// Persistence hooks. The original keeps the leaderboard only in `shared` (lost on every wallpaper
// reload; no localStorage). These let you keep it across sessions if you want to.
// ---------------------------------------------------------------------------------------------
function saveRecords(shared, state) {
    return JSON.parse(JSON.stringify({
        version: 1,
        civilizationRecords: (shared.civilizationRecords || []).filter(function (r) { return r.destructionEvent; }),
        civilizationCount: shared.civilizationCount,
        universeCount: state.load.universeCount
    }));
}
function loadRecords(shared, state, obj) {
    if (!obj || obj.version !== 1) return false;
    shared.civilizationRecords = (obj.civilizationRecords || []).slice();
    if (typeof obj.civilizationCount === 'number') shared.civilizationCount = obj.civilizationCount;
    if (typeof obj.universeCount === 'number') state.load.universeCount = obj.universeCount;
    return true;
}
