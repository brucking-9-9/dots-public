.pragma library
// The planet view's camera: a satellite in low orbit, as pure functions (no Qt types, no
// simulation, no clock). SatelliteRig.qml keeps the state and feeds it.
//
// THE ORBIT. The satellite circles the planet once a minute of WALL time (it keeps going in a
// pause and at 16x: the camera is not the simulation), 0.2 planet radii up, looking forward
// along its track and down at the planet so that the top of the horizon arc sits 40 % from the
// top of the frame (50 degree vertical lens). Its orbit plane turns slowly about the scene's up
// (precession), and is nudged away from the brightest suns' direction when it lines up with it,
// so that every orbit crosses the day side, the terminator and the night side whatever the suns
// do. A drag turns the heading (the ground track bends) and tilts the look; pinch and wheel move
// it up to the whole-disc view and back. After input it carries on from where it was left: the
// position and heading are never pulled back to a track; only the tilt and the height ease back
// to their defaults.
//
// FRAME. Everything is in one frame: the simulation's own (offsets from the centre of mass,
// unrotated, up = +y; SimDriver's bodies[i].sx/sy/sz with the orbit view's yaw and tilt at 0, or
// Sim.getRel()). Lengths for the orbit are in planet radii; poses come out in scene units, given
// the planet's centre and its drawn radius. The satellite's own frame: U (unit, from the
// planet's centre out to the satellite), F (unit, the heading, tangent to the sphere), and
// R = F x U (to its right).
//
// A pose is { x, y, z, qw, qx, qy, qz, fov, r, u, f }: position, orientation as a unit quaternion
// (Qt.quaternion(qw, qx, qy, qz) turns a Qt Quick 3D camera, which looks down -z with +y up, into
// it), VERTICAL field of view in degrees, and the camera's right / up / forward unit vectors.
// The vertical lens keeps the horizon where it is on screens of any shape: one pose serves every
// screen, only the projection takes the aspect (project(), outline()).

var DEG = Math.PI / 180;
var VFOV = 50;                    // degrees, vertical
var ALT_LOW = 0.2;                // planet radii: low orbit, the view's default
var HORIZON_AT = 0.40;            // the horizon arc's top, from the top of the frame, at the default pitch
// the whole-disc view: the planet 0.30 screen heights in radius, its centre 0.03 screen heights below the
// middle (clear of the clock and the date above it): 2.71 radii up, looking 1.6 degrees short of straight
// down. (The world rig's (e) was 0.35 and centred: the disc covered the date.)
var DISC_RADIUS = 0.30;
var DISC_DROP = 0.03;
var ALT_DISC = 1 / Math.sin(Math.atan(2 * Math.tan(VFOV * DEG / 2) * DISC_RADIUS)) - 1;
var DISC_PITCH = 90 * DEG - Math.atan(2 * DISC_DROP * Math.tan(VFOV * DEG / 2));
var PITCH_STEEP = 65 * DEG;       // the steep look down (d) in low orbit
// the camera's depth range (SatelliteView.qml): the near plane in planet radii (the nearest ground in view, at
// the bottom of the steepest look, is 0.18 radii away along the view axis), the far plane in scene units (past
// the sky sphere, SKY_SCALE times the 50-unit #Sphere: 200 units, around the camera)
var NEAR = 0.05;
var FAR = 400;
var SKY_SCALE = 4;
// the tilt runs "from the horizon high in the frame to the steep look down of (d)": looking up stops with
// the horizon this far down the frame (the default's 40 %: the default is the most upward look). At (d) the
// horizon is off the top on the centre line but still in the top corners on screens wider than 1.40 : 1.
var PITCH_UP_AT = 0.40;

