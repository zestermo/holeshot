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
    for ch in (text if spacing else [text]):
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
    put(base, lettering("HOLESHOT", "tahomabd.ttf", 10, ["#ffb000", "#ffb000"], "#0c0d12", 0, spacing=1), 42, 308)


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


# ---------------------------------------------------------------------------------------------------------------
# Crown & Country: the king and his banner on a rise at sundown, the realm laid out below the castle.

STONE = ["#f6d9a6", "#d9a98c", "#9a6f86", "#5e4470"]
ROOF = ["#e0683e", "#b8423a", "#7a2a40"]
GOLD = ["#8a5a10", "#d89a20", "#ffd95a", "#fff0b0"]
HORIZON = 184


def smooth(pts, times=3):
    pts = [tuple(map(float, q)) for q in pts]
    for _ in range(times):
        out = [pts[0]]
        for a, b in zip(pts, pts[1:]):
            out.append(tuple(a[i] * 0.75 + b[i] * 0.25 for i in range(len(a))))
            out.append(tuple(a[i] * 0.25 + b[i] * 0.75 for i in range(len(a))))
        out.append(pts[-1])
        pts = out
    return pts


def ribbon(pts):
    """A path of (x, y, width) as a mask."""
    pts = smooth(pts)
    left, right = [], []
    for i, (x, y, w) in enumerate(pts):
        ax, ay = pts[max(0, i - 1)][:2]
        bx, by = pts[min(len(pts) - 1, i + 1)][:2]
        dx, dy = bx - ax, by - ay
        n = math.hypot(dx, dy) or 1
        left.append((x - dy / n * w / 2, y + dx / n * w / 2))
        right.append((x + dy / n * w / 2, y - dx / n * w / 2))
    return poly(left + right[::-1])


def hill_y(x):
    return 203 - 43 * np.exp(-((x - 174) / 44.0) ** 2)


def sky(p):
    p.px[:] = ramp(YS / 182.0, ["#1d1746", "#33215f", "#6a3278", "#b34a70", "#e87a55", "#ffb860", "#ffe6a0"])
    sx, sy = 27, 129
    ang = np.arctan2(YS - sy, XS - sx)
    dist = np.hypot(XS - sx, YS - sy)
    rays = np.clip(np.sin(ang * 17 + 0.6) * 0.6 + np.sin(ang * 41) * 0.4, 0, 1) * np.clip(1 - dist / 230, 0, 1)
    p.light("#ffd080", rays * 0.20)
    # clouds: long bars, purple above, lit from underneath
    for seed, y0, span, thresh, size in ((4, 96, 34, 0.50, 80), (9, 132, 22, 0.52, 60), (13, 52, 40, 0.55, 110)):
        n = noise(seed, size, 13)
        a = np.clip((n - thresh) * 7, 0, 1) * np.clip(1 - np.abs(YS - y0) / span, 0, 1) ** 0.7
        a = np.clip(a * 1.6, 0, 1)
        under = np.clip((a - np.roll(a, -3, 0)) * 2.2, 0, 1)
        warm = np.clip(1 - dist / 260, 0.15, 1)
        body = ramp(np.clip(YS / 170, 0, 1), ["#3a2866", "#5c3478", "#94487a", "#c8607a"])
        lit = ramp(warm, ["#e0707a", "#ff9c60", "#ffd890"])
        p.fill(a > 0.02, body * (1 - under[..., None]) + lit * under[..., None], a * 0.92)
    p.flare(sx, sy, 34, "#ffd890", 0.85)
    p.fill(ellipse(sx, sy, 13, 13), "#fff6d8")
    rng = np.random.default_rng(2)
    for _ in range(26):
        x, y = int(rng.integers(0, W)), int(rng.integers(0, 60))
        p.px[y, x] = p.px[y, x] * 0.4 + rgb("#fff0e0") * 0.6


