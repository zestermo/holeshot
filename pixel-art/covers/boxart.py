"""Box art painted at its final size (240x320) for the two big games.

Each cover is painted in smooth colour with hard-edged shapes, then reduced to a small palette with an
ordered dither so it sits with the rest of the shelf. Lettering goes on after the dither so it stays crisp.
"""
import math
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

FONTS = Path("C:/Windows/Fonts")
W, H = 240, 320
YS, XS = np.mgrid[0:H, 0:W].astype(float)
BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0
INK = "#0e0f17"


def rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], float)


def rgba(h, a=255):
    return tuple(int(v) for v in rgb(h)) + (a,)


def ramp(t, stops):
    """t (array, 0..1) -> smooth colour through evenly spaced hex stops."""
    t = np.clip(np.asarray(t, float), 0, 1)
    cols = np.array([rgb(s) for s in stops])
    pos = t * (len(cols) - 1)
    i = np.minimum(pos.astype(int), len(cols) - 2)
    f = (pos - i)[..., None]
    return cols[i] + (cols[i + 1] - cols[i]) * f


def poly(pts):
    im = Image.new("L", (W, H), 0)
    ImageDraw.Draw(im).polygon([(float(x), float(y)) for x, y in pts], fill=255)
    return np.array(im) > 0


def stroke(pts, width):
    im = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(im)
    pts = [(float(x), float(y)) for x, y in pts]
    d.line(pts, fill=255, width=width, joint="curve")
    r = width / 2
    if width > 2:
        for x, y in (pts[0], pts[-1]):
            d.ellipse((x - r, y - r, x + r, y + r), fill=255)
    return np.array(im) > 0


def ellipse(cx, cy, rx, ry):
    return ((XS - cx) / rx) ** 2 + ((YS - cy) / ry) ** 2 <= 1


def rect(x0, y0, x1, y1):
    return (XS >= x0) & (XS < x1) & (YS >= y0) & (YS < y1)


def grow(mask, n=1):
    return np.array(Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(2 * n + 1))) > 0


def shrink(mask, n=1):
    return ~grow(~mask, n)


def shift(mask, dx, dy):
    out = np.zeros_like(mask)
    h, w = mask.shape
    xs0, xs1 = max(0, dx), min(w, w + dx)
    ys0, ys1 = max(0, dy), min(h, h + dy)
    out[ys0:ys1, xs0:xs1] = mask[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx]
    return out


def soft(arr, r):
    """Gaussian blur of a 0..1 field."""
    im = Image.fromarray((np.clip(arr, 0, 1) * 255).astype(np.uint8))
    return np.array(im.filter(ImageFilter.GaussianBlur(r)), float) / 255


def noise(seed, sx, sy, octaves=4):
    """Fractal value noise 0..1; sx, sy are the size in pixels of the largest blobs."""
    rng = np.random.default_rng(seed)
    out = np.zeros((H, W))
    amp, total = 1.0, 0.0
    for _ in range(octaves):
        gw, gh = max(2, int(W / sx) + 2), max(2, int(H / sy) + 2)
        g = Image.fromarray((rng.random((gh, gw)) * 255).astype(np.uint8))
        big = np.array(g.resize((int(gw * sx), int(gh * sy)), Image.BICUBIC), float)[:H, :W] / 255
        out += big * amp
        total += amp
        amp *= 0.5
        sx, sy = max(1.5, sx / 2), max(1.5, sy / 2)
    return out / total