function v3(x, y, z) { return { x: x, y: y, z: z }; }
function add(a, b) { return { x: a.x + b.x, y: a.y + b.y, z: a.z + b.z }; }
function sub(a, b) { return { x: a.x - b.x, y: a.y - b.y, z: a.z - b.z }; }
function mul(a, s) { return { x: a.x * s, y: a.y * s, z: a.z * s }; }
function dot(a, b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
function cross(a, b) { return { x: a.y * b.z - a.z * b.y, y: a.z * b.x - a.x * b.z, z: a.x * b.y - a.y * b.x }; }
function len(a) { return Math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z); }
function norm(a) { const l = len(a); return l > 1e-12 ? { x: a.x / l, y: a.y / l, z: a.z / l } : { x: 0, y: 0, z: 0 }; }
function clamp(x, a, b) { return x < a ? a : (x > b ? b : x); }
function mix(a, b, t) { return a + (b - a) * t; }
function smooth(t) { t = clamp(t, 0, 1); return t * t * (3 - 2 * t); }
function smoother(t) { t = clamp(t, 0, 1); return t * t * t * (t * (t * 6 - 15) + 10); }
function finite(x) { return typeof x === "number" && isFinite(x); }
// v turned by angle a about the unit axis k
function turn(v, k, a) {
    const c = Math.cos(a), s = Math.sin(a), d = dot(k, v) * (1 - c);
    return v3(v.x * c + (k.y * v.z - k.z * v.y) * s + k.x * d,
              v.y * c + (k.z * v.x - k.x * v.z) * s + k.y * d,
              v.z * c + (k.x * v.y - k.y * v.x) * s + k.z * d);
}

// ── quaternions ──────────────────────────────────────────────────────────
// the unit quaternion of the rotation whose columns are r, u, -f
function quatOf(r, u, f) {
    const m00 = r.x, m10 = r.y, m20 = r.z, m01 = u.x, m11 = u.y, m21 = u.z, m02 = -f.x, m12 = -f.y, m22 = -f.z;
    const t = m00 + m11 + m22;
    let w, x, y, z, s;
    if (t > 0) { s = Math.sqrt(t + 1) * 2; w = s / 4; x = (m21 - m12) / s; y = (m02 - m20) / s; z = (m10 - m01) / s; }
    else if (m00 > m11 && m00 > m22) { s = Math.sqrt(1 + m00 - m11 - m22) * 2; w = (m21 - m12) / s; x = s / 4; y = (m01 + m10) / s; z = (m02 + m20) / s; }
    else if (m11 > m22) { s = Math.sqrt(1 + m11 - m00 - m22) * 2; w = (m02 - m20) / s; x = (m01 + m10) / s; y = s / 4; z = (m12 + m21) / s; }
    else { s = Math.sqrt(1 + m22 - m00 - m11) * 2; w = (m10 - m01) / s; x = (m02 + m20) / s; y = (m12 + m21) / s; z = s / 4; }
    return { w: w, x: x, y: y, z: z };
}
function qmul(a, b) {
    return { w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z, x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
             y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x, z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w };
}
function qrot(q, p) {
    const tx = 2 * (q.y * p.z - q.z * p.y), ty = 2 * (q.z * p.x - q.x * p.z), tz = 2 * (q.x * p.y - q.y * p.x);
    return { x: p.x + q.w * tx + q.y * tz - q.z * ty, y: p.y + q.w * ty + q.z * tx - q.x * tz, z: p.z + q.w * tz + q.x * ty - q.y * tx };
}
function qslerp(a, b, t) {
    let c = a.w * b.w + a.x * b.x + a.y * b.y + a.z * b.z, s = 1;
    if (c < 0) { c = -c; s = -1; }
    let ka, kb;
    if (c > 0.9995) { ka = 1 - t; kb = t; }
    else { const th = Math.acos(c), sn = Math.sin(th); ka = Math.sin((1 - t) * th) / sn; kb = Math.sin(t * th) / sn; }
    kb *= s;
    const q = { w: ka * a.w + kb * b.w, x: ka * a.x + kb * b.x, y: ka * a.y + kb * b.y, z: ka * a.z + kb * b.z };
    const l = Math.sqrt(q.w * q.w + q.x * q.x + q.y * q.y + q.z * q.z) || 1;
    return { w: q.w / l, x: q.x / l, y: q.y / l, z: q.z / l };
}
function makePose(pos, q, fov) {
    return { x: pos.x, y: pos.y, z: pos.z, qw: q.w, qx: q.x, qy: q.y, qz: q.z, fov: fov,
             r: qrot(q, v3(1, 0, 0)), u: qrot(q, v3(0, 1, 0)), f: qrot(q, v3(0, 0, -1)) };
}
// a pose from outside: position {x, y, z}, rotation {scalar | w, x, y, z} (a QML quaternion or a plain
// object), VERTICAL field of view in degrees
function poseOf(position, rotation, fov) {
    const w = rotation.scalar !== undefined ? rotation.scalar : rotation.w;
    const l = Math.sqrt(w * w + rotation.x * rotation.x + rotation.y * rotation.y + rotation.z * rotation.z) || 1;
    return makePose(position, { w: w / l, x: rotation.x / l, y: rotation.y / l, z: rotation.z / l }, fov);
}
function poseOk(p) {
    return !!p && finite(p.x) && finite(p.y) && finite(p.z) && finite(p.qw) && finite(p.qx) && finite(p.qy) && finite(p.qz) && finite(p.fov);
}