def mountains(p):
    far = 176 - 46 * (np.abs(np.sin(XS * 0.031 + 0.9)) * 0.55 + np.abs(np.sin(XS * 0.083 + 2.2)) * 0.30 + np.sin(XS * 0.27) * 0.05 + 0.10)
    slope = np.gradient(far, axis=1)
    m = (YS > far) & (YS < HORIZON + 4)
    depth = (YS - far) / 40
    p.fill(m, ramp(depth, ["#8a5290", "#b06a8c", "#e09a84"]))
    p.fill(m & (slope > 0.12) & (depth < 0.5), "#ffc890", 0.45)
    p.fill(m & (far < 146) & (YS - far < 5 + 3 * np.sin(XS * 0.9)) & (slope > -0.25), "#ffe8d0", 0.9)
    p.fill(m & (far < 146) & (YS - far < 4) & (slope <= -0.25), "#c8a0c8", 0.8)
    near = 184 - 24 * (np.abs(np.sin(XS * 0.045 + 3.9)) * 0.6 + np.abs(np.sin(XS * 0.12 + 1.0)) * 0.3 + 0.08)
    slope = np.gradient(near, axis=1)
    m = (YS > near) & (YS < HORIZON + 4)
    p.fill(m, ramp((YS - near) / 24, ["#5c3a74", "#7c4a7c", "#b8708a"]))
    p.fill(m & (slope > 0.1), "#f0a070", 0.35)
    p.light("#ffc070", np.clip(1 - np.abs(YS - HORIZON) / 16, 0, 1) * 0.22)


def fields(p):
    d = np.maximum(YS - HORIZON, 0.5)
    land = YS >= HORIZON
    gz = 420.0 / d
    warp = noise(31, 40, 22, 3) - 0.5
    gx = (XS - 126) * gz / 42.0 + gz * 0.55 + warp * 16
    rowf = np.log2(gz) * 2.3 + warp * 1.4
    row = np.floor(rowf)
    def h(a, b, k):
        v = np.sin(a * 12.9898 + b * 78.233 + k * 37.719) * 43758.5453
        return v - np.floor(v)
    cw = 15.0
    colf = (gx + h(row, 0, 1) * cw) / cw
    col = np.floor(colf)
    pick = h(row, col, 2)
    pal = np.array([rgb(c) for c in ("#e8b848", "#c8b444", "#86a43c", "#58823a", "#a87044", "#f0d070", "#6c943a", "#d8a040")])
    p.fill(land, pal[(pick * len(pal)).astype(int) % len(pal)])
    kind = h(row, col, 5)
    fx, fy = colf - col, rowf - row
    along = (kind > 0.45) & ((fx * 5) % 1 < 0.38)
    across = (kind <= 0.45) & (kind > 0.15) & ((fy * 4) % 1 < 0.35)
    p.shade(land & (along | across), 0.22, "#3a2a1c")
    hedge = (fx < 0.07) | (fy < 0.10)
    p.fill(land & hedge & (d > 6), "#2f5230", 0.85)
    p.fill(land & shift(hedge, 1, 1) & ~hedge & (d > 14), "#2a2040", 0.25)
    blot = noise(40, 60, 16, 3)
    p.shade(land, np.clip((blot - 0.5) * 1.6, 0, 0.2), "#3a2a5a")
    p.light("#ffd070", land * np.clip((0.5 - blot) * 0.5, 0, 0.16))
    p.fill(land, "#e8b47c", np.clip(1 - d / 46, 0, 1) ** 1.5 * 0.72)
    # a dark belt of woodland where the plain meets the mountains
    wood = land & (d < 5 + 4 * noise(8, 14, 4, 2))
    p.fill(wood, "#7a5278", 0.55)
    return land & hedge & (d > 8)


def tree(p, x, y, r):
    if r < 1.6:
        p.fill(rect(x, y - 2, x + 2, y), "#2f5230")
        p.fill(rect(x, y - 2, x + 1, y - 1), "#9cae44")
        return
    p.shade(ellipse(x + r * 1.9, y, r * 2.0, r * 0.45), 0.35, "#2a2040")
    p.fill(rect(x, y - r * 0.6, x + 1.5, y + 0.5), "#2a1a1c")
    top = ellipse(x, y - r * 1.3, r, r * 1.15)
    p.fill(top, "#27472c")
    p.fill(top & ellipse(x - r * 0.35, y - r * 1.55, r * 0.72, r * 0.7), "#5c8a38")
    p.fill(top & ellipse(x - r * 0.5, y - r * 1.75, r * 0.4, r * 0.35), "#c2c04c")
    p.fill(top & ~shift(top, 1, 0) & (YS < y - r * 1.1), "#ffd070")


