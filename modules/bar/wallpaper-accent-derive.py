"""wallpaper-accent-derive SOURCE_HEX STATE_DIR [IMAGE]

The colour half of `wallpaper-accent` (quickshell-bottom.nix): given the
wallpaper's dominant vibrant colour (or "" for a grey wallpaper) and the image
itself, build the bar's accent set and write STATE_DIR/accent-colors.json
atomically. Prints "RING DIM CYAN PURPLE PINK PINKTEXT HI" on stdout (accent,
accentDim, accentText, accent3, accent2, accent2Text, accentHi) for the files the script
writes: niri's include, hyprlock's and kitty's colours.

Three accents, each a Material tonal ladder from matugen (scheme-content, so
the seed's own chroma survives), at different tones so they stay apart by
lightness, which every kind of colour blindness keeps:
  cyan slot    = the source itself, tone 80           -> accentText
  pink slot    = source hue-rotated, tone 60          -> accent2 (accent2Text = 70)
  purple slot  = source hue-rotated, tone 70          -> accent3
Rotation: try offsets in order (pink starts at the stock palette's own
cyan->pink +173 deg, purple at +114 deg, violet landings first) and keep the
first candidate that
  - sits outside the warm/green signal band (HSL 15-185 deg), where the fixed
    orange / yellow / green status colours live,
  - is >= 45 deg of hue from the source and the other derived seed,
  - forms no famously bad pair with an accent already chosen: red/green, or
    true red/true blue (chromostereopsis),
  - stays >= ACC_MIN (OKLab) from each chosen accent and >= SEM_MIN from each
    status colour and from the theme's greys (dim/dim2: the bar's "off" states
    sit next to pink and purple "on" states), under normal vision and
    simulated protan/deutan/tritan (Machado 2009, severity 1).
No candidate passes -> the least-bad one that is not a famous pair; none at
all -> the stock colour. Tuned on ~/Pictures/Wallpapers (Nov 2026 preview).

Monochrome wallpapers (no vivid colour, or colourfulness < MONO: a few tiny
coloured details don't count) get the "inverse shade" set instead: a
near-neutral ladder whose lightness is the inverse of the wallpaper's (dark
wallpaper -> almost-white accents, light one -> deeper, more coloured ones)
and whose hue is the complement of the image's grey cast (stock cyan's hue
when it has none). Pink and purple step +-40 deg from it and sit at different
lightness, so they stay apart for colour-blind eyes too; Theme.alert stays
red, so warnings still stand out on a monochrome bar.
"""
import colorsys
import json
import math
import os
import subprocess
import sys

MATUGEN = "@matugen@"
MAGICK = "@magick@"

STOCK = {
    "accent": "#00ffc8", "accentText": "#00ffc8", "accentHi": "#00ffc8",
    "accentDim": "#563466", "accent2": "#ff0055", "accent2Text": "#ff0055",
    "accent3": "#d57bff",
}
SEMANTIC = {"orange": "#ff9a3c", "yellow": "#f4ef00", "green": "#00ff9c",
            "dim2": "#9a86a6", "dim": "#6d5a78"}   # Theme.qml: fixed status colours + greys
BAND = (15, 185)
PINK_TRY = (173, 150, 200, 130, 225, 105, 250)
PURPLE_TRY = (114, -60, 90, -90, 60, -120, 140)
VIOLET = (260, 335)
MIN_SEP = 45
ACC_MIN, SEM_MIN = 0.06, 0.045
TONE_CYAN, TONE_PINK, TONE_PURPLE = 80, 60, 70
MONO = 0.002        # colourfulness (share of pixels x sat x val^2) below which a wallpaper is monochrome
CAST_MIN = 0.005    # OKLab chroma of the mean colour that counts as a grey cast
DARK_MAX = 0.6      # mean OKLab lightness below which a monochrome wallpaper counts as dark
# monochrome ladders (OKLCH): lightness per token, one chroma
MONO_DARK = {"accentText": 0.94, "accent2": 0.84, "accent3": 0.74,
             "accent": 0.86, "accentHi": 0.97, "accentDim": 0.36, "accent2Text": 0.89, "C": 0.035}
MONO_LIGHT = {"accentText": 0.86, "accent2": 0.72, "accent3": 0.79,
              "accent": 0.78, "accentHi": 0.93, "accentDim": 0.38, "accent2Text": 0.79, "C": 0.09}


# ── colour maths ──────────────────────────────────────────────────────────
def rgb(h):
    return [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]


def hue(h):
    return colorsys.rgb_to_hls(*rgb(h))[0] * 360


def rotate(h, deg):
    hh, l_, s = colorsys.rgb_to_hls(*rgb(h))
    out = colorsys.hls_to_rgb(((hh * 360 + deg) % 360) / 360, l_, s)
    return "#%02x%02x%02x" % tuple(round(c * 255) for c in out)