// ── the satellite's framing ──────────────────────────────────────────────
// how far below the satellite's level the horizon lies, radians, at `alt` planet radii up
function dip(alt) { return Math.acos(1 / (1 + Math.max(1e-6, alt))); }
// the pitch (radians below the local horizontal) that puts the top of the horizon arc HORIZON_AT
// from the top of the frame
function horizonPitch(alt, vfov) { return dip(alt) + Math.atan((1 - 2 * HORIZON_AT) * Math.tan((vfov || VFOV) * DEG / 2)); }
// 0 in low orbit, 1 at the whole-disc height: on a log scale of the height
function discness(alt) { return smooth(Math.log(Math.max(alt, ALT_LOW) / ALT_LOW) / Math.log(ALT_DISC / ALT_LOW)); }
// the default pitch at a height: the horizon framing in low orbit, (nearly) straight down at the
// planet's centre at the disc height (DISC_PITCH), a smooth blend between
function defaultPitch(alt, vfov) { return mix(horizonPitch(alt, vfov), DISC_PITCH, discness(alt)); }
// how far the user may tilt, at any height: from straight up (-90 degrees: the sky) to straight down (+90)
function pitchRange(alt, vfov) { return { lo: -90 * DEG, hi: 90 * DEG }; }
// The look of a camera (forward f, up u, unit) in the satellite's frame (up U, heading F): { yaw: its bearing's
// angle from F about U, pitch: radians below the horizontal }. From a level camera frameAt(U, turn(F, U, yaw),
// .., pitch) gives the same camera back; straight up or down the bearing is read off the camera's up.
function lookOf(f, u, U, F) {
    const p = Math.asin(clamp(-dot(f, U), -1, 1));
    let b = add(mul(f, Math.cos(p)), mul(u, Math.sin(p)));
    b = sub(b, mul(U, dot(b, U)));
    b = len(b) > 1e-6 ? norm(b) : F;
    return { yaw: Math.atan2(dot(cross(F, b), U), dot(F, b)), pitch: p };
}
// The pose of a satellite above the unit direction U, heading F, alt planet radii up, pitched
// `pitch` radians below its level; the planet's centre and drawn radius in scene units. This is the
// construction the world rig's satellite framings use (world/tests/world-sat.qml), term for term.
function frameAt(U, F, alt, pitch, centre, radius, vfov) {
    const D = (1 + alt) * radius;
    const pos = add(centre, mul(U, D));
    const f = add(mul(F, Math.cos(pitch)), mul(U, -Math.sin(pitch)));
    const u = add(mul(F, Math.sin(pitch)), mul(U, Math.cos(pitch)));
    const r = cross(f, u);
    const q = quatOf(r, u, f);
    return { x: pos.x, y: pos.y, z: pos.z, qw: q.w, qx: q.x, qy: q.y, qz: q.z, fov: vfov || VFOV, r: r, u: u, f: f };
}
// the world rig's way of naming a satellite: above `over`, heading `headingDeg` from the local north
// (the planet's axis, +y, projected on the horizontal) towards the east
function frameOfRig(over, headingDeg) {
    const U = norm(v3(over[0], over[1], over[2]));
    let N = add(v3(0, 1, 0), mul(U, -U.y));
    if (dot(N, N) < 1e-6) N = add(v3(0, 0, -1), mul(U, U.z));
    N = norm(N);
    const E = cross(N, U), hd = headingDeg * DEG;
    return { U: U, F: norm(add(mul(N, Math.cos(hd)), mul(E, Math.sin(hd)))) };
}