def tower(p, x0, x1, y0, y1, round_=True):
    m = rect(x0, y0, x1, y1)
    t = np.clip((XS - x0) / max(1, x1 - x0), 0, 1)
    tone = t ** 0.9 if round_ else np.where(t < 0.42, 0.05, 0.72)
    p.fill(m, ramp(tone, STONE))
    p.shade(m & ((YS - y0) % 5 < 1) & (t > 0.1), 0.18, "#3d2b52")
    p.fill(m & (XS < x0 + 1), "#fff0c8")
    cap = rect(x0 - 1, y0 - 2, x1 + 1, y0 + 1)
    for x in range(int(x0) - 1, int(x1) + 1, 4):
        cap = cap | rect(x, y0 - 5, x + 2, y0 - 2)
    p.fill(cap, ramp((XS - x0) / max(1, x1 - x0) * 0.8, STONE))
    p.fill(rect(x0 - 1, y0 + 1, x1 + 1, y0 + 2), "#3d2b52", 0.6)


def cone(p, x0, x1, y, h, lean=0.38):
    cx = (x0 + x1) / 2
    full = poly([(x0 - 2, y), (cx, y - h), (x1 + 2, y)])
    litside = poly([(x0 - 2, y), (cx, y - h), (x0 + (x1 - x0) * lean, y)])
    p.fill(full, ROOF[2])
    p.fill(full & ~litside & (XS < cx + (x1 - x0) * 0.2), ROOF[1])
    p.fill(litside, ROOF[0])
    p.fill(full & ~shift(full, 1, 0) & litside, "#ffb070")


def pennant(p, x, y, length, color="#b8243a", pole=9):
    p.fill(rect(x, y, x + 1, y + pole), "#2a1a2c")
    fl = poly([(x + 1, y), (x + 1 + length * 0.5, y + 1.5), (x + 1 + length, y + 0.5), (x + 1 + length * 0.55, y + 3.5), (x + 1, y + 5)])
    p.fill(fl, color)
    p.fill(fl & (YS < y + 2), "#f06a50", 0.6)


def house(p, x, y, w, h, rh, steeple=False):
    wall = rect(x, y - h, x + w, y)
    p.fill(wall, "#f4dcae")
    p.fill(wall & (XS >= x + w * 0.6), "#9a748c")
    roof = poly([(x - 1, y - h), (x + w * 0.45, y - h - rh), (x + w + 1, y - h)])
    p.fill(roof, ROOF[2])
    p.fill(roof & poly([(x - 1, y - h), (x + w * 0.45, y - h - rh), (x + w * 0.45, y - h)]), ROOF[0])
    p.fill(rect(x + 1, y - h + 2, x + 2, y - h + 4), "#3d2b52")
    if w > 7:
        p.fill(rect(x + w * 0.6 + 1, y - h + 2, x + w * 0.6 + 2, y - h + 4), "#ffd060")
    if steeple:
        p.fill(rect(x + 2, y - h - rh - 6, x + 5, y - h), "#f4dcae")
        p.fill(rect(x + 4, y - h - rh - 6, x + 5, y - h), "#9a748c")
        sp = poly([(x + 1, y - h - rh - 6), (x + 3.5, y - h - rh - 16), (x + 6, y - h - rh - 6)])
        p.fill(sp, ROOF[1])
        p.fill(sp & (XS < x + 3.5), ROOF[0])