def hdist(a, b):
    d = abs(a - b) % 360
    return min(d, 360 - d)


def linear(h):
    return [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb(h)]


def oklab(lin):
    r, g, b = lin
    lm = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ** (1 / 3)
    mm = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ** (1 / 3)
    sm = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ** (1 / 3)
    return (0.2104542553 * lm + 0.7936177850 * mm - 0.0040720468 * sm,
            1.9779984951 * lm - 2.4285922050 * mm + 0.4505937099 * sm,
            0.0259040371 * lm + 0.7827717662 * mm - 0.8086757660 * sm)


def oklch(h):
    L, a, b = oklab(linear(h))
    return L, math.hypot(a, b), math.degrees(math.atan2(b, a)) % 360


def oklch_hex(L, C, H):
    """OKLCH -> sRGB hex, out-of-gamut colours brought in by lowering chroma"""
    for _ in range(60):
        a, b = C * math.cos(math.radians(H)), C * math.sin(math.radians(H))
        lm = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3
        mm = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3
        sm = (L - 0.0894841775 * a - 1.2914855480 * b) ** 3
        lin = (4.0767416621 * lm - 3.3077115913 * mm + 0.2309699292 * sm,
               -1.2684380046 * lm + 2.6097574011 * mm - 0.3413193965 * sm,
               -0.0041960863 * lm - 0.7034186147 * mm + 1.7076147010 * sm)
        if all(-1e-4 <= c <= 1 + 1e-4 for c in lin):
            break
        C *= 0.95

    def g(c):
        c = min(1, max(0, c))
        return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055
    return "#%02x%02x%02x" % tuple(round(g(c) * 255) for c in lin)


MACHADO = {
    "protan": [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]],
    "deutan": [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]],
    "tritan": [[1.255528, -0.076749, -0.178779], [-0.078411, 0.930809, 0.147602], [0.004733, 0.691367, 0.303900]],
}


def seen(h, kind):
    lin = linear(h)
    if kind == "normal":
        return oklab(lin)
    m = MACHADO[kind]
    return oklab([min(1, max(0, sum(m[i][j] * lin[j] for j in range(3)))) for i in range(3)])


def worst(a, b):
    """smallest OKLab distance over normal vision and the three dichromacies"""
    return min(math.dist(seen(a, k), seen(b, k)) for k in ("normal", "protan", "deutan", "tritan"))


def is_red(h):
    _, c, hh = oklch(h)
    return c > 0.14 and 15 < hh < 45     # true red, not pink/magenta


def is_green(h):
    _, c, hh = oklch(h)
    return c > 0.10 and 120 < hh < 170


def is_blue(h):
    _, c, hh = oklch(h)
    return c > 0.13 and 250 < hh < 280   # true blue, not azure/violet


def famous(a, b):
    for x, y in ((a, b), (b, a)):
        if is_red(x) and is_green(y):
            return "red/green"
        if is_red(x) and is_blue(y):
            return "red/blue"
    return None


# ── matugen ───────────────────────────────────────────────────────────────
_palettes = {}


def palette(seed):
    if seed not in _palettes:
        out = subprocess.run([MATUGEN, "color", "hex", seed, "--json", "hex", "--dry-run", "-t", "scheme-content"],
                             capture_output=True, text=True, check=True).stdout
        _palettes[seed] = json.loads(out)
    return _palettes[seed]


def tone(seed, t):
    v = palette(seed)["palettes"]["primary"][str(t)]
    return v["color"] if isinstance(v, dict) else v


# ── the image ─────────────────────────────────────────────────────────────
def measure(img):
    """(colourfulness, mean OKLab L, grey-cast chroma, grey-cast hue) from a
    120x120 copy quantised to 64 colours; colourfulness = dominant()'s weight
    (pixels x sat x val^2 over the vivid colours) as a share of all pixels"""
    out = subprocess.run([MAGICK, img + "[0]", "-resize", "120x120!", "-colors", "64", "-depth", "8",
                          "-format", "%c", "histogram:info:-"], capture_output=True, text=True, check=True).stdout
    N = vw = Ls = As = Bs = 0.0
    for line in out.splitlines():
        head = line.split(":", 1)
        if len(head) < 2 or "(" not in head[1]:
            continue
        try:
            n = int(head[0])
            R, G, B = (int(float(v)) for v in head[1].split("(", 1)[1].split(")", 1)[0].split(",")[:3])
        except ValueError:
            continue
        l, a, b = oklab(linear("#%02x%02x%02x" % (R, G, B)))
        N += n
        Ls, As, Bs = Ls + n * l, As + n * a, Bs + n * b
        mx, mn = max(R, G, B) / 255, min(R, G, B) / 255
        sat = (mx - mn) / mx if mx else 0
        if sat >= 0.25 and mx >= 0.25:
            vw += n * sat * mx * mx
    if not N:
        raise ValueError("empty histogram")
    A, B = As / N, Bs / N
    return vw / N, Ls / N, math.hypot(A, B), math.degrees(math.atan2(B, A)) % 360