// ── the orbit ────────────────────────────────────────────────────────────
function defaults() {
    return {
        period: 60,                  // seconds of wall time for one orbit
        precessPeriod: 420,          // seconds for the orbit plane to turn once about the scene's up
        guardCos: 0.6,               // the plane is nudged when the suns' direction is within ~53 degrees of its normal ...
        guardRate: 4 * DEG           // ... turning the heading this fast (radians per second) until it is not
    };
}
// A new orbit for a planet lit from the direction l (unit; the suns' brightness-weighted direction):
// the plane inclined `incl` to the scene's horizontal and containing l's direction as nearly as it
// can, the satellite starting over the sunlit side, a little before noon.
function newOrbit(l, incl) {
    const Y = v3(0, 1, 0);
    let lp = norm(l && len(l) > 1e-9 ? l : v3(1, 0, 0));
    // a normal at right angles to the light, inclined `incl` from the scene's up
    let side = cross(lp, Y);
    if (len(side) < 1e-6) side = v3(1, 0, 0);
    side = norm(side);
    const i = (incl === undefined ? 55 : incl) * DEG;
    let N = norm(add(mul(Y, Math.cos(i)), mul(side, Math.sin(i))));
    // the satellite: the light's direction in that plane, turned 40 degrees back (before noon)
    let U = sub(lp, mul(N, dot(lp, N)));
    if (len(U) < 1e-6) U = cross(N, side);
    U = norm(U);
    U = turn(U, N, -40 * DEG);
    const F = norm(cross(N, U));
    return { U: U, F: F };
}
// One step of the automatic orbit: dt seconds of wall time. o = { U, F } (changed in place).
// l: the suns' brightness-weighted direction (unit) or null. Exact for any dt (rotations).
function advance(o, dt, l, cfg) {
    cfg = cfg || defaults();
    if (!(dt > 0)) return o;
    // along the track: U and F turn together about the orbit's normal
    const a = 2 * Math.PI * dt / cfg.period, c = Math.cos(a), s = Math.sin(a);
    let U = add(mul(o.U, c), mul(o.F, s)), F = add(mul(o.F, c), mul(o.U, -s));
    // the plane precesses about the scene's up
    const p = 2 * Math.PI * dt / cfg.precessPeriod, Y = v3(0, 1, 0);
    U = turn(U, Y, p); F = turn(F, Y, p);
    // the guard: a plane whose normal lines up with the light would run along the terminator for
    // good; the heading turns until the normal is clear of it again (the track bends, nothing jumps)
    if (l) {
        const N = cross(U, F), nl = dot(N, l);
        if (Math.abs(nl) > cfg.guardCos) {
            // turning F about U by +b changes N.l by about -b * (F.l) * sign: pick the way that lowers |N.l|
            const fl = dot(F, l), sgn = (nl > 0 ? 1 : -1) * (fl >= 0 ? 1 : -1);
            const b = cfg.guardRate * dt * smooth((Math.abs(nl) - cfg.guardCos) / 0.1);
            F = turn(F, U, sgn * b);
        }
    }
    // keep them exactly a frame
    U = norm(U);
    F = norm(sub(F, mul(U, dot(F, U))));
    o.U = U; o.F = F;
    return o;
}
// the heading turned by a radians (to the right for a > 0): the ground track bends
function steer(o, a) { o.F = norm(turn(o.F, o.U, -a)); return o; }