def castle(p):
    hy = hill_y(XS)
    hill = (YS > hy) & (YS < 210) & (hy < 201)
    side = np.clip((XS - 140) / 80.0, 0, 1)
    grass = ramp(side * 0.75 + (YS - hy) / 90, ["#c2be4c", "#8aa23c", "#557c3a", "#33543a", "#2a3a40"])
    p.fill(hill, grass, np.clip((210 - YS) / 7, 0, 1))
    p.shade(hill & (noise(51, 5, 3, 2) > 0.62), 0.22, "#2a3a40")
    # crag under the walls
    crag = poly([(138, 181), (143, 166), (150, 158), (204, 158), (211, 168), (216, 184), (200, 178), (184, 186), (166, 180), (150, 187)])
    p.fill(crag, ramp((XS - 138) / 80 + (YS - 158) / 60, ["#e8b890", "#a8788a", "#6a4a72", "#3d2b52"]))
    p.shade(crag & (noise(52, 6, 9, 2) > 0.6), 0.3, "#3d2b52")
    # back to front: keep, hall, gate tower, curtain wall and its round towers
    tower(p, 166, 184, 108, 160, round_=False)
    for wy in (116, 128, 140):
        p.fill(rect(170, wy, 172, wy + 4), "#3d2b52")
        p.fill(rect(178, wy, 180, wy + 4), "#2a1a3a")
    p.fill(rect(170, 128, 172, 132), "#ffd060")
    cone(p, 168, 182, 103, 17)
    pennant(p, 175, 76, 13, pole=11)
    hall = rect(150, 132, 168, 160)
    p.fill(hall, ramp(np.where(XS < 162, 0.08, 0.7), STONE))
    hr = poly([(148, 132), (155, 121), (164, 121), (170, 132)])
    p.fill(hr, ROOF[1])
    p.fill(hr & poly([(148, 132), (155, 121), (160, 121), (158, 132)]), ROOF[0])
    for wx in (153, 158):
        p.fill(rect(wx, 138, wx + 2, 143), "#ffd060")
    tower(p, 186, 198, 124, 160, round_=False)
    p.fill(rect(190, 130, 192, 134), "#3d2b52")
    tower(p, 146, 204, 146, 167, round_=False)
    wall = rect(146, 146, 204, 167)
    p.fill(wall, ramp((XS - 146) / 58.0 * 0.75 + 0.05, STONE))
    p.shade(wall & ((YS - 146) % 5 < 1), 0.16, "#3d2b52")
    gate = (rect(170, 154, 180, 167) | ellipse(175, 154, 5, 4)) & (YS < 167)
    p.fill(grow(gate, 1) & (YS < 167), "#fff0c8")
    p.fill(gate, "#2a1a3a")
    for gx in (172, 175, 178):
        p.fill(rect(gx, 151, gx + 1, 161) & gate, "#6e4f78")
    for x0, top in ((141, 134), (200, 138)):
        tower(p, x0, x0 + 11, top, 169)
        cone(p, x0, x0 + 11, top - 5, 15)
        p.fill(rect(x0 + 3, top + 8, x0 + 5, top + 13), "#3d2b52")
        pennant(p, x0 + 5, top - 27, 9, pole=8)
    # the town spilling down the sunny side
    rng = np.random.default_rng(12)
    homes = []
    for i in range(22):
        x = rng.uniform(98, 150)
        base = float(hill_y(np.array(x))) + rng.uniform(3, 20) + max(0, (x - 138)) * 0.9
        homes.append((base, x, rng.uniform(6, 10), rng.uniform(4, 6), rng.uniform(3, 5)))
    for i, (base, x, w, hh, rh) in enumerate(sorted(homes)):
        house(p, int(x), int(base), int(w), int(hh), int(rh), steeple=(i == 9))
    for x, y in ((112, 192), (131, 183)):
        puff = soft(ellipse(x + 3, y - 12, 3, 8).astype(float) + ellipse(x + 7, y - 22, 4, 6).astype(float), 2.5)
        p.light("#ffe0c0", puff * 0.3)


