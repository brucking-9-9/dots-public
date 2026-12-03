#!/usr/bin/env python3
"""cosmos-bake.py [out dir] [width]: cosmos-sky.png, the texture of Cosmos.qml's band and nebulae, made from noise
only (nothing of the creator's images); deterministic (fixed seeds). Not run by anything: the PNG is committed, and
this is how it was made. Run it with numpy and Pillow from nixpkgs, e.g.
    nix shell nixpkgs#python3Packages.numpy nixpkgs#python3Packages.pillow -c python3 cosmos-bake.py /tmp/out
Equirectangular, 2048 x 1024 (u = longitude, v = latitude, north at the top), the band along the equator:
    R  the sky's light, stored as its square root (the faint parts keep their precision): the band (a glow, its
       bulge at longitude 0.47 of a turn, clumpy star clouds) and, everywhere, the faint glow of unresolved stars
       and thin cirrus
    G  dust: a smooth field the shader cuts with a soft edge (cosmos.frag): the band's lanes and clouds, a few
       dark lanes elsewhere
    B  nebula light, stored as the square root of a sixth of it (NEB_RANGE): the emission clouds in and near the
       band, in a few places, up to 1; two far from it, alone on the dark sky, run up to FAR_NEB (cosmos.frag)
    A  nebula hue (0 cyan .. 0.5 purple .. 1 pink)"""
import sys, os, math
import numpy as np
import PIL.Image

out = sys.argv[1] if len(sys.argv) > 1 else "."
W = int(sys.argv[2]) if len(sys.argv) > 2 else 2048
H = W // 2

def hash3(ix, iy, iz, seed):
    h = (ix.astype(np.uint32) * np.uint32(0x8da6b343)) ^ (iy.astype(np.uint32) * np.uint32(0xd8163841)) ^ (iz.astype(np.uint32) * np.uint32(0xcb1ab31f)) ^ np.uint32(seed * 0x9e3779b9 & 0xffffffff)
    h ^= h >> np.uint32(13); h *= np.uint32(0x5bd1e995); h ^= h >> np.uint32(15)
    return h

GR = np.array([[1, 1, 0], [-1, 1, 0], [1, -1, 0], [-1, -1, 0], [1, 0, 1], [-1, 0, 1], [1, 0, -1], [-1, 0, -1],
               [0, 1, 1], [0, -1, 1], [0, 1, -1], [0, -1, -1], [1, 1, 0], [-1, 1, 0], [0, -1, 1], [0, -1, -1]], dtype=np.float32)

def perlin(p, seed, period=None):
    """3D gradient noise, about -1..1. p: (..., 3). period: tile the lattice (tileable)."""
    i0 = np.floor(p).astype(np.int64); f = (p - i0).astype(np.float32)
    u = f * f * f * (f * (f * 6 - 15) + 10)
    acc = 0
    res = np.zeros(p.shape[:-1], dtype=np.float32)
    corners = []
    for dz in (0, 1):
        for dy in (0, 1):
            for dx in (0, 1):
                ix, iy, iz = i0[..., 0] + dx, i0[..., 1] + dy, i0[..., 2] + dz
                if period is not None:
                    ix %= period[0]; iy %= period[1]; iz %= period[2]
                g = GR[hash3(ix, iy, iz, seed) & 15]
                d = f - np.array([dx, dy, dz], dtype=np.float32)
                corners.append(((g * d).sum(-1), dx, dy, dz))
    def lerp(a, b, t): return a + (b - a) * t
    c = {(dx, dy, dz): v for v, dx, dy, dz in corners}
    x00 = lerp(c[(0, 0, 0)], c[(1, 0, 0)], u[..., 0]); x10 = lerp(c[(0, 1, 0)], c[(1, 1, 0)], u[..., 0])
    x01 = lerp(c[(0, 0, 1)], c[(1, 0, 1)], u[..., 0]); x11 = lerp(c[(0, 1, 1)], c[(1, 1, 1)], u[..., 0])
    y0 = lerp(x00, x10, u[..., 1]); y1 = lerp(x01, x11, u[..., 1])
    return lerp(y0, y1, u[..., 2]) * 1.4