// ── projection ───────────────────────────────────────────────────────────
// Where a point is on screen for a pose (vertical field of view) and a screen of `aspect`
// (width / height): x, y fractions of the width and height from the top left; depth along the view
// axis; scale: screen heights per unit of length at that depth; visible: in front and inside the
// frame; behind: at or behind the camera. ex, ey: the same place kept inside the frame by `inset`
// (default 0.92) for an arrow at the edge, `out` when it is one; ang: the direction from the
// screen's centre (radians, 0 = right, counter-clockwise).
function project(pose, p, aspect, inset) {
    const tv = Math.tan(pose.fov * DEG / 2), th = tv * Math.max(0.05, aspect);
    const dx = p.x - pose.x, dy = p.y - pose.y, dz = p.z - pose.z;
    const xc = dx * pose.r.x + dy * pose.r.y + dz * pose.r.z, yc = dx * pose.u.x + dy * pose.u.y + dz * pose.u.z,
          zc = dx * pose.f.x + dy * pose.f.y + dz * pose.f.z;
    const front = zc > 1e-9;
    let nx, ny;
    if (front) { nx = xc / (zc * th); ny = yc / (zc * tv); }
    else { const l = Math.hypot(xc, yc); nx = l > 1e-12 ? xc / l * 1e3 / Math.max(0.05, aspect) : 0; ny = l > 1e-12 ? yc / l * 1e3 : -1e3; }      // (the way it lies across the picture, as in front)
    const m = inset === undefined ? 0.92 : inset;
    const k = Math.max(Math.abs(nx) / m, Math.abs(ny) / m, 1);
    return {
        x: 0.5 + nx / 2, y: 0.5 - ny / 2, nx: nx, ny: ny, depth: zc,
        scale: front ? 1 / (2 * zc * tv) : 0,
        visible: front && Math.abs(nx) <= 1 && Math.abs(ny) <= 1, behind: !front,
        ex: 0.5 + nx / k / 2, ey: 0.5 - ny / k / 2, out: k > 1, ang: Math.atan2(ny, nx * Math.max(0.05, aspect))
    };
}
// How much of a sphere (centre c, radius r: a sun) the planet (centre pc, radius pr) hides from the
// camera at `pos`: 0 clear .. 1 hidden, soft over the sun's own angular size.
function limbCover(pos, c, r, pc, pr) {
    const toS = sub(c, pos), ds = len(toS);
    const toP = sub(pc, pos), dp = len(toP);
    if (dp <= pr || ds < 1e-12) return 0;
    if (dp - pr > ds) return 0;                                     // the sun is nearer than the planet's near side
    const ap = Math.asin(clamp(pr / dp, 0, 1));                      // the planet's angular radius
    const as = Math.atan(r / ds);                                   // the sun's
    const sep = Math.acos(clamp(dot(toS, toP) / (ds * dp), -1, 1));  // between their centres
    return smooth((ap + as - sep) / (2 * Math.max(as, 1e-6)));
}
// The outline of a sphere for a pose: fractions of the width and height (x0, x1, y0, y1, cx, cy)
// and its half sizes in screen heights (rx, ry); null when the camera is inside or it reaches behind.
function outline(pose, centre, radius, aspect) {
    const tv = Math.tan(pose.fov * DEG / 2), th = tv * Math.max(0.05, aspect);
    const d = sub(centre, pose);
    const c = v3(dot(d, pose.r), dot(d, pose.u), dot(d, pose.f));
    const d2 = dot(c, c), R2 = radius * radius;
    if (d2 <= R2 * 1.0001) return null;
    const k = 1 - R2 / d2, rho = radius * Math.sqrt(k), dl = Math.sqrt(d2);
    const w = mul(c, 1 / dl);
    const e1 = norm(cross(w, Math.abs(w.y) < 0.9 ? v3(0, 1, 0) : v3(1, 0, 0))), e2 = cross(w, e1);
    let x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9;
    for (let i = 0; i < 72; i++) {
        const a = 2 * Math.PI * i / 72, ca = Math.cos(a) * rho, sa = Math.sin(a) * rho;
        const z = c.z * k + ca * e1.z + sa * e2.z;
        if (z <= 1e-12) return null;
        const x = (c.x * k + ca * e1.x + sa * e2.x) / (z * th), y = (c.y * k + ca * e1.y + sa * e2.y) / (z * tv);
        if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
    }
    return { x0: 0.5 + x0 / 2, x1: 0.5 + x1 / 2, y0: 0.5 - y1 / 2, y1: 0.5 - y0 / 2, cx: 0.5 + (x0 + x1) / 4, cy: 0.5 - (y0 + y1) / 4,
             rx: (x1 - x0) / 4 * aspect, ry: (y1 - y0) / 4 };
}
// The HUD's text groups (Hud.qml `zones`, spatial layout) as [x0, x1, y0, y1]: x in screen heights
// from the centre, y in screen heights from the top. How much a disc at (x, y) of radius rad (same
// units) overlaps them: 0 clear .. 1 inside one.
function hudZones(aspect) {
    const edge = aspect / 2, leftDx = -(edge - 0.18), rowsDx = edge - 0.30;
    return [[-0.22, 0.22, 0.0, 0.20], [-edge, leftDx + 0.2, 0.57, 0.97], [rowsDx - 0.06, edge, 0.57, 0.80], [-0.14, 0.14, 0.93, 1.0]];
}
function zoneOverlapOne(x, y, rad, z) {
    const dx = Math.max(z[0] - x, 0, x - z[1]), dy = Math.max(z[2] - y, 0, y - z[3]);
    return 1 - smooth(Math.hypot(dx, dy) / Math.max(rad, 1e-6));
}
function zoneOverlap(x, y, rad, zones) {
    let best = 0;
    for (let i = 0; i < zones.length; i++) best = Math.max(best, zoneOverlapOne(x, y, rad, zones[i]));
    return best;
}