def windmill(p, x, y):
    body = poly([(x - 5, y), (x - 3, y - 22), (x + 3, y - 22), (x + 5, y)])
    p.fill(body, "#f4dcae")
    p.fill(body & (XS > x), "#9a748c")
    cap = poly([(x - 4, y - 22), (x, y - 28), (x + 4, y - 22)])
    p.fill(cap, ROOF[1])
    p.fill(cap & (XS < x), ROOF[0])
    p.fill(rect(x - 1, y - 6, x + 1, y), "#3d2b52")
    p.shade(ellipse(x + 14, y + 1, 14, 2.5), 0.35, "#2a2040")
    hx, hy = x, y - 23
    for k in range(4):
        a = math.radians(24 + k * 90)
        ex, ey = hx + math.cos(a) * 19, hy + math.sin(a) * 19
        p.fill(stroke([(hx, hy), (ex, ey)], 1), "#3d2b52")
        nx, ny = -math.sin(a) * 4.5, math.cos(a) * 4.5
        sx, sy = hx + math.cos(a) * 5, hy + math.sin(a) * 5
        sail = poly([(sx, sy), (ex, ey), (ex + nx, ey + ny), (sx + nx, sy + ny)])
        p.fill(sail, "#fff0c8", 0.9)
        p.fill(sail & ((XS + YS) % 3 < 1), "#9a748c", 0.7)


def water(p):
    river = ribbon([(246, 199, 2), (222, 204, 3), (196, 212, 4), (176, 224, 7), (169, 241, 12), (182, 258, 15), (206, 276, 20), (226, 298, 28), (236, 326, 36)])
    p.fill(grow(river, 1) & ~river, "#33543a")
    p.fill(river, ramp((YS - 199) / 120, ["#f4c4b4", "#d494ac", "#a870a4", "#7a56a0", "#4c3c84", "#2f2a5c"]))
    p.fill(river & ((YS % 4) < 1) & (((XS + YS * 3) % 13) < 7), "#ffe8b8", 0.55)
    p.fill(river & shift(~river, 2, 0), "#fff0c8", 0.7)
    p.shade(river & shift(~river, -3, 0), 0.4, "#2a2040")
    return river


def road(p):
    path = ribbon([(175, 167, 2), (170, 176, 2), (154, 186, 2), (146, 198, 3), (154, 212, 3), (158, 226, 4), (154, 242, 5), (140, 256, 6), (120, 264, 8), (110, 280, 10), (112, 298, 13), (128, 326, 17)])
    path |= ribbon([(155, 238, 4), (170, 241, 4), (188, 246, 4), (208, 243, 5), (228, 236, 5), (246, 233, 5)])
    p.fill(grow(path, 1) & ~path, "#6a5a3a", 0.6)
    p.fill(path, ramp((YS - 166) / 150, ["#ffe2a8", "#f0c88c", "#d8a878", "#b88868"]))
    # a two-arch bridge carries the east road over the river
    side = poly([(157, 239), (183, 246), (183, 254), (157, 247)])
    p.fill(side, ramp((XS - 157) / 26.0 * 0.6 + 0.25, STONE))
    for ax in (164, 175):
        p.fill(side & ellipse(ax, 251 + (ax - 170) * 0.27, 4, 5.5), "#2a1a3a")
    deck = poly([(155, 235), (185, 243), (185, 246), (155, 238)])
    p.fill(deck, "#f6d9a6")
    p.fill(deck & ~shift(deck, 0, 1), "#fff6d8")
    p.fill(deck & ~shift(deck, 0, -1), "#9a6f86")
    return path