def derive_mono(meanL, cast_c, cast_h):
    """the "inverse shade" set for a monochrome wallpaper"""
    h = (cast_h + 180) % 360 if cast_c >= CAST_MIN else oklch(STOCK["accent"])[2]
    lad = MONO_DARK if meanL < DARK_MAX else MONO_LIGHT
    shift = {"accent2": 40, "accent2Text": 40, "accent3": -40}
    out = {k: oklch_hex(L, lad["C"], h + shift.get(k, 0)) for k, L in lad.items() if k != "C"}
    out.update(source="", source2="", source3="", offsets=[None, None],
               notes=["monochrome (%s, L %.2f, %s): inverse shade" % (
                   "dark" if meanL < DARK_MAX else "light", meanL,
                   "cast %.3f @ %d deg -> hue %d" % (cast_c, cast_h, h) if cast_c >= CAST_MIN else "no cast -> stock hue")])
    return out


# ── derivation ────────────────────────────────────────────────────────────
def derive(src):
    notes = []
    seeds = [src]

    def problem(c, chosen):
        for o in chosen:
            f = famous(c, o)
            if f:
                return f
            if worst(c, o) < ACC_MIN:
                return "close to " + o
        for n, s in SEMANTIC.items():
            if worst(c, s) < SEM_MIN:
                return "close to " + n
        return None

    def pick(slot, tries, t, chosen, fallback):
        best = None
        for off in tries:
            s = rotate(src, off)
            if BAND[0] < hue(s) < BAND[1] or any(hdist(hue(s), hue(x)) < MIN_SEP for x in seeds):
                continue
            c = tone(s, t)
            why = problem(c, chosen)
            if not why:
                seeds.append(s)
                return s, off
            notes.append("%s %+d: %s" % (slot, off, why))
            if not any(famous(c, o) for o in chosen):
                score = min(worst(c, o) for o in chosen + list(SEMANTIC.values()))
                if best is None or score > best[0]:
                    best = (score, s, off)
        if best:
            notes.append("%s: least-bad %+d" % (slot, best[2]))
            seeds.append(best[1])
            return best[1], best[2]
        notes.append(slot + ": stock")
        return None, None

    cyan = tone(src, TONE_CYAN)
    out = {
        "accent": tone(src, 60), "accentText": cyan,
        "accentHi": tone(src, 90), "accentDim": tone(src, 35),
    }
    s2, o2 = pick("pink", PINK_TRY, TONE_PINK, [cyan], None)
    if s2:
        out["accent2"], out["accent2Text"] = tone(s2, TONE_PINK), tone(s2, 70)
    else:
        out["accent2"], out["accent2Text"] = STOCK["accent2"], STOCK["accent2Text"]
    violet_first = sorted(PURPLE_TRY, key=lambda off: not (VIOLET[0] <= hue(rotate(src, off)) <= VIOLET[1]))
    s3, o3 = pick("purple", violet_first, TONE_PURPLE, [cyan, out["accent2"]], None)
    out["accent3"] = tone(s3, TONE_PURPLE) if s3 else STOCK["accent3"]
    out.update(source=src, source2=s2 or "", source3=s3 or "",
               offsets=[o2, o3], notes=notes)
    return out


def main():
    src, state = sys.argv[1].strip().lower(), sys.argv[2]
    img = sys.argv[3] if len(sys.argv) > 3 else ""
    out = dict(STOCK, source="", source2="", source3="", offsets=[None, None], notes=["grey wallpaper: stock"])
    m = None
    if img and os.path.isfile(img):
        try:
            m = measure(img)
        except (subprocess.CalledProcessError, ValueError, OSError):
            m = None
    if m and (m[0] < MONO or not src):
        out = derive_mono(*m[1:])
        if len(src) == 7 and src.startswith("#"):
            out["notes"].append("ignored seed %s (colourfulness %.4f)" % (src, m[0]))
    elif len(src) == 7 and src.startswith("#"):
        try:
            out = derive(src)
            # full matugen JSON for the source, for debugging (`jq` it)
            tmp = os.path.join(state, "palette.json.tmp")
            with open(tmp, "w") as f:
                json.dump(palette(src), f, indent=2)
            os.replace(tmp, os.path.join(state, "palette.json"))
        except (subprocess.CalledProcessError, ValueError, KeyError) as e:
            out["notes"] = ["matugen failed: stock (%s)" % e.__class__.__name__]
    tmp = os.path.join(state, "accent-colors.json.tmp")
    with open(tmp, "w") as f:
        json.dump(out, f)
        f.write("\n")
    os.replace(tmp, os.path.join(state, "accent-colors.json"))
    print(out["accent"], out["accentDim"], out["accentText"], out["accent3"], out["accent2"], out["accent2Text"], out["accentHi"])


if __name__ == "__main__":
    main()