// How much bright stuff a pose sees, 0..1 (PROVISIONAL, for a sky that adapts its exposure): the lit
// planet's share of the frame (rays on a 16 x 10 grid; each hit counts by how squarely the light falls,
// max(0, n.l)) plus the suns in view, each by the area of its glare (6 drawn radii) as a share of the
// frame, less what the limb hides of it. bodies: the three suns and the planet, in the pose's frame; radii
// [suns..., planet]; l = the suns' brightness-weighted direction (unit) or null; hidden[i] = limbCover.
function exposureOf(pose, aspect, bodies, radii, l, hidden) {
    if (!pose || !bodies || bodies.length < 4) return 0;
    const P = bodies[3], R = radii[3], C = v3(pose.x, pose.y, pose.z);
    const tv = Math.tan(pose.fov * DEG / 2), th = tv * Math.max(0.05, aspect);
    let lit = 0, n = 0;
    for (let j = 0; j < 10; j++) for (let i = 0; i < 16; i++) {
        const sx = ((i + 0.5) / 16 * 2 - 1) * th, sy = (1 - (j + 0.5) / 10 * 2) * tv;
        const d = norm(add(add(mul(pose.r, sx), mul(pose.u, sy)), pose.f));
        const o = sub(C, P), b = dot(o, d), c = dot(o, o) - R * R, disc = b * b - c;
        n++;
        if (disc < 0) continue;
        const t = -b - Math.sqrt(disc);
        if (t <= 0) continue;
        if (!l) { lit += 0.5; continue; }
        const nrm = norm(add(o, mul(d, t)));
        lit += Math.max(0, dot(nrm, l));
    }
    let suns = 0;
    for (let i = 0; i < 3; i++) {
        const p = project(pose, bodies[i], aspect);
        if (p.behind) continue;
        const rad = 6 * radii[i] * p.scale;                                  // screen heights
        // in the frame counts fully, fading out as the glare's edge leaves it (no step when a sun crosses the edge)
        const ex = Math.max(Math.abs(p.nx) - 2 * rad / Math.max(0.05, aspect), Math.abs(p.ny) - 2 * rad);
        suns += Math.PI * rad * rad / Math.max(0.05, aspect) * (1 - (hidden ? hidden[i] : 0)) * (1 - smooth((ex - 1) / 0.5));
    }
    return clamp(lit / n + suns, 0, 1);
}

// How bright the planet is behind a HUD text group, about 0..1.5: rays on a 6 x 4 grid inside the zone
// [x0, x1, y0, y1] (screen heights from the centre / from the top); each hit counts the light falling on it
// (lit: LivingWorld.sunlight, per sun a direction and a gain) times `albedo`. P, R: the planet; the pose in
// the same frame. (For the soft patches under the HUD: SatelliteView.qml.)
function lightBehind(pose, aspect, P, R, zone, lit, albedo) {
    if (!pose || !lit || !lit.dir) return 0;
    const tv = Math.tan(pose.fov * DEG / 2), th = tv * Math.max(0.05, aspect), C = sub(v3(pose.x, pose.y, pose.z), P);
    let sum = 0;
    for (let j = 0; j < 4; j++) for (let i = 0; i < 6; i++) {
        const sx = zone[0] + (zone[1] - zone[0]) * (i + 0.5) / 6, sy = zone[2] + (zone[3] - zone[2]) * (j + 0.5) / 4;
        const d = norm(add(add(mul(pose.r, 2 * sx / Math.max(0.05, aspect) * th), mul(pose.u, (1 - 2 * sy) * tv)), pose.f));
        const b = dot(C, d), c = dot(C, C) - R * R, disc = b * b - c;
        if (disc < 0) continue;
        const t = -b - Math.sqrt(disc);
        if (t <= 0) continue;
        const n = norm(add(C, mul(d, t)));
        let e = 0;
        for (let k = 0; k < lit.dir.length; k++) e += (lit.gain[k] || 0) * Math.max(0, dot(n, lit.dir[k]));
        sum += e * albedo;
    }
    return sum / 24;
}