def foreground(p):
    edge = [(0, 252), (14, 248), (30, 251), (52, 256), (74, 257), (94, 264), (108, 278), (116, 298), (122, 320)]
    rise = poly(edge + [(0, 320)])
    p.fill(rise, ramp((YS - 248) / 80 + (XS / 400), ["#2c3a2a", "#1e2a26", "#161c24", "#10121c"]))
    p.fill(rise & (noise(61, 14, 8, 3) > 0.58), "#2e2a44", 0.7)
    for cx, cy, rw, rh in ((84, 290, 12, 7), (22, 276, 9, 5), (58, 304, 7, 4), (100, 310, 8, 6)):
        rock = poly([(cx - rw, cy + rh), (cx - rw * 0.7, cy - rh * 0.4), (cx - rw * 0.1, cy - rh), (cx + rw * 0.7, cy - rh * 0.5), (cx + rw, cy + rh)]) & rise
        p.fill(rock, ramp((XS - cx + rw) / (rw * 2.2) + (YS - cy + rh) / (rh * 5), ["#6a5a78", "#40385a", "#242238"]))
        p.fill(rock & ~shift(rock, 1, 1), "#e8a868")
    rng = np.random.default_rng(6)
    for (x0, y0), (x1, y1) in zip(edge, edge[1:]):
        steps = int(max(abs(x1 - x0), abs(y1 - y0)))
        for i in range(steps):
            x, y = x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps
            p.fill(rect(x, y, x + 1.2, y + 1.6), "#ffc060")
            if rng.random() < 0.55:
                blade = stroke([(x, y + 1), (x + rng.uniform(-2, 3), y - rng.uniform(2, 6))], 1)
                p.fill(blade, "#e8b048" if rng.random() < 0.6 else "#56703a")


def king(p, x, y, k=1.3):
    """Seen from behind, cloak blown towards the castle, the banner pole in his left hand. Units are his own; k sizes him."""
    def P(pts):
        return poly([(x + a * k, y + b * k) for a, b in pts])
    def S(pts, w):
        return stroke([(x + a * k, y + b * k) for a, b in pts], max(1, int(round(w * k))))
    def E(a, b, rx, ry):
        return ellipse(x + a * k, y + b * k, rx * k, ry * k)
    def R(a0, b0, a1, b1):
        return rect(x + a0 * k, y + b0 * k, x + a1 * k, y + b1 * k)
    LX, LY = (XS - x) / k, (YS - y) / k
    length, top_y = 62, -107
    def wave(t):
        return top_y + math.sin(t * 6.4 + 0.4) * 5 * (0.25 + t) + t * 5
    top = [(-16 + i / 30 * length, wave(i / 30)) for i in range(31)]
    bot = [(-16 + i / 30 * length, wave(i / 30) + 27 - i / 30 * 5) for i in range(31)]
    tail = [(top[-1][0] - 12, (top[-1][1] + bot[-1][1]) / 2)]
    flag = P(top + tail + bot[::-1])
    t = np.clip((LX + 17) / length, 0, 1)
    fold = 0.55 + 0.38 * np.cos(t * 6.4 + 1.2)
    p.fill(flag, ramp(fold, ["#4a0c24", "#8a1830", "#c22c3c", "#f06450"]))
    inner = shrink(flag, 4)
    p.fill(flag & ~inner, ramp(fold, GOLD))
    ex, ey = 6, wave(22 / length) + 13
    emblem = P([(ex - 8, ey + 5), (ex - 9, ey - 5), (ex - 4.5, ey - 0.5), (ex, ey - 7), (ex + 4.5, ey - 0.5), (ex + 9, ey - 5), (ex + 8, ey + 5)])
    p.fill(emblem & inner, ramp(fold + 0.15, GOLD))
    p.fill(R(ex - 8, ey + 2, ex + 9, ey + 3.2) & emblem, "#8a1830")
    p.outline(flag, "#2a0a1c")
    p.fill(R(-18.5, top_y - 5, -16, 2), "#2a1a1c")
    p.fill(R(-18.5, top_y - 5, -17.5, 2), "#ffb860")
    knob = E(-17.2, top_y - 7, 2.6, 2.6)
    p.fill(knob, "#ffd95a")
    p.outline(knob, "#2a0a1c")

    cloak = P([(-11, -52), (11, -52), (17, -40), (26, -22), (36, -8), (28, 1), (10, 3), (-8, 2), (-14, -2), (-13, -28)])
    tone = 0.62 - (LX + 14) / 70 + 0.10 * np.sin(LX * 0.55 + LY * 0.12)
    p.fill(cloak, ramp(tone, ["#2a0616", "#560e24", "#8a1830", "#c22c3c"]))
    for fx0, fx1 in ((-6, -9), (1, 4), (8, 17), (13, 27)):
        crease = S([(fx0, -46), ((fx0 + fx1) / 2 - 1, -24), (fx1, 0)], 1.6) & cloak
        p.shade(crease, 0.5, "#1c040c")
        p.fill(shift(crease, -2, 0) & cloak & ~crease, "#e0484c", 0.3)
    hem = cloak & ~shift(cloak, 0, -4)
    p.fill(hem, ramp((LX + 14) / 50, GOLD[::-1]))
    p.fill(hem & shift(~cloak, 0, -1), "#8a5a10")
    p.fill(cloak & ~shift(cloak, 2, 0), "#ffb070")
    p.outline(cloak, "#16040c")
    arm = S([(-10, -46), (-15, -41), (-17, -37)], 5)
    p.fill(arm, "#6a1028")
    p.fill(arm & ~shift(arm, 1, 1), "#f08a60")
    p.outline(arm, "#16040c")
    hand = E(-17.2, -36, 2.8, 2.8)
    p.fill(hand, "#e8a878")
    p.outline(hand, "#16040c")
    collar = S([(-11, -51), (0, -49), (12, -51)], 7)
    p.fill(collar, ramp((LX + 12) / 26, ["#fff6e0", "#e8d0c0", "#a8889c"]))
    for dx, dy in ((-10, -52), (-5, -49.5), (0, -50.5), (5, -49.5), (10, -52)):
        p.fill(R(dx, dy, dx + 1.2, dy + 2.4), "#2a1a2c")
    p.outline(collar, "#16040c")
    hair = E(0, -59, 6.8, 7.6)
    p.fill(hair, ramp((LX + 7) / 16 + (LY + 66) / 60, ["#d8a060", "#a06a38", "#5a3620", "#2a1812"]))
    p.fill(hair & ~shift(hair, 2, 0), "#ffc080")
    p.outline(hair, "#16040c")
    gold = R(-7, -68.5, 7, -64)
    for cx in (-6, -2, 2, 6):
        gold = gold | P([(cx - 2.2, -68), (cx, -75), (cx + 2.2, -68)])
    p.fill(gold, ramp((LX + 7) / 15, GOLD[::-1]))
    p.fill(gold & ~shift(gold, 1, 0), "#fff0b0")
    for dx, c in ((-4.4, "#e0304a"), (-0.6, "#40a8e8"), (3.2, "#e0304a")):
        p.fill(R(dx, -67.4, dx + 1.6, -65.2), c)
    p.outline(gold, "#16040c")