def fbm(p, seed, octaves, lac=2.0, gain=0.5, ridged=False):
    s = np.zeros(p.shape[:-1], dtype=np.float32); a = 1.0; norm = 0.0
    for o in range(octaves):
        n = perlin(p, seed + 17 * o)
        if ridged: n = 1.0 - np.abs(n)
        s += a * n; norm += a; a *= gain; p = p * lac
    return s / norm

def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1); return t * t * (3 - 2 * t)

# ── the sphere, sampled at the texel centres ──
lon = (np.arange(W, dtype=np.float32) + 0.5) / W * 2 * np.pi            # u: atan(z, x) / 2 pi, wrapped
lat = (0.5 - (np.arange(H, dtype=np.float32) + 0.5) / H) * np.pi        # row 0 = north (+y)
LON, LAT = np.meshgrid(lon, lat)
D = np.stack([np.cos(LAT) * np.cos(LON), np.sin(LAT), np.cos(LAT) * np.sin(LON)], -1).astype(np.float32)
# longitude measured from the bulge, -pi..pi (the bulge at u = 0.47, as the creator's, so both bands sit alike)
lb = (LON - 0.47 * 2 * np.pi + np.pi) % (2 * np.pi) - np.pi
deg = np.pi / 180

# the band's mid-plane wanders a little; its width swells at the bulge
wander = 1.6 * deg * fbm(D * 1.3, 11, 3)
b = LAT - wander
w = 4.2 * deg * (1 + 0.6 * np.exp(-lb ** 2 / (2 * 0.45 ** 2))) * (0.85 + 0.3 * fbm(D * 2.0, 12, 2))
profile = np.exp(-b ** 2 / (2 * w ** 2))
halo = np.exp(-b ** 2 / (2 * (3.2 * w) ** 2))                            # the faint outskirts
along = 0.38 + 0.62 * np.exp(-lb ** 2 / (2 * 1.1 ** 2))
bulge = np.exp(-(lb ** 2 / (2 * 0.18 ** 2) + b ** 2 / (2 * (5.0 * deg) ** 2)))
clouds = 0.5 + 0.9 * np.clip(fbm(D * 9.0, 21, 3) * 0.5 + 0.5, 0, 1) ** 1.5          # big star clouds
clumps = 0.55 + 0.9 * np.clip(fbm(D * 55.0, 23, 3) * 0.5 + 0.5, 0, 1) ** 1.3        # and their grain, about a degree
light = (profile * along * clouds ** 1.4 * clumps + 0.04 * halo * along + 0.9 * bulge * (0.75 + 0.35 * clouds) * (0.8 + 0.25 * clumps))
light = light / np.percentile(light, 99.95)
light = np.clip(light, 0, 1)

# ── everywhere else: what a photograph shows wherever it points ──
# the glow of unresolved stars, varying slowly over the sky, a little brighter towards the band
glow = 0.085 * (0.55 + 0.9 * np.clip(fbm(D * 1.3, 71, 3) * 0.5 + 0.5, 0, 1)) * (1 + 0.8 * np.exp(-b ** 2 / (2 * (22 * deg) ** 2)))
# faint cirrus: thin wisps of dust lit by the galaxy, in a few broad patches
warp_c = np.stack([fbm(D * 1.8, 81, 3), fbm(D * 1.8, 82, 3), fbm(D * 1.8, 83, 3)], -1)
cir_mask = smooth(0.45, 0.75, np.clip(fbm(D * 1.1, 73, 2) * 0.5 + 0.5, 0, 1))
cirrus = 0.15 * cir_mask * smooth(0.55, 0.95, fbm(D * np.array([5.0, 8.0, 5.0], dtype=np.float32) + 0.8 * warp_c, 75, 5, ridged=True))
light = np.clip(light + glow + cirrus, 0, 1)