// ── tracking a sun: the lock ─────────────────────────────────────────────
// SatelliteRig.track(i): the camera is LOCKED on sun i. On every frame the sun's centre is at one fixed
// place in the picture, the slot: the middle column, TRACK_AT down from the top (clear of the clock and
// date above it); the planet and its limb move below it, the sun does not. The look is not chased: it is
// worked out afresh each frame from where the sun and the camera are (lockLook), so nothing lags.
//   behind the planet   the camera looks at the limb at the sun's bearing, the limb at the slot: the
//                       sun rises in its slot
//   a close pass        a sun wider than TRACK_FILL of the frame's height widens the lens, up to
//                       TRACK_FOV_MAX (the slot's angle is taken from the lens in use: the sun stays put)
var TRACK_AT = 0.30;
var TRACK_FILL = 0.30;
var TRACK_FOV_MAX = 80;
var TRACK_GONE = 150;             // a sun farther than this from the planet (scene units) is gone: tracking stops
// the angle above the view axis of screen row y (0 top .. 1 bottom), for tan(half the vertical lens) tv
function rowAngle(y, tv) { return Math.atan((1 - 2 * y) * tv); }
// the slot's angle above the view axis for a vertical lens (degrees)
function slotAngle(fov) { return rowAngle(TRACK_AT, Math.tan(fov * DEG / 2)); }
// the lens (vertical, degrees) for a sun of angular radius rho (radians)
function trackFov(rho, vfov) { return clamp(Math.max(vfov, 2 * rho / DEG / TRACK_FILL), vfov, TRACK_FOV_MAX); }
// A tracked sun s (its centre, radius sunR) from the camera at C, up U there, alt planet radii up:
// { dir: the unit direction to it, e: its elevation over the local horizontal (radians), h: its bearing
// (unit, horizontal), dipA: how far the horizon lies below the horizontal, hidden: its centre is under the
// horizon, depth: how far under (radians, 0 when not), fov: the lens its size asks for (degrees), dist }.
// heading: a horizontal direction to fall back on when the sun is straight up or down.
function trackTarget(C, U, s, sunR, alt, vfov, heading) {
    const d = sub(s, C), dist = len(d);
    if (!(dist > 1e-9)) return null;
    const dir = mul(d, 1 / dist);
    const e = Math.asin(clamp(dot(dir, U), -1, 1));
    let h = sub(dir, mul(U, dot(dir, U)));
    if (len(h) < 1e-6 && heading) h = sub(heading, mul(U, dot(heading, U)));
    if (len(h) < 1e-9) h = cross(U, Math.abs(U.x) < 0.9 ? v3(1, 0, 0) : v3(0, 1, 0));
    h = norm(h);
    const dipA = dip(alt), hidden = e < -dipA;
    return { dir: dir, e: e, h: h, dipA: dipA, hidden: hidden, depth: hidden ? -dipA - e : 0,
             fov: trackFov(Math.asin(clamp(sunR / dist, 0, 1)), vfov), dist: dist };
}
// the horizon point at bearing h (unit, horizontal): the limb a sun behind the planet will rise over
function limbAt(h, U, dipA) { return add(mul(h, Math.cos(dipA)), mul(U, -Math.sin(dipA))); }
// THE LOCK. The camera's forward and up that put the unit direction `aim` exactly phi radians above the
// view axis on the middle column, with the camera's up as near `up` as that allows: { f, u } (unit, at
// right angles). In the camera aim is then (0, sin phi, cos phi): on screen x = 0.5, y = the row of phi.
function lockLook(aim, up, phi) {
    let n = sub(up, mul(aim, dot(up, aim)));
    if (len(n) < 1e-9) n = cross(aim, Math.abs(aim.x) < 0.9 ? v3(1, 0, 0) : v3(0, 1, 0));
    n = norm(n);
    const c = Math.cos(phi), sn = Math.sin(phi);
    return { f: norm(add(mul(aim, c), mul(n, -sn))), u: norm(add(mul(n, c), mul(aim, sn))) };
}
// the angle from a to b about the unit axis k (a, b at right angles to k), radians, signed
function angleAbout(a, b, k) { return Math.atan2(dot(cross(a, b), k), dot(a, b)); }
// An angle error `err` taken up this step: all of it where `rigid` is 1, at most `maxA` of it where
// rigid is 0, a blend between (so a limit fades out, it never switches)
function takeUp(err, rigid, maxA) { return err * rigid + clamp(err * (1 - rigid), -maxA, maxA); }
// the orientation (as a pose) of a camera at pos looking along f with its up towards u
function lookPose(pos, f, u, fov) {
    const r = norm(cross(f, u)), uu = cross(r, f);
    return makePose(pos, quatOf(r, uu, f), fov);
}