def crown_emblem(size=20):
    im = Image.new("RGBA", (size + 8, size + 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    w = size + 2
    pts = [(4, size - 4), (2, 6), (w * 0.27 + 1, size * 0.5), (w * 0.5 + 2, 2), (w * 0.73 + 3, size * 0.5), (w + 2, 6), (w, size - 4)]
    d.polygon(pts, fill=rgba("#ffd95a"), outline=rgba("#2a1238"))
    d.polygon([(w * 0.5 + 2, 4), (w * 0.73 + 3, size * 0.5 + 1), (w + 1, 8), (w - 1, size - 5), (w * 0.5 + 2, size - 5)], fill=rgba("#d89a20"))
    d.rectangle((4, size - 5, w, size - 1), fill=rgba("#fff0b0"), outline=rgba("#2a1238"))
    for x, c in ((w * 0.27 + 1, "#e0304a"), (w * 0.5 + 2, "#40a8e8"), (w * 0.73 + 3, "#e0304a")):
        d.rectangle((x - 1, size - 4, x + 1, size - 2), fill=rgba(c))
    for x, y in ((2, 5), (w * 0.5 + 2, 2), (w + 2, 5)):
        d.ellipse((x - 2, y - 2, x + 2, y + 2), fill=rgba("#fff0b0"), outline=rgba("#2a1238"))
    return im


def crown_country():
    p = Paint()
    sky(p)
    mountains(p)
    hedges = fields(p)
    castle(p)
    river = water(p)
    path = road(p)
    windmill(p, 216, 232)
    rng = np.random.default_rng(23)
    spots = []
    while len(spots) < 95:
        x, y = rng.uniform(0, W), HORIZON + 8 + rng.uniform(0, 1) ** 0.9 * 120
        xi, yi = int(x), int(min(H - 1, y))
        if not hedges[yi, xi] or river[yi, xi] or path[yi, xi]:
            continue
        if (120 < x < 216 and y < 212) or (140 < x < 200 and 228 < y < 262) or (196 < x < 240 and 206 < y < 240):
            continue
        spots.append((y, x, rng.uniform(0.7, 1.15)))
    for y, x, kk in sorted(spots):
        tree(p, x, y, min(5.0, 0.9 + (y - HORIZON) / 26 * kk))
    for x, y, r in ((214, 206, 3), (220, 210, 3.5), (226, 205, 3), (232, 212, 4), (208, 212, 3), (200, 258, 5), (146, 270, 5), (134, 236, 4), (126, 240, 3.5)):
        tree(p, x, y, r)
    # a farm by the road, stooks in the wheat, a sail on the river
    house(p, 126, 290, 17, 9, 7)
    house(p, 146, 287, 10, 6, 5)
    for hx_, hy_ in ((160, 300), (168, 306), (154, 309), (176, 298)):
        stook = ellipse(hx_, hy_, 3, 3.5) & (YS < hy_ + 1)
        p.fill(stook, "#f0c850")
        p.fill(stook & (XS > hx_), "#b8842c")
        p.shade(ellipse(hx_ + 5, hy_ + 1, 5, 1.5), 0.3, "#2a2040")
    hull = poly([(205, 286), (219, 286), (216, 290), (207, 290)])
    p.fill(hull, "#3d2b52")
    sail = poly([(212, 268), (212, 285), (221, 285)])
    p.fill(sail, "#fff0c8")
    p.fill(poly([(211, 271), (211, 285), (205, 285)]), "#f0b890")
    p.fill(rect(206, 291, 220, 292), "#ffe8b8", 0.6)
    # low sun raking across everything
    p.light("#ffb060", np.clip(1 - np.hypot(XS - 27, YS - 150) / 190, 0, 1) ** 2 * 0.16)
    foreground(p)
    king(p, 60, 257)
    for bx, by in ((112, 112), (122, 106), (134, 114), (128, 122), (212, 98)):
        p.fill(stroke([(bx - 3, by - 1), (bx, by + 1), (bx + 3, by - 2)], 1), "#2a1a3a")
    vign = np.hypot((XS - W / 2) / (W / 2), (YS - H / 2) / (H / 2))
    p.shade(np.ones((H, W), bool), np.clip((vign - 0.9) * 1.2, 0, 0.5), "#160c2c")
    p.shade(YS < 84, np.clip(1 - YS / 84, 0, 1) * 0.35, "#160c2c")
    out = p.finish(112, 20).convert("RGBA")

    d = ImageDraw.Draw(out)
    put(out, crown_emblem(20), 120, 13)
    gold = ["#fff8d0", "#ffe070", "#f0b030", "#b06a14", "#e8a828", "#ffe890"]
    put(out, lettering("CROWN", "palab.ttf", 58, gold, "#2a1238", 2, depth=3, depth_color="#6a1028", ddx=0, ddy=1, spacing=3, max_w=214, edge="#ffffff", under="#8a4a10", bands=12), 120, 44)
    for x0, x1 in ((22, 58), (182, 218)):
        d.line([(x0, 73), (x1, 73)], fill=rgba("#2a1238"), width=3)
        d.line([(x0, 73), (x1, 73)], fill=rgba("#ffd95a"), width=1)
        xe = x0 if x0 < 120 else x1
        d.polygon([(xe - 3, 73), (xe, 70), (xe + 3, 73), (xe, 76)], fill=rgba("#ffd95a"), outline=rgba("#2a1238"))
    put(out, lettering("& COUNTRY", "palab.ttf", 19, ["#ffffff", "#fff0c8", "#ffd890"], "#2a1238", 2, depth=1, depth_color="#2a1238", ddx=0, spacing=2, max_w=124, edge="#ffffff"), 120, 73)
    seal(out)
    frame(out)
    return out.convert("RGB")