class Paint:
    def __init__(self):
        self.px = np.zeros((H, W, 3), float)

    def fill(self, mask, color, alpha=1.0):
        """color: hex or HxWx3 array. alpha: number or HxW array."""
        col = rgb(color) if isinstance(color, str) else color
        a = (np.broadcast_to(np.asarray(alpha, float), (H, W)) * mask)[..., None]
        self.px = self.px * (1 - a) + col * a

    def light(self, color, amount):
        """Add light: amount is an HxW array."""
        self.px = self.px + rgb(color) * np.asarray(amount, float)[..., None]

    def shade(self, mask, amount, color=INK):
        self.fill(mask, color, amount)

    def outline(self, mask, color=INK, n=1, alpha=1.0):
        self.fill(grow(mask, n) & ~mask, color, alpha)

    def flare(self, cx, cy, r, color, power=1.0, streak=0.0):
        d = np.hypot(XS - cx, YS - cy)
        g = power / (1 + (d / r) ** 2) ** 1.5
        if streak:
            g += streak * np.exp(-np.abs(YS - cy) / 1.1) * np.exp(-np.abs(XS - cx) / (r * 5))
            g += streak * 0.6 * np.exp(-np.abs(XS - cx) / 1.1) * np.exp(-np.abs(YS - cy) / (r * 3))
        self.light(color, g)

    def finish(self, colors=64, spread=22):
        """Reduce to a palette with an ordered dither."""
        px = np.clip(self.px, 0, 255)
        base = Image.fromarray(px.astype(np.uint8))
        pal = np.array(base.quantize(colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).getpalette()[:colors * 3], float).reshape(-1, 3)
        pal = np.unique(pal, axis=0)
        yy, xx = np.mgrid[0:H, 0:W]
        v = px + ((BAYER[yy % 4, xx % 4] - 0.5) * spread)[..., None]
        d = ((v[:, :, None, :] - pal[None, None, :, :]) ** 2).sum(-1)
        return Image.fromarray(pal[d.argmin(-1)].astype(np.uint8))