// ── coming and going ─────────────────────────────────────────────────────
// The pose a fraction t of the way from a to b, as seen from `pivot` (the planet): the pivot's
// direction in the picture and the camera's orientation turn evenly, and the distance to it changes
// by the same factor per unit of t, so it grows or shrinks steadily. t = 0 gives a, 1 gives b, exactly.
function vslerp(a, b, t) {
    const c = clamp(dot(a, b), -1, 1);
    if (c > 0.9995) return norm(add(mul(a, 1 - t), mul(b, t)));
    if (c < -0.9995) {
        let k = cross(a, Math.abs(a.x) < 0.9 ? v3(1, 0, 0) : v3(0, 1, 0)); k = norm(k);
        return norm(add(mul(a, Math.cos(Math.PI * t)), mul(cross(k, a), Math.sin(Math.PI * t))));
    }
    const th = Math.acos(c), sn = Math.sin(th);
    return add(mul(a, Math.sin((1 - t) * th) / sn), mul(b, Math.sin(t * th) / sn));
}
function blend(a, b, t, pivot) {
    if (t <= 0) return a;
    if (t >= 1) return b;
    const q = qslerp({ w: a.qw, x: a.qx, y: a.qy, z: a.qz }, { w: b.qw, x: b.qx, y: b.qy, z: b.qz }, t);
    const da = sub(pivot, a), db = sub(pivot, b);
    const la = Math.max(1e-12, len(da)), lb = Math.max(1e-12, len(db));
    const ca = norm(v3(dot(da, a.r), dot(da, a.u), dot(da, a.f))), cb = norm(v3(dot(db, b.r), dot(db, b.u), dot(db, b.f)));
    const c = mul(vslerp(ca, cb, t), Math.exp(mix(Math.log(la), Math.log(lb), t)));
    const P = makePose(v3(0, 0, 0), q, mix(a.fov, b.fov, t));
    P.x = pivot.x - c.x * P.r.x - c.y * P.u.x - c.z * P.f.x;
    P.y = pivot.y - c.x * P.r.y - c.y * P.u.y - c.z * P.f.y;
    P.z = pivot.z - c.x * P.r.z - c.y * P.u.z - c.z * P.f.z;
    return P;
}

// ── between the simulation's frame and the space Scene.qml draws in ──────
// Scene.qml's bodies are at Rx(tilt) * Ry(yaw) * (offset from the centre of mass) + (0, 0, gjz):
// yaw = SimDriver.rotY, tilt = SimDriver.viewTilt (degrees), gjz = the fly-in distance.
function viewRotation(yawDeg, tiltDeg) {
    const hy = yawDeg * DEG / 2, ht = tiltDeg * DEG / 2;
    return qmul({ w: Math.cos(ht), x: Math.sin(ht), y: 0, z: 0 }, { w: Math.cos(hy), x: 0, y: Math.sin(hy), z: 0 });
}
function pointToSim(p, yawDeg, tiltDeg, gjz) {
    const q = viewRotation(yawDeg, tiltDeg);
    return qrot({ w: q.w, x: -q.x, y: -q.y, z: -q.z }, v3(p.x, p.y, p.z - gjz));
}
// the vertical lens (degrees) of a horizontal one on a screen of `aspect`
function vfovOf(hfovDeg, aspect) { return 2 * Math.atan(Math.tan(hfovDeg * DEG / 2) / Math.max(0.05, aspect)) / DEG; }
// the orbit view's camera (Scene.qml: (0, 0, 6) looking down -z, horizontal lens `hfovDeg`) as a pose in
// the simulation's frame, for enter() and leave(); fov is its vertical lens on a screen of `aspect`
// (each screen has its own: SatelliteRig.fovFor()), hfov the horizontal one
function orbitViewPose(yawDeg, tiltDeg, gjz, hfovDeg, aspect) {
    const q = viewRotation(yawDeg, tiltDeg), qi = { w: q.w, x: -q.x, y: -q.y, z: -q.z };
    const p = makePose(pointToSim(v3(0, 0, 6), yawDeg, tiltDeg, gjz), qi, vfovOf(hfovDeg, aspect || 1.6));
    p.hfov = hfovDeg;
    return p;
}