# dust: a thin main lane along the band's middle (offset, wandering), thin filaments around it. A smooth field the
# shader cuts at about 0.45, so the lanes' edges stay sharp however much the texture is magnified.
lane_y = b - 0.7 * deg - 1.1 * deg * fbm(D * 3.0, 31, 3)
lw = 0.8 * deg * (1 + 0.8 * np.exp(-lb ** 2 / (2 * 0.5 ** 2))) * (0.7 + 0.6 * np.clip(fbm(D * 7.0, 32, 2) * 0.5 + 0.5, 0, 1))
core_lane = np.exp(-lane_y ** 2 / (2 * lw ** 2)) * smooth(0.3, 0.7, np.clip(fbm(D * 9.0, 33, 4) * 0.5 + 0.5, 0, 1))
fil = smooth(0.55, 0.8, np.clip(fbm(D * 22.0, 41, 4) * 0.5 + 0.5, 0, 1))                   # mottled dark clouds
dust = np.clip(0.8 * core_lane + 0.6 * fil * profile, 0, 1)
# a few dark lanes far from the band, where the cirrus is (dust that hides the glow behind it)
off = 1 - np.exp(-b ** 2 / (2 * (14 * deg) ** 2))
ridge = np.clip(fbm(D * np.array([3.0, 4.5, 3.0], dtype=np.float32) + 0.6 * warp_c, 85, 4, ridged=True), 0, 1)
lanes_off = smooth(0.86, 0.97, ridge)                                                    # only the highest ridges: thin lanes
where = smooth(0.62, 0.8, np.clip(fbm(D * 0.8, 87, 2) * 0.5 + 0.5, 0, 1))                 # in a few regions only
dust = np.clip(np.maximum(dust, 0.85 * lanes_off * where * off), 0, 1)

# nebulae: domain-warped clouds near the band (wider than it), sparse, a few bright complexes
warp = np.stack([fbm(D * 2.5, 51, 3), fbm(D * 2.5, 52, 3), fbm(D * 2.5, 53, 3)], -1)
n = fbm(D * 3.2 + 0.8 * warp, 55, 5) * 0.5 + 0.5
near = np.exp(-b ** 2 / (2 * (16 * deg) ** 2))
complexes = smooth(0.05, 0.45, fbm(D * 1.4, 56, 2))          # a few regions hold the clouds, the rest is clear
neb = smooth(0.35, 0.85, n) ** 1.3 * near * complexes
knots = smooth(0.4, 0.8, fbm(D * 9.0 + 0.5 * warp, 57, 4) * 0.5 + 0.5) * smooth(0.5, 0.8, n) * near * complexes
neb = np.clip(neb + 0.5 * knots, 0, 1)
neb = np.clip(neb / max(1e-6, np.percentile(neb, 99.9)), 0, 1)
hue = np.clip(0.5 + 0.9 * fbm(D * 1.6 + 0.4 * warp, 61, 3), 0, 1)
# two faint nebulae far from the band: one hydrogen-red, one oxygen-teal, each a few degrees across. Alone on the
# dark sky they need more light than the band's clouds (which sit on the band's own) to be seen at all.
NEB_RANGE, FAR_NEB = 6.0, 5.0
for (blat, blon, sig, h, seed) in ((31, 1.9, 3.4, 0.82, 91), (-38, 4.3, 4.0, 0.18, 93)):
    c = np.array([np.cos(blat * deg) * np.cos(blon), np.sin(blat * deg), np.cos(blat * deg) * np.sin(blon)], dtype=np.float32)
    ang = np.arccos(np.clip(D @ c, -1, 1))
    blob = np.exp(-ang ** 2 / (2 * (sig * deg) ** 2)) * smooth(0.3, 0.8, np.clip(fbm(D * 9.0 + warp, seed, 4) * 0.5 + 0.5, 0, 1))
    neb = np.maximum(neb, FAR_NEB * blob)
    hue = hue + (h - hue) * np.clip(blob * 3, 0, 1)

img = np.stack([np.sqrt(light), dust, np.sqrt(neb / NEB_RANGE), hue], -1)
img = (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)
os.makedirs(out, exist_ok=True)
PIL.Image.fromarray(img, "RGBA").save(os.path.join(out, "cosmos-sky.png"), optimize=True)

for f in ("cosmos-sky.png",):
    print(f, os.path.getsize(os.path.join(out, f)) // 1024, "KB")
print("dust > 0.45: %.1f %% of the band" % (100 * ((dust > 0.45) & (profile > 0.3)).sum() / max(1, (profile > 0.3).sum())))
print("off the band: glow mean %.4f, cirrus max %.3f; lanes %.1f %% of the sky" % (glow.mean(), cirrus.max(), 100 * (dust > 0.3).mean()))
print("light p50 %.3f p99 %.3f; dust mean %.3f; neb mean %.3f max %.3f" % (np.percentile(light, 50), np.percentile(light, 99), dust.mean(), neb.mean(), neb.max()))