def lettering(text, font, size, stops, outline=INK, ow=2, depth=0, depth_color=INK, ddx=1, ddy=1, shear=0.0, spacing=0, max_w=None, edge=None, under=None, bands=None, arc=0):
    """Hard-edged display lettering: gradient face, bevelled edges, outline and a stacked extrusion."""
    def make(sz):
        f = ImageFont.truetype(str(FONTS / font), sz)
        return f, f.getlength(text) + spacing * (len(text) - 1)
    f, tw = make(size)
    while max_w and tw + (size * abs(shear)) > max_w - ow * 2 - depth:
        size -= 1
        f, tw = make(size)
    asc, desc = f.getmetrics()
    m = Image.new("L", (int(tw) + 8, asc + desc + 4), 0)
    d = ImageDraw.Draw(m)
    x = 4
    for ch in text:
        d.text((round(x), 2), ch, font=f, fill=255)
        x += f.getlength(ch) + spacing
    mask = np.array(m) > 120
    rows = np.where(mask.any(1))[0]
    mask = mask[rows[0]:rows[-1] + 1]
    if arc:
        th, tw2 = mask.shape
        out = np.zeros((th + abs(arc), tw2), bool)
        for cx in range(tw2):
            u = (cx - tw2 / 2) / (tw2 / 2)
            dy = int(round(arc * u * u)) if arc > 0 else int(round(-arc * (1 - u * u)))
            out[dy:dy + th, cx] = mask[:, cx]
        mask = out
    th = mask.shape[0]
    if shear:
        mi = Image.fromarray((mask * 255).astype(np.uint8))
        extra = int(math.ceil(th * abs(shear)))
        mi = mi.transform((mi.width + extra, th), Image.AFFINE, (1, shear, -th * shear if shear > 0 else 0, 0, 1, 0), Image.NEAREST)
        mask = np.array(mi) > 120
    pad = ow + depth + 2
    full = np.zeros((th + pad * 2, mask.shape[1] + pad * 2), bool)
    full[pad:pad + th, pad:pad + mask.shape[1]] = mask
    ring = np.array(Image.fromarray((full * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(2 * ow + 1))) > 0 if ow else full
    out = np.zeros(full.shape + (4,), np.uint8)
    for k in range(depth, 0, -1):
        sh = np.roll(np.roll(ring, k * ddy, 0), k * ddx, 1)
        out[sh] = rgba(depth_color)
    out[ring] = rgba(outline)
    yy, xx = np.mgrid[0:full.shape[0], 0:full.shape[1]]
    t = (yy - pad) / max(1, th - 1)
    n = bands or (len(stops) * 2)
    t = np.clip(np.floor(t * n + BAYER[yy % 4, xx % 4] * 0.9) / n, 0, 1)
    out[full, :3] = ramp(t, stops)[full]
    out[full, 3] = 255
    if edge:
        out[full & ~np.roll(full, 1, 0), :3] = rgb(edge)
    if under:
        out[full & ~np.roll(full, -1, 0), :3] = rgb(under)
    return Image.fromarray(out, "RGBA")


def put(base, img, cx, cy):
    base.alpha_composite(img, (int(round(cx - img.width / 2)), int(round(cy - img.height / 2))))


def seal(base):
    """The small publisher mark in the bottom corner."""
    d = ImageDraw.Draw(base)
    d.polygon([(5, 300), (76, 300), (70, 315), (5, 315)], fill=rgba("#0c0d12"))
    d.rectangle((5, 300, 8, 315), fill=rgba("#e3262e"))
    d.rectangle((10, 300, 12, 315), fill=rgba("#ffb000"))
    put(base, lettering("HOLESHOT", "impact.ttf", 13, ["#ffb000", "#ffb000"], "#0c0d12", 0, spacing=1), 42, 308)


def frame(base):
    d = ImageDraw.Draw(base)
    d.rectangle((0, 0, W - 1, H - 1), outline=rgba(INK))
    d.rectangle((1, 1, W - 2, H - 2), outline=rgba(INK))


# ---------------------------------------------------------------------------------------------------------------
# Gridiron Dynasty: a Portland Burnouts quarterback under the lights.

SUN = ["#4a1c06", "#8a3d0a", "#c9720f", "#f2a81c", "#ffd24a", "#fff0b0"]
WINE = ["#1c040c", "#3d0a1a", "#66122a", "#8f1c3a", "#b83a52", "#e07a86"]


def stadium(p):
    p.px[:] = ramp(YS / 250.0, ["#04061a", "#0a1036", "#182264", "#34348a", "#5a4a9c"])
    rng = np.random.default_rng(5)
    for _ in range(70):
        x, y = int(rng.integers(0, W)), int(rng.integers(0, 120))
        p.px[y, x] = rgb("#dfe6ff") * rng.uniform(0.5, 1)
    haze = noise(3, 70, 26)
    p.light("#6a78d8", np.clip(1 - np.abs(YS - 150) / 80, 0, 1) * haze * 0.55)

    # far stand: a bowl rim that dips in the middle, tiers of crowd below it
    rim = 150 - 34 * ((XS - 120) / 120) ** 2
    stand = YS > rim
    p.fill(stand, ramp((YS - rim) / 110, ["#1a1c4a", "#12143a", "#0a0c26"]))
    row = ((YS - rim) % 3 < 1)
    speck = rng.random((H, W))
    for lo, hi, c in ((0.0, 0.10, "#b83a52"), (0.10, 0.20, "#f2a81c"), (0.20, 0.27, "#e8ecff"), (0.27, 0.33, "#c98a5a"), (0.33, 0.40, "#5a6ad8")):
        p.fill(stand & ~row & (speck >= lo) & (speck < hi), c, 0.75)
    for k, dy in enumerate((30, 62)):
        band = stand & (YS - rim > dy) & (YS - rim < dy + 5)
        p.fill(band, "#05061a")
        p.fill(band & ((YS - rim) < dy + 1.5), "#9fb0ff", 0.8)
        p.fill(band & ((XS + k * 7) % 22 < 12) & (YS - rim > dy + 2) & (YS - rim < dy + 4), "#ffd24a", 0.9)
    p.fill((YS > rim - 3) & (YS <= rim), "#05061a")
    p.fill((YS > rim - 4) & (YS <= rim - 3), "#8f9cf0")

    # two light towers
    for x, lean in ((30, 1), (210, -1)):
        top = 96
        base = 150 - 34 * ((x - 120) / 120) ** 2
        for dx in (-4, 4):
            p.fill(stroke([(x + dx, base), (x + dx * 0.5, top + 10)], 2), "#05061a")
        for y in range(int(top) + 14, int(base), 9):
            p.fill(stroke([(x - 4, y), (x + 4, y + 9)], 1), "#05061a")
            p.fill(stroke([(x + 4, y), (x - 4, y + 9)], 1), "#05061a")
        bank = poly([(x - 17, top - 7 + lean * 3), (x + 17, top - 7 - lean * 3), (x + 17, top + 9 - lean * 3), (x - 17, top + 9 + lean * 3)])
        p.fill(bank, "#0a0c22")
        for i in range(5):
            for j in range(3):
                lx, ly = x - 13 + i * 6.5, top - 4 + j * 5 - lean * (i - 2) * 1.4
                p.fill(ellipse(lx, ly, 2.2, 1.8), "#ffffff")
        beam_x = x + lean * 110
        beam = poly([(x - 14, top), (x + 14, top), (beam_x + 80, 330), (beam_x - 70, 330)])
        fall = np.clip(1 - (YS - top) / 260, 0, 1)
        p.light("#aebcff", soft(beam.astype(float), 5) * fall * (0.25 + 0.3 * haze))
        p.flare(x, top + 1, 15, "#dfe8ff", 1.5, 0.9)
        p.flare(x, top + 1, 46, "#7f92ff", 0.42)


def helmet(p, cx, cy, rx, ry, yaw=35, pitch=11):
    a, t = math.radians(yaw), math.radians(pitch)
    def rot(v):
        x, y, z = v
        return np.array([x, y * math.cos(t) - z * math.sin(t), y * math.sin(t) + z * math.cos(t)])
    f, s, up = rot((math.cos(a), 0, math.sin(a))), rot((-math.sin(a), 0, math.cos(a))), rot((0, -1, 0))
    u, v = (XS - cx) / rx, (YS - cy) / ry
    disc = u * u + v * v < 1
    w = np.sqrt(np.clip(1 - u * u - v * v, 0, 1))
    F, S, U = u * f[0] + v * f[1] + w * f[2], u * s[0] + v * s[1] + w * s[2], u * up[0] + v * up[1] + w * up[2]

    def screen(q):
        return cx + q[0] * rx, cy + q[1] * ry

    # the face opening: forward of a line that sweeps ahead into the jaw flap, below the brow, corners rounded
    fmin = 0.50 + 0.85 * np.clip(-0.30 - U, 0, 1)
    ea, eb, r = F - fmin, 0.17 - U, 0.16
    opening = disc & (ea > 0) & (eb > 0) & ~((ea < r) & (eb < r) & ((r - ea) ** 2 + (r - eb) ** 2 > r * r))
    shell = disc & ~opening & (U > -0.80)
    inside = disc & ~shell

    # shell: glossy paint, key light high on the front, cold rim light from the towers behind
    key = np.array([-0.12, -0.74, 0.66])
    key /= np.linalg.norm(key)
    diff = np.clip(u * key[0] + v * key[1] + w * key[2], 0, 1)
    half = key + np.array([0, 0, 1.0])
    half /= np.linalg.norm(half)
    spec = np.clip(u * half[0] + v * half[1] + w * half[2], 0, 1) ** 60
    tone = 0.10 + 0.78 * diff ** 0.9
    p.fill(shell, ramp(tone, SUN))
    stripe = shell & (np.abs(S) < 0.105)
    p.fill(stripe, ramp(tone * 0.5 + 0.12, WINE))
    for side in (-1, 1):
        thin = shell & (np.abs(S - side * 0.17) < 0.028)
        p.fill(thin, ramp(tone, ["#5a5a78", "#a8aac8", "#e8ecff", "#ffffff"]))

    # decal on the side panel: a wheel throwing speed lines, drawn in the helmet's own coordinates
    side_on = shell & (S > 0.2)
    dF, dU = F - 0.02, U - 0.30
    rr = np.hypot(dF, dU)
    wheel = side_on & (rr < 0.235)
    p.fill(wheel, ramp(tone * 0.85, WINE))
    p.fill(side_on & (rr < 0.15), ramp(tone, ["#6a6a86", "#c8cce6", "#ffffff"]))
    p.fill(side_on & (rr < 0.065), ramp(tone * 0.85, WINE))
    spokes = (np.abs(np.sin(np.arctan2(dU, dF) * 2.5)) < 0.22) & (rr > 0.065) & (rr < 0.15)
    p.fill(side_on & spokes, ramp(tone * 0.7, WINE))
    for k, (du, length) in enumerate(((0.17, 0.36), (0.04, 0.48), (-0.10, 0.40), (-0.21, 0.26))):
        bar = side_on & (np.abs(dU - du) < 0.036) & (dF < -0.27 - 0.03 * abs(k - 1.5)) & (dF > -0.27 - length)
        p.fill(bar, ramp(tone * 0.85, WINE))

    # ear hole and vent
    ear = np.hypot(F - 0.10, U + 0.22)
    p.fill(shell & (S > 0) & (ear < 0.085), ramp(tone * 0.45, SUN))
    p.fill(shell & (S > 0) & (ear < 0.055), "#12060a")
    # darker lip around the opening and the bottom edge
    lip = shell & ((grow(inside, 3)) | (U < -0.74))
    p.shade(lip, 0.45, "#3a1404")
    p.fill(shell & grow(inside, 1), ramp(tone + 0.25, SUN))

    # light on the paint
    p.light("#fff6d8", shell * spec * 0.75)
    hx, hy = cx + half[0] * rx, cy + half[1] * ry
    for i in range(4):
        for j in range(2):
            p.fill(shell & ellipse(hx - 13 + i * 8 + j * 2, hy - 5 + j * 7, 2.6, 2.0), "#ffffff", 0.95)
    rimlight = (1 - w) ** 2.6
    p.light("#bcd4ff", shell * rimlight * np.clip(0.9 - v * 0.6, 0, 1) * np.where(stripe, 0.25, 0.8))
    p.shade(shell, np.clip((v - 0.25) * 0.75, 0, 0.5) * (1 - rimlight), "#2a0a10")

    # inside the opening: tinted visor above, face in shadow below
    p.fill(inside, "#10070c")
    visor = opening & (U > -0.33)
    rdy = 2 * w * v
    env = ramp(np.clip((rdy + 1) / 2, 0, 1), ["#05061a", "#0c1440", "#1c2a70", "#3a4a9c", "#0a0c20", "#070812"])
    p.fill(visor, env)
    horizon = np.exp(-((rdy + 0.02) / 0.07) ** 2)
    p.light("#cfe0ff", visor * horizon * 0.6)
    p.light("#ffd24a", visor * np.exp(-((rdy - 0.16) / 0.06) ** 2) * 0.22)
    glint = visor & (np.abs((XS - cx) - 0.45 * rx + (YS - cy) * 0.5) < 2.2) & (U > -0.2)
    p.fill(glint, "#ffffff", 0.75)
    p.fill(visor & grow(~visor & disc, 1), "#05061a")
    p.light("#bcd4ff", visor * (1 - w) ** 3 * 0.6)
    skin = opening & (U <= -0.33) & (F > fmin + 0.07)
    cast = np.clip((F - fmin - 0.07) / 0.16, 0.35, 1) * np.clip((-0.33 - U) / 0.08, 0.5, 1)
    p.fill(skin, ramp((0.48 + 0.6 * diff) * cast, ["#140806", "#3a1a10", "#6e3a22", "#a8643c", "#d89868"]))
    nose = screen(f * 0.93 + up * -0.39 + s * 0.16)
    p.fill(skin & ellipse(nose[0], nose[1], 5, 4), "#c98a5a", 0.8)
    p.fill(skin & ellipse(nose[0] + 1, nose[1] + 5, 5, 2), "#3a1a10", 0.8)
    mouth = screen(f * 0.84 + up * -0.58 + s * 0.14)
    p.fill(skin & stroke([(mouth[0] - 7, mouth[1] + 1), (mouth[0] + 5, mouth[1] - 1)], 2), "#2a100c")
    p.fill(skin & stroke([(mouth[0] - 5, mouth[1] + 5), (mouth[0] + 3, mouth[1] + 4)], 1), "#3a1a10", 0.7)

    # chin cup and strap
    chin = screen(f * 0.74 + up * -0.80 + s * 0.22)
    snap = screen(f * 0.34 + up * -0.50 + s * 0.79)
    strap = stroke([snap, (chin[0] - 14, chin[1] - 4), chin], 5)
    p.fill(strap, "#d8dcf0")
    p.fill(strap & shift(~strap, 0, -1), "#7a80a8")
    cup = ellipse(chin[0], chin[1], 13, 8)
    p.fill(cup, ramp((YS - chin[1] + 8) / 16, ["#ffffff", "#d8dcf0", "#8a90b8"]))
    p.outline(cup, "#2a2c48")
    p.fill(ellipse(snap[0], snap[1], 3, 3), "#fff0b0")
    p.outline(ellipse(snap[0], snap[1], 3, 3), "#4a1c06")

    # facemask: three hoops and two uprights, far side first
    def hoop(Uk, fwd, side, p0, p1, n=28):
        pts = []
        for i in range(n + 1):
            psi = math.radians(p0 + (p1 - p0) * i / n)
            pts.append(screen(f * fwd * math.cos(psi) + s * side * math.sin(psi) + up * Uk))
        return pts
    hoops = ((-0.30, 1.30, 0.96, 68), (-0.52, 1.30, 0.90, 60), (-0.74, 1.24, 0.80, 46))
    def bar(pts, width, stops):
        m = stroke(pts, width)
        p.fill(m, ramp(0.5 - (YS - YS[m].mean()) / 30 if m.any() else 0, stops))
        p.fill(m & shift(~m, 0, 1), stops[-1])
        p.fill(m & shift(~m, 0, -1), stops[0])
        p.outline(m, "#0a0c1c")
    far = ["#20243c", "#4a5070", "#7a80a8"]
    near = ["#5a6088", "#b8bedc", "#ffffff"]
    for Uk, fwd, side, end in hoops:
        bar(hoop(Uk, fwd, side, -58, 4), 4, far)
    for psi in (-24, 28):
        pts = [screen(f * fwd * math.cos(math.radians(psi)) + s * side * math.sin(math.radians(psi)) + up * Uk) for Uk, fwd, side, end in hoops]
        bar(pts, 4, far if psi < 0 else near)
    for Uk, fwd, side, end in hoops:
        bar(hoop(Uk, fwd, side, 0, end), 5, near)
    for Uk, fwd, side, end in hoops:
        end = hoop(Uk, fwd, side, end, end, 1)[0]
        clip = ellipse(end[0], end[1], 4, 4)
        p.fill(clip, "#e8ecff")
        p.outline(clip, "#0a0c1c")
    p.outline(disc & (shell | opening), INK, 1)
    return shell


def shoulders(p, cx, top):
    """Pads and jersey, seen from the same low three-quarter angle as the helmet."""
    body = poly([(-4, 324), (0, top + 44), (18, top + 22), (52, top + 8), (cx - 30, top), (cx + 44, top + 4), (cx + 84, top + 16), (232, top + 34), (244, top + 60), (244, 324)])
    lit = np.clip(1.1 - (YS - top) / 70 - np.abs(XS - 90) / 260, 0, 1)
    p.fill(body, ramp(0.12 + 0.62 * lit, WINE))
    mesh = body & ((XS + YS) % 4 < 1) & ((XS - YS) % 4 < 1)
    p.shade(mesh, 0.35, "#1c040c")
    # shoulder caps
    for pts, hi in (([(0, top + 44), (18, top + 22), (52, top + 8), (86, top + 6), (74, top + 40), (40, top + 62), (0, top + 70)], 0.9),
                    ([(cx + 62, top + 8), (cx + 84, top + 16), (232, top + 34), (244, top + 60), (244, top + 84), (cx + 72, top + 44)], 0.6)):
        cap = poly(pts) & body
        p.fill(cap, ramp(0.2 + 0.7 * lit * hi, WINE))
        p.fill(cap & ~shift(cap, 0, 1) & shift(body, 0, 2), "#1c040c")
    # a gold yoke over the pads, piped in white
    yoke = body & ~shift(body, 0, 13)
    p.fill(yoke, ramp(0.30 + 0.62 * lit, SUN))
    pipe = body & shift(yoke, 0, 3) & ~yoke
    p.fill(pipe, ramp(0.4 + 0.6 * lit, ["#6a6a86", "#c8cce6", "#ffffff"]))
    p.fill(body & shift(pipe, 0, 2) & ~pipe & ~yoke, "#1c040c", 0.7)
    # collar
    collar = stroke([(cx - 34, top + 2), (cx - 6, top + 16), (cx + 30, top + 18), (cx + 58, top + 6)], 7) & body
    p.fill(collar, ramp(0.3 + 0.6 * lit, SUN))
    p.fill(collar & shift(~collar, 0, -1), "#4a1c06")
    p.shade(body, np.clip((YS - top - 10) / 110, 0, 0.55), "#12020a")
    for x0, y0, x1, y1 in ((40, 26, 78, 74), (60, 22, 92, 60), (cx + 70, 22, cx + 52, 66), (cx + 96, 30, cx + 84, 80)):
        fold = stroke([(x0, top + y0), ((x0 + x1) / 2 + 3, top + (y0 + y1) / 2), (x1, top + y1)], 3) & body
        p.shade(fold, 0.5, "#1c040c")
        p.fill(shift(fold, -2, 0) & body & ~fold, "#b83a52", 0.35)
    # number across the chest
    num = lettering("12", "impact.ttf", 78, ["#fff0b0", "#ffd24a", "#f2a81c", "#c9720f"], "#ffffff", 2, shear=0.10, bands=8)
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    layer.alpha_composite(num, (int(cx - 18), int(top + 30)))
    na = np.array(layer)
    m = (na[..., 3] > 0) & body
    p.fill(m, na[..., :3].astype(float) * (0.80 + 0.20 * lit)[..., None])
    # rim light
    edge_l = body & ~shift(body, 2, 2)
    edge_r = body & ~shift(body, -2, 2)
    p.light("#bcd4ff", (edge_l | edge_r) * 0.6)
    p.outline(body, INK, 1)
    return body


def ball_in_hand(p, cx, cy, ang, L, R):
    """A football held up in a gloved hand: fingertips over the top edge, thumb under."""
    a = math.radians(ang)
    ca, sa = math.cos(a), math.sin(a)
    lx, ly = (XS - cx) * ca + (YS - cy) * sa, -(XS - cx) * sa + (YS - cy) * ca
    def at(u, v):
        return cx + u * ca - v * sa, cy + u * sa + v * ca
    prof = R * np.clip(1 - (lx / L) ** 2, 0, 1) ** 0.62
    m = (np.abs(lx) < L) & (np.abs(ly) < prof)
    arm = poly([at(-L * 0.5, R * 0.2), at(L * 0.2, R * 0.5), (cx + 34, 326), (cx - 14, 326)])
    p.fill(arm, ramp(0.35 + (XS - cx) / 90, WINE))
    p.fill(arm & (np.abs(YS - 313) < 3), "#e8ecff")
    p.outline(arm, INK)
    q = np.clip(ly / np.maximum(prof, 1), -1, 1)
    z = np.sqrt(1 - q * q)
    tone = 0.18 + 0.55 * z - 0.30 * q * ca + 0.12 * lx / L * sa
    grain = noise(17, 3, 3, 2)
    p.fill(m, ramp(tone + (grain - 0.5) * 0.16, ["#220e06", "#4f2410", "#84441e", "#b46c36", "#e2a468"]))
    for side in (-1, 1):
        p.fill(m & (np.abs(lx - side * L * 0.66) < L * 0.055), ramp(tone + 0.25, ["#6a6a86", "#c8cce6", "#ffffff"]))
    seam = -R * 0.30
    p.fill(m & stroke([at(-L * 0.34, seam), at(L * 0.34, seam)], 2), "#f4f0e0")
    for k in range(-3, 4):
        p.fill(m & stroke([at(k * L * 0.095, seam - 4.5), at(k * L * 0.095, seam + 4.5)], 2), "#f4f0e0")
    p.light("#bcd4ff", (m & ~shift(m, 1, 2)) * 0.55)
    p.outline(m, INK)
    glove = ["#5a5e80", "#b0b6d4", "#f4f6ff"]
    for u in (-0.34, -0.10, 0.14, 0.38):
        pr = R * (1 - u * u) ** 0.62
        tip = stroke([at(u * L - 1, -pr - 3), at(u * L + 2, -pr + 9)], 9)
        p.fill(tip, ramp(0.9 - (ly + pr + 4) / 22, glove))
        p.fill(tip & stroke([at(u * L - 3, -pr + 2), at(u * L + 5, -pr + 3)], 1), "#8f1c3a")
        p.outline(tip, INK)
    pr = R * (1 - 0.3 ** 2) ** 0.62
    thumb = stroke([at(-0.30 * L, pr + 3), at(-0.20 * L, pr - 9)], 10)
    p.fill(thumb, ramp(0.75 - (pr - ly) / 26, glove))
    p.outline(thumb, INK)


def confetti(p, seed, n, y1, big=False):
    rng = np.random.default_rng(seed)
    cols = ["#ffd24a", "#f2a81c", "#b83a52", "#ffffff", "#e07a86", "#fff0b0"]
    for _ in range(n):
        x, y = rng.uniform(0, W), rng.uniform(0, 1) ** 1.3 * y1
        a = rng.uniform(0, math.pi)
        l, t = (rng.uniform(4, 7), rng.uniform(2, 3.5)) if big else (rng.uniform(2, 4), rng.uniform(1, 2))
        dx, dy = math.cos(a) * l, math.sin(a) * l
        px_, py_ = -math.sin(a) * t, math.cos(a) * t
        m = poly([(x, y), (x + dx, y + dy), (x + dx + px_, y + dy + py_), (x + px_, y + py_)])
        c = cols[int(rng.integers(0, len(cols)))]
        p.fill(m, c, 0.95 if big else 0.85)
        if big:
            p.fill(m & ~shift(m, 0, 1), "#ffffff", 0.5)


def gridiron():
    p = Paint()
    stadium(p)
    confetti(p, 21, 60, 240)
    cx, cy = 116, 172
    # a soft dark halo so the figure separates from the crowd
    p.shade(np.ones((H, W), bool), soft(ellipse(cx, cy + 30, 96, 110).astype(float), 14) * 0.45, "#04061a")
    neck = poly([(cx - 30, cy + 40), (cx + 44, cy + 48), (cx + 50, cy + 90), (cx - 36, cy + 90)])
    p.fill(neck, ramp((XS - cx + 30) / 90, ["#2a140e", "#5a2e1c", "#3a1c12"]))
    shoulders(p, cx, cy + 62)
    helmet(p, cx, cy, 80, 76)
    ball_in_hand(p, 199, 281, -32, 42, 24)
    confetti(p, 8, 9, 300, big=True)
    vign = np.hypot((XS - W / 2) / (W / 2), (YS - H / 2) / (H / 2))
    p.shade(np.ones((H, W), bool), np.clip((vign - 0.85) * 1.1, 0, 0.6), "#04061a")
    p.shade(YS < 90, np.clip(1 - YS / 90, 0, 1) * 0.45, "#04061a")
    out = p.finish(96).convert("RGBA")

    d = ImageDraw.Draw(out)
    put(out, lettering("GRIDIRON", "impact.ttf", 60, ["#ffffff", "#f4f6ff", "#c8d0f0", "#7f8cc8", "#e8ecff", "#ffffff"], "#16183a", 2, depth=4, depth_color="#8f1c3a", ddx=1, ddy=1, shear=0.16, max_w=232, edge="#ffffff", under="#5a6aa8", bands=10), 120, 36)
    ry = 71
    d.polygon([(22, ry - 10), (40, ry - 10), (36, ry + 14), (14, ry + 14), (24, ry + 2)], fill=rgba("#3d0a1a"), outline=rgba(INK))
    d.polygon([(200, ry - 14), (222, ry - 14), (212, ry - 2), (224, ry + 10), (204, ry + 10)], fill=rgba("#3d0a1a"), outline=rgba(INK))
    d.polygon([(36, ry - 12), (212, ry - 12), (206, ry + 12), (30, ry + 12)], fill=rgba("#8f1c3a"), outline=rgba(INK))
    d.line([(38, ry - 10), (210, ry - 10)], fill=rgba("#e07a86"))
    d.line([(33, ry + 9), (205, ry + 9)], fill=rgba("#3d0a1a"))
    put(out, lettering("DYNASTY", "ariblk.ttf", 20, ["#fff8d0", "#ffd24a", "#f2a81c", "#c9720f"], "#2a0612", 1, depth=1, depth_color="#1c040c", ddx=0, shear=0.16, spacing=5, max_w=170, edge="#ffffff"), 121, ry)
    seal(out)
    frame(out)
    return out.convert("RGB")


def crown_country():
    return gridiron()
