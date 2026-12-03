#!/usr/bin/env python3
"""habitable-biomes.py <out.png>: the HABITABLE land colours as a lookup texture, habitable-biomes.png (64 x 32, RGB8).
x: the local warmth (world.frag's `warm`), -0.75 .. 0.95; y: the local wetness, 0 .. 1 (Qt Quick 3D puts the image's
bottom row at texture coordinate 0, so the driest row is the last one in the file)
Colours are display values, as the rest of world.frag's albedos. Deterministic: no randomness."""
import sys, zlib, struct
W, H = 64, 32
def smooth(a, b, x):
    t = min(max((x - a) / (b - a), 0.0), 1.0); return t * t * (3 - 2 * t)
def lerp(a, b, t): return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))
def ramp(stops, x):
    if x <= stops[0][0]: return stops[0][1]
    for (x0, c0), (x1, c1) in zip(stops, stops[1:]):
        if x <= x1: return lerp(c0, c1, smooth(x0, x1, x))
    return stops[-1][1]
# (exposed like a photograph from orbit on a clear day: forests a dark but readable green, deserts bright)
BARE = [(-0.75, (0.46, 0.45, 0.42)),   # frost-shattered rock
        (-0.40, (0.38, 0.37, 0.27)),   # tundra
        (-0.10, (0.52, 0.49, 0.34)),   # cold steppe
        (0.20, (0.72, 0.62, 0.44)),    # sand desert
        (0.55, (0.70, 0.52, 0.34)),    # hot red desert
        (0.95, (0.50, 0.40, 0.29))]    # baked, dark
FOREST = [(-0.45, (0.12, 0.18, 0.13)),     # northern forest
          (-0.05, (0.15, 0.25, 0.11)),     # temperate forest
          (0.30, (0.12, 0.23, 0.09))]      # rain forest
GRASS = [(-0.45, (0.38, 0.38, 0.26)),      # tundra grass
         (0.00, (0.34, 0.40, 0.19)),       # meadow, prairie
         (0.35, (0.50, 0.45, 0.24))]       # savanna
def biome(w, m):
    grow = smooth(-0.42, -0.20, w) * (1 - smooth(0.42, 0.68, w))
    col = ramp(BARE, w)
    col = lerp(col, ramp(GRASS, w), smooth(0.25, 0.39, m) * grow)
    col = lerp(col, ramp(FOREST, w), smooth(0.51, 0.66, m) * grow)
    return col
rows = []
for j in range(H):
    m = 1 - j / (H - 1)
    row = bytearray([0])
    for i in range(W):
        w = -0.75 + 1.70 * i / (W - 1)
        row += bytes(max(0, min(255, round(v * 255))) for v in biome(w, m))
    rows.append(bytes(row))
def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b"")
open(sys.argv[1], "wb").write(png)
