import math
import sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
sys.path.insert(0, str(Path(__file__).resolve().parent))
import faces

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
ASSETS = ROOT / "holeshotgames" / "app" / "assets"
OUT = ROOT / "holeshot" / "hq" / "covers"
FONTS = Path("C:/Windows/Fonts")
W, H = 120, 160
INK = "#0e0f17"

BAYER = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0
YS, XS = np.mgrid[0:H, 0:W]
DITHER = BAYER[YS % 4, XS % 4]


def rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], float)


def ramp(t, stops, bands=7):
    """t in 0..1 per pixel -> banded, dithered colour through evenly spaced hex stops."""
    t = np.clip(t, 0, 1)
    yy, xx = np.mgrid[0:t.shape[0], 0:t.shape[1]]
    q = np.clip(np.floor(t * (bands - 1) + BAYER[yy % 4, xx % 4]) / (bands - 1), 0, 1)
    cols = [rgb(s) for s in stops]
    pos = q * (len(cols) - 1)
    i = np.minimum(pos.astype(int), len(cols) - 2)
    f = (pos - i)[..., None]
    a = np.array(cols)[i]
    b = np.array(cols)[i + 1]
    return (a + (b - a) * f).astype(np.uint8)


class Cover:
    def __init__(self):
        self.px = np.zeros((H, W, 3), np.uint8)

    def fill(self, t, stops, bands=7, mask=None):
        c = ramp(t, stops, bands)
        if mask is None:
            self.px = c
        else:
            self.px[mask] = c[mask]

    def tint(self, mask, color, alpha):
        """Dithered blend toward colour; alpha may be an array."""
        a = np.broadcast_to(np.asarray(alpha, float), (H, W))
        on = mask & (a > DITHER * 0.999)
        strong = np.clip(a, 0, 1)[..., None]
        mixed = self.px * (1 - strong * 0.6) + rgb(color) * strong * 0.6
        self.px[on] = mixed[on].astype(np.uint8)

    def glow(self, cx, cy, r, color, strength=1.0):
        d = np.hypot(XS - cx, YS - cy)
        self.tint(d < r, color, (1 - d / r) ** 1.6 * strength)

    def rays(self, cx, cy, n, color, alpha=0.5, spin=0.0, r0=0):
        ang = np.arctan2(YS - cy, XS - cx) + spin
        d = np.hypot(XS - cx, YS - cy)
        self.tint((np.floor(ang / (2 * math.pi) * n * 2) % 2 == 0) & (d > r0), color, alpha)

    def vignette(self, strength=0.7):
        d = np.hypot((XS - W / 2) / (W / 2), (YS - H / 2) / (H / 2))
        self.tint(d > 0.75, INK, (d - 0.75) * 1.6 * strength)

    def stars(self, n, seed, color="#fff7d6", y1=H):
        rng = np.random.default_rng(seed)
        for _ in range(n):
            x, y = int(rng.integers(0, W)), int(rng.integers(0, y1))
            self.px[y, x] = rgb(color)
            if rng.random() < 0.25:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    if 0 <= x + dx < W and 0 <= y + dy < H:
                        self.px[y + dy, x + dx] = (self.px[y + dy, x + dx] * 0.4 + rgb(color) * 0.6).astype(np.uint8)

    def poly(self, pts, color):
        im = Image.fromarray(self.px)
        ImageDraw.Draw(im).polygon(pts, fill=tuple(int(v) for v in rgb(color)))
        self.px = np.array(im)

    def rect(self, x0, y0, x1, y1, color):
        self.px[max(0, y0):max(0, y1), max(0, x0):max(0, x1)] = rgb(color)

    def paste(self, img, cx, cy, shadow=None, sdx=2, sdy=3):
        base = Image.fromarray(self.px).convert("RGBA")
        x, y = int(round(cx - img.width / 2)), int(round(cy - img.height / 2))
        if shadow:
            a = img.split()[3].point(lambda v: 150 if v > 0 else 0)
            sh = Image.new("RGBA", img.size, tuple(int(v) for v in rgb(shadow)) + (0,))
            sh.putalpha(a)
            base.alpha_composite(sh, (x + sdx, y + sdy)) if 0 <= x + sdx and 0 <= y + sdy else base.paste(sh, (x + sdx, y + sdy), sh)
        base.paste(img, (x, y), img)
        self.px = np.array(base.convert("RGB"))

    def image(self):
        return Image.fromarray(self.px)


SHEETS = {}


def sprite(name, box, scale=1, rot=0):
    if name not in SHEETS:
        SHEETS[name] = Image.open(ASSETS / (name + ".png")).convert("RGBA")
    x, y, w, h = box
    im = SHEETS[name].crop((x, y, x + w, y + h))
    if scale != 1:
        im = im.resize((int(w * scale), int(h * scale)), Image.NEAREST)
    if rot:
        im = im.rotate(rot, Image.NEAREST, expand=True)
    return im


def card(rank, suit, scale=1, rot=0):
    """rank 0..12 = A..K, suit 0..3 = hearts, diamonds, clubs, spades."""
    return sprite("cards", (rank * 38, suit * 52, 38, 52), scale, rot)


def outlined(img, color=INK, width=1):
    a = img.split()[3].point(lambda v: 255 if v > 0 else 0)
    big = a.filter(ImageFilter.MaxFilter(2 * width + 1))
    out = Image.new("RGBA", img.size, tuple(int(v) for v in rgb(color)) + (0,))
    out.putalpha(big)
    out.paste(img, (0, 0), img)
    return out


def pad(img, n):
    out = Image.new("RGBA", (img.width + n * 2, img.height + n * 2), (0, 0, 0, 0))
    out.paste(img, (n, n))
    return out


def logo(text, font, size, fill, outline=INK, ow=2, shadow=INK, sdy=2, arc=0, tilt=0, max_w=112, edge=None, spacing=0):
    """Hard-edged lettering: banded vertical fill, thick outline, drop shadow, optional arc and tilt."""
    f = ImageFont.truetype(str(FONTS / font), size)
    def width(fn):
        return fn.getlength(text) + spacing * (len(text) - 1)
    while width(f) > max_w - ow * 2:
        size -= 1
        f = ImageFont.truetype(str(FONTS / font), size)
    asc, desc = f.getmetrics()
    tw, th = int(width(f)) + 4, asc + desc
    m = Image.new("L", (tw, th), 0)
    d = ImageDraw.Draw(m)
    x = 2
    for ch in text:
        d.text((x, 0), ch, font=f, fill=255)
        x += f.getlength(ch) + spacing
    mask = np.array(m) > 110
    rows = np.where(mask.any(1))[0]
    mask = mask[rows[0]:rows[-1] + 1]
    th = mask.shape[0]
    extra = abs(arc)
    canvas = np.zeros((th + extra, tw), bool)
    for cx in range(tw):
        u = (cx - tw / 2) / (tw / 2)
        dy = int(round(arc * u * u)) if arc >= 0 else int(round(extra + arc * u * u))
        canvas[dy:dy + th, cx] = mask[:, cx]
    mask = canvas
    hh = mask.shape[0]
    margin = ow + sdy + 3
    full = np.zeros((hh + margin * 2, tw + margin * 2), bool)
    full[margin:margin + hh, margin:margin + tw] = mask
    mimg = Image.fromarray((full * 255).astype(np.uint8))
    ring = np.array(mimg.filter(ImageFilter.MaxFilter(2 * ow + 1))) > 0
    out = np.zeros(full.shape + (4,), np.uint8)
    sh = np.roll(ring, sdy, 0)
    out[sh] = list(rgb(shadow).astype(int)) + [170]
    out[ring] = list(rgb(outline).astype(int)) + [255]
    yy = np.mgrid[0:full.shape[0], 0:full.shape[1]][0]
    t = (yy - margin) / max(1, hh - 1)
    cols = ramp(t, fill, bands=len(fill) + 1)
    out[full, :3] = cols[full]
    out[full, 3] = 255
    if edge:
        top = full & ~np.roll(full, 1, 0)
        out[top, :3] = rgb(edge)
    img = Image.fromarray(out, "RGBA")
    if tilt:
        img = img.rotate(tilt, Image.NEAREST, expand=True)
    return img


def slab(w, h, color, skew=0, outline=INK):
    im = Image.new("RGBA", (w + abs(skew) + 4, h + 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    s = max(0, skew)
    pts = [(2 + s, 2), (2 + s + w, 2), (2 + w + max(0, -skew), 2 + h), (2 + max(0, -skew), 2 + h)]
    d.polygon(pts, fill=tuple(int(v) for v in rgb(color)) + (255,), outline=tuple(int(v) for v in rgb(outline)) + (255,))
    return im


def orchard():
    c = Cover()
    c.fill(YS / H, ["#2f8fd8", "#59b9ee", "#a8e2f7", "#e9f9d8"], 8)
    c.rays(60, 96, 12, "#fff6b0", 0.45, spin=0.13)
    c.glow(60, 96, 60, "#fff6b0", 0.9)
    hill = ((XS - 60) / 95.0) ** 2 + ((YS - 196) / 62.0) ** 2 < 1
    c.fill((YS - 134) / 30.0, ["#7bd14a", "#3fa53c", "#1f7a3a"], 5, hill)
    hill2 = ((XS - 10) / 60.0) ** 2 + ((YS - 186) / 44.0) ** 2 < 1
    c.fill((YS - 142) / 22.0, ["#57b93f", "#2b8a3a", "#17602f"], 4, hill2)
    F = [(0, 19), (19, 43), (62, 33), (95, 37), (132, 45), (177, 65), (242, 61), (303, 75), (378, 71), (449, 87), (536, 109)]
    def fruit(i, frame):
        y, s = F[i]
        return sprite("fruit", (frame * s, y, s, s))
    for x, y0, y1 in ((22, 52, 78), (97, 40, 62), (40, 60, 74), (80, 62, 80)):
        for y in range(y0, y1, 2):
            c.px[y, x] = rgb("#ffffff")
    c.paste(fruit(7, 2), 62, 122, "#17602f", 3, 5)
    c.paste(fruit(4, 5), 20, 104, "#17602f")
    c.paste(fruit(5, 11), 104, 112, "#17602f")
    c.paste(fruit(3, 9), 97, 78, "#1b5fa0", 2, 4)
    c.paste(fruit(2, 3), 22, 84 - 6, "#1b5fa0", 2, 4)
    c.paste(fruit(1, 7), 40, 146, "#17602f")
    c.paste(fruit(0, 0), 84, 148, "#17602f")
    c.paste(fruit(0, 6), 60, 74, "#1b5fa0", 1, 3)
    c.paste(logo("ORCHARD", "COOPBL.TTF", 24, ["#fff3a0", "#ffd23f", "#ff9a1f"], "#1d4a2a", 2, "#12301c", 2, arc=-5, edge="#ffffff"), 60, 20)
    c.paste(logo("DROP", "COOPBL.TTF", 34, ["#ff8a5c", "#f0452f", "#b81f2c"], "#1d4a2a", 2, "#12301c", 3, tilt=-5, edge="#ffd0b0"), 60, 48)
    return c


def conquest():
    c = Cover()
    c.fill(YS / H, ["#102a43", "#16506b", "#1f7a8c"], 6)
    n = np.sin(XS * 0.11 + 1.3) * np.cos(YS * 0.09 + 0.4) + np.sin((XS + YS) * 0.07) * 0.8 + np.sin(XS * 0.31 - YS * 0.23) * 0.35
    land = n > 0.25
    c.fill((n - 0.25) / 1.2, ["#8a8f4a", "#b9a45a", "#d9c27a"], 4, land)
    shore = land & ~(np.roll(land, 1, 0) & np.roll(land, -1, 0) & np.roll(land, 1, 1) & np.roll(land, -1, 1))
    c.px[shore] = rgb("#3a3a22")
    border = land & (np.abs(np.sin(XS * 0.19 + YS * 0.07) * np.cos(YS * 0.17 - XS * 0.05)) < 0.035)
    c.px[border] = rgb("#6b5a2e")
    c.rays(60, 110, 10, "#d93a2b", 0.35, spin=0.3, r0=20)
    c.glow(60, 112, 66, "#ffcf5c", 0.85)
    c.vignette(0.9)
    for x, flip, col in ((6, 1, "#d93a2b"), (112, -1, "#d93a2b")):
        c.rect(x, 50, x + 2, 150, "#2a1a12")
        c.poly([(x + (2 if flip > 0 else 0), 50), (x + 2 * flip + 16 * flip, 55), (x + (2 if flip > 0 else 0), 62)], col)
    c.paste(faces.fox(48), 22, 90, INK)
    c.paste(faces.owl(48), 98, 90, INK)
    c.paste(faces.bear(50), 60, 72, INK)
    c.paste(faces.general(74), 60, 121, INK, 3, 4)
    c.paste(slab(108, 26, "#8f1d1d", 8, "#2a0d0d"), 60, 28)
    c.paste(logo("CONQUEST", "STENCIL.TTF", 23, ["#fff0b0", "#f2c14e", "#b9801f"], "#2a1608", 2, "#150a04", 2, edge="#fffbe0", max_w=108), 60, 28)
    for x in (10, 22, 98, 110):
        c.paste(star(4, "#f2c14e"), x, 48)
    return c


def star(r, color):
    n = r * 2 + 3
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    pts = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        d = r if i % 2 == 0 else r * 0.45
        pts.append((n / 2 + math.cos(a) * d, n / 2 + math.sin(a) * d))
    ImageDraw.Draw(im).polygon(pts, fill=tuple(int(v) for v in rgb(color)) + (255,))
    return outlined(im)


def patience():
    c = Cover()
    d = np.hypot(XS - 60, YS - 96) / 105.0
    c.fill(d, ["#2fa866", "#1f7a4d", "#12553a", "#0a3324"], 8)
    weave = ((XS + YS) % 4 == 0) & ((XS - YS) % 8 < 2)
    c.tint(weave, "#0a3324", 0.5)
    c.glow(60, 100, 56, "#c9f2a8", 0.6)
    for x0, y0, sx, sy in ((6, 6, 1, 1), (113, 6, -1, 1), (6, 153, 1, -1), (113, 153, -1, -1)):
        for i in range(14):
            c.px[y0, x0 + i * sx] = rgb("#e3b94f")
            c.px[y0 + i * sy, x0] = rgb("#e3b94f")
        for i in range(5):
            c.px[y0 + (3 + i) * sy, x0 + (8 - i) * sx] = rgb("#e3b94f")
            c.px[y0 + (8 - i) * sy, x0 + (3 + i) * sx] = rgb("#e3b94f")
    fan = [(12, 3, 30, 30, 96), (11, 0, 12, 46, 88), (10, 1, -8, 66, 88), (0, 3, -26, 86, 98)]
    for rank, suit, rot, x, y in fan:
        c.paste(card(rank, suit, 1, rot), x, y + 10, "#06241a", 2, 3)
    c.paste(sprite("cards", (0, 208, 38, 52), 1, 8), 22, 140, "#06241a")
    c.paste(sprite("cards", (0, 208, 38, 52), 1, -6), 100, 142, "#06241a")
    c.paste(card(0, 0, 1, 2), 61, 138, "#06241a", 2, 3)
    c.paste(logo("Patience", "HARLOWSI.TTF", 34, ["#fffbe6", "#ffe08a", "#e3a531"], "#0a2a1d", 2, "#051a12", 3, tilt=6, edge="#ffffff"), 60, 30)
    for x, y in ((14, 50), (104, 14), (96, 54), (20, 16)):
        c.px[y, x] = rgb("#ffffff")
        for k in (1, 2):
            for dx, dy in ((k, 0), (-k, 0), (0, k), (0, -k)):
                c.px[y + dy, x + dx] = rgb("#ffe08a")
    return c


def tile(n, size, color, text_color, font="BAUHS93.TTF"):
    im = Image.new("RGBA", (size + 4, size + 6), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    base = tuple(int(v * 0.62) for v in rgb(color)) + (255,)
    d.rounded_rectangle((1, 4, size + 1, size + 4), 4, fill=base)
    d.rounded_rectangle((1, 1, size + 1, size + 1), 4, fill=tuple(int(v) for v in rgb(color)) + (255,))
    d.line((5, 3, size - 4, 3), fill=(255, 255, 255, 255))
    s = str(n)
    f = ImageFont.truetype(str(FONTS / font), int(size * (0.72 if len(s) < 3 else 0.5)))
    m = Image.new("L", im.size, 0)
    bb = f.getbbox(s)
    ImageDraw.Draw(m).text(((size + 2 - (bb[2] - bb[0])) / 2 - bb[0] + 1, (size + 2 - (bb[3] - bb[1])) / 2 - bb[1] + 1), s, font=f, fill=255)
    m = m.point(lambda v: 255 if v > 110 else 0)
    im.paste(Image.new("RGBA", im.size, tuple(int(v) for v in rgb(text_color)) + (255,)), (0, 0), m)
    return outlined(pad(im, 1))


def doubles():
    c = Cover()
    c.fill((XS * 0.5 + YS) / (H + W * 0.5), ["#2b1055", "#5b2a86", "#c0398f", "#ff7a59", "#ffc15e"], 9)
    grid = ((XS - YS // 3) % 14 == 0) | ((YS + XS // 4) % 14 == 0)
    c.tint(grid, "#ffffff", 0.22)
    c.rays(18, 150, 9, "#ffe9a8", 0.3, spin=0.2)
    steps = [(2, 24, "#fff3d6", "#5b2a86", 18, 142), (4, 28, "#ffd08a", "#5b2a86", 42, 120), (8, 34, "#ff9a5c", "#ffffff", 66, 96), (16, 42, "#f0523f", "#ffffff", 92, 68)]
    for i in range(len(steps) - 1):
        x0, y0, x1, y1 = steps[i][4], steps[i][5], steps[i + 1][4], steps[i + 1][5]
        for k in range(1, 6):
            t = k / 6
            x, y = int(x0 + (x1 - x0) * t), int(y0 + (y1 - y0) * t)
            c.rect(x - 1, y - 1, x + 2, y + 2, "#ffffff")
    for n, size, col, tc, x, y in steps:
        ghost = tile(n, size, col, tc)
        ga = ghost.split()[3].point(lambda v: 70 if v > 0 else 0)
        g2 = ghost.copy()
        g2.putalpha(ga)
        c.paste(g2, x - 7, y + 7)
        c.paste(tile(n, size, col, tc).rotate(8, Image.NEAREST, expand=True), x, y, "#2b1055", 2, 3)
    c.paste(tile(32, 34, "#ffd23f", "#5b2a86").rotate(-10, Image.NEAREST, expand=True), 24, 78, "#2b1055", 2, 3)
    c.paste(logo("DOUBLES", "BAUHS93.TTF", 30, ["#ffffff", "#e8fbff", "#9be7ff"], "#2b1055", 2, "#12c2e9", 3, tilt=4, edge="#ffffff"), 60, 26)
    return c


def crates():
    c = Cover()
    c.fill(YS / H, ["#1b2a49", "#3b4d7a", "#c85a54", "#ff9b54", "#ffd98a"], 9)
    c.glow(86, 96, 44, "#fff1b8", 1.0)
    sun = np.hypot(XS - 86, YS - 100) < 17
    c.fill((YS - 84) / 34.0, ["#fff7c2", "#ffd23f", "#ff9b54"], 4, sun)
    sea = YS > 112
    c.fill((YS - 112) / 48.0, ["#2a6f97", "#1b4965", "#12304a"], 5, sea)
    c.tint(sea & ((YS % 5 == 0) & ((XS + YS * 3) % 11 < 6)), "#ffd98a", 0.6)
    dk = "#141a2b"
    c.rect(6, 56, 10, 124, dk)
    c.poly([(6, 60), (108, 52), (108, 55), (10, 66)], dk)
    c.rect(100, 54, 101, 70, dk)
    c.rect(2, 118, 16, 126, dk)
    c.rect(0, 136, W, H, "#3a2a22")
    for x in range(0, W, 15):
        c.rect(x, 136, x + 1, H, "#22160f")
    c.rect(0, 136, W, 138, "#6b4a35")
    def crate(i, scale=2, rot=0):
        return sprite("crates", (i * 22, 0, 22, 22), scale, rot)
    for i, x in enumerate((16, 60, 104)):
        c.paste(crate((0, 3, 1)[i]), x, 128, "#12131c", 2, 2)
    c.paste(crate(2), 38, 92, "#12131c", 2, 2)
    c.paste(crate(5), 82, 92, "#12131c", 2, 2)
    c.paste(crate(7, 1, 12), 100, 78, "#12131c", 2, 3)
    c.paste(slab(70, 18, "#f4e3b8", -6, "#3a2a22"), 44, 15)
    c.paste(logo("CRATE", "ROCKEB.TTF", 18, ["#c0392b", "#8f1d1d"], "#f4e3b8", 1, "#3a2a22", 1, max_w=66), 44, 15)
    c.paste(logo("PACKER", "ROCKEB.TTF", 27, ["#fff3c4", "#ffd23f", "#f08c2e"], "#2a1a12", 2, "#12131c", 3, tilt=-4, edge="#ffffff", max_w=116), 60, 40)
    return c


def lasthand():
    c = Cover()
    d = np.hypot(XS - 60, YS - 92) / 110.0
    c.fill(d, ["#5a1e3a", "#3a1430", "#1f0c22", "#0c0612"], 8)
    c.rays(60, 86, 14, "#ff7a2f", 0.28, spin=0.11, r0=30)
    c.glow(60, 92, 60, "#ff9a3c", 0.9)
    house = sprite("lasthand", (0, 16, 64, 56), 2)
    c.paste(house, 60, 104, "#08040c", 0, 4)
    table = YS > 142
    c.fill((YS - 142) / 18.0, ["#2f7a4f", "#1b5136", "#0e2f20"], 4, table)
    c.rect(0, 140, W, 142, "#6b3f24")
    for x in (12, 108):
        c.glow(x, 110, 26, "#ffb347", 1.0)
        c.paste(sprite("lasthand", (64, 16, 9, 16), 2), x, 128, "#08040c")
        c.paste(sprite("lasthand", (82, 16, 7, 9), 2), x, 104)
    c.paste(card(0, 3, 1, 14), 44, 142, "#08040c", 2, 3)
    c.paste(card(12, 0, 1, -10), 76, 144, "#08040c", 2, 3)
    c.vignette(0.9)
    c.paste(logo("Last Hand", "OLDENGL.TTF", 30, ["#fff6d8", "#ffcf6b", "#f0782a"], "#1a0810", 2, "#b81f2c", 3, arc=4, edge="#ffffff"), 60, 26)
    return c


def big_card():
    w, h = 70, 98
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((0, 0, w - 1, h - 1), 6, fill=(26, 16, 48, 255))
    d.rounded_rectangle((1, 1, w - 2, h - 2), 5, fill=(250, 244, 226, 255))
    d.rounded_rectangle((3, 3, w - 4, h - 4), 4, outline=(226, 214, 186, 255))
    red, dark = (214, 40, 57, 255), (150, 22, 40, 255)
    def pip(cx, cy, rx=7, ry=9):
        d.polygon([(cx, cy - ry), (cx + rx, cy), (cx, cy + ry), (cx - rx, cy)], fill=red)
        d.polygon([(cx, cy + ry), (cx + rx, cy), (cx, cy)], fill=dark)
        d.line([(cx - 2, cy - 4), (cx - 4, cy - 1)], fill=(255, 190, 190, 255))  # big_card only
    for cx in (24, 46):
        for cy in (22, 49, 76):
            pip(cx, cy)
    pip(35, 35)
    f = ImageFont.truetype(str(FONTS / "georgiab.ttf"), 15)
    corner = Image.new("L", (12, 26), 0)
    cd = ImageDraw.Draw(corner)
    cd.text((1, -2), "7", font=f, fill=255)
    cd.polygon([(6, 15), (10, 20), (6, 25), (2, 20)], fill=255)
    corner = corner.point(lambda v: 255 if v > 110 else 0)
    ink = Image.new("RGBA", corner.size, red)
    im.paste(ink, (4, 5), corner)
    im.paste(ink.rotate(180), (w - 16, h - 31), corner.rotate(180))
    return im


def heist():
    c = Cover()
    c.fill(YS / H, ["#070b1f", "#101a3f", "#1f2f6b", "#3a3f8f"], 8)
    c.stars(46, 7, y1=90)
    moon = np.hypot(XS - 92, YS - 62) < 20
    c.glow(92, 62, 40, "#cfe3ff", 0.8)
    c.fill((XS - 72 + YS - 42) / 60.0, ["#fbffe6", "#dfe8c8", "#a9b8a8"], 4, moon)
    for cx, cy, r in ((86, 56, 3), (98, 68, 4), (90, 72, 2)):
        c.tint(np.hypot(XS - cx, YS - cy) < r, "#7f8f8a", 0.9)
    for bx, sweep in ((10, 0.5), (112, -0.42)):
        beam = (np.abs((XS - bx) - (140 - YS) * sweep) < (140 - YS) * 0.11 + 1) & (YS < 140)
        c.tint(beam, "#ffe98a", 0.42)
    rng = np.random.default_rng(3)
    x = 0
    while x < W:
        w = int(rng.integers(10, 20))
        h = int(rng.integers(22, 58))
        c.rect(x, H - h, x + w, H, "#060814")
        for wy in range(H - h + 4, H - 4, 6):
            for wx in range(x + 2, x + w - 2, 4):
                if rng.random() < 0.4:
                    c.rect(wx, wy, wx + 2, wy + 3, "#ffd23f" if rng.random() < 0.8 else "#ff7a59")
        x += w + 1
    c.paste(outlined(big_card().rotate(9, Image.NEAREST, expand=True), "#ffd23f", 1), 58, 106, "#03040c", 4, 5)
    def arrow(up, color):
        im = Image.new("RGBA", (22, 26), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        pts = [(11, 1), (21, 13), (15, 13), (15, 25), (7, 25), (7, 13), (1, 13)]
        if not up:
            pts = [(px, 26 - py) for px, py in pts]
        d.polygon(pts, fill=tuple(int(v) for v in rgb(color)) + (255,))
        return outlined(pad(im, 2), INK, 2)
    c.paste(arrow(True, "#3ddc84"), 16, 86, "#03040c")
    c.paste(arrow(False, "#ff4d4d"), 104, 124, "#03040c")
    for cx, cy in ((22, 138), (34, 148), (92, 150), (12, 152), (104, 96)):
        coin = np.hypot(XS - cx, YS - cy) < 5
        c.px[np.hypot(XS - cx, YS - cy) < 6] = rgb(INK)
        c.fill((XS - cx + YS - cy + 8) / 16.0, ["#fff3a0", "#ffd23f", "#c98a12"], 4, coin)
    c.paste(logo("HI-LO", "BROADW.TTF", 34, ["#fff8c8", "#ffd23f", "#e08a12"], "#1a1030", 2, "#03040c", 3, edge="#ffffff"), 60, 22)
    c.paste(slab(70, 18, "#d7263d", 6, "#1a1030"), 60, 48)
    c.paste(logo("HEIST", "BROADW.TTF", 18, ["#ffffff", "#ffe3e3"], "#1a1030", 1, "#1a1030", 1, max_w=66, spacing=2), 60, 48)
    return c


def showdown():
    c = Cover()
    c.fill(YS / H, ["#ffd166", "#ff9a3c", "#e4572e", "#8f2d2d", "#3d1220"], 9)
    c.rays(60, 108, 16, "#fff1b8", 0.5, spin=0.1, r0=10)
    c.glow(60, 108, 54, "#fff1b8", 1.0)
    for x in range(0, W, 2):
        hgt = int(8 + 5 * math.sin(x * 0.21) + 3 * math.sin(x * 0.53 + 1))
        c.rect(x, 152 - hgt, x + 2, H, "#2a0d18")
    for x, h in ((10, 40), (108, 34)):
        c.rect(x, 150 - h, x + 4, 152, "#2a0d18")
        c.rect(x - 5, 150 - h + 10, x - 2, 150 - h + 22, "#2a0d18")
        c.rect(x - 5, 150 - h + 20, x, 150 - h + 23, "#2a0d18")
        c.rect(x + 6, 150 - h + 6, x + 9, 150 - h + 18, "#2a0d18")
        c.rect(x + 4, 150 - h + 16, x + 9, 150 - h + 19, "#2a0d18")
    c.paste(sprite("cards", (38, 208, 38, 52), 1, 20), 22, 112, "#2a0d18", 2, 3)
    c.paste(card(0, 3, 1, -18), 98, 112, "#2a0d18", 2, 3)
    c.paste(card(12, 1, 1, -32), 106, 126, "#2a0d18", 2, 3)
    c.paste(sprite("cards", (0, 208, 38, 52), 1, 34), 14, 128, "#2a0d18", 2, 3)
    c.paste(faces.fox(88, hat="gambler"), 60, 112, "#2a0d18", 3, 4)
    c.vignette(0.6)
    c.paste(logo("SHOWDOWN", "PLAYBILL.TTF", 50, ["#fff8e1", "#ffe9b0", "#ffc857"], "#3d1220", 2, "#b81f2c", 3, arc=-6, edge="#ffffff", spacing=1), 60, 34)
    for x in (12, 108):
        c.paste(star(5, "#fff1b8"), x, 62)
    return c


def col(c, a=255):
    return tuple(int(v) for v in rgb(c)) + (a,)


ICON_K = 1.0


class Scaled:
    """ImageDraw wrapper that multiplies coordinates, so icons are drawn at their final size."""

    def __init__(self, d, k):
        self.d, self.k = d, k

    def _s(self, v):
        if isinstance(v, (int, float)):
            return v * self.k
        return [self._s(p) for p in v] if isinstance(v[0], (list, tuple)) else tuple(p * self.k for p in v)

    def polygon(self, pts, **kw):
        self.d.polygon([tuple(p) for p in self._s(pts)], **kw)

    def rectangle(self, box, **kw):
        self.d.rectangle(self._s(box), **kw)

    def ellipse(self, box, **kw):
        self.d.ellipse(self._s(box), **kw)

    def pieslice(self, box, a, b, **kw):
        self.d.pieslice(self._s(box), a, b, **kw)

    def arc(self, box, a, b, **kw):
        self.d.arc(self._s(box), a, b, **kw)

    def rounded_rectangle(self, box, r, **kw):
        self.d.rounded_rectangle(self._s(box), r * self.k, **kw)


def icon(fn, size=64):
    n = int(math.ceil(size * ICON_K))
    im = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    fn(Scaled(ImageDraw.Draw(im), ICON_K))
    return outlined(pad(im, 2), INK, 1)


def at(k, builder, *args):
    global ICON_K
    ICON_K = k
    im = builder(*args)
    ICON_K = 1.0
    return im


def crown(main="#ffd23f", shade="#c98a12"):
    def f(d):
        d.polygon([(8, 48), (8, 20), (20, 34), (32, 10), (44, 34), (56, 20), (56, 48)], fill=col(main))
        d.polygon([(32, 10), (44, 34), (56, 20), (56, 48), (32, 48)], fill=col(shade))
        d.rectangle((8, 46, 56, 55), fill=col(main))
        d.rectangle((8, 52, 56, 55), fill=col(shade))
        for x, c in ((18, "#e43b44"), (32, "#41a6f6"), (46, "#e43b44")):
            d.ellipse((x - 3, 47, x + 3, 53), fill=col(c))
        for x, y in ((8, 20), (32, 10), (56, 20)):
            d.ellipse((x - 4, y - 4, x + 4, y + 4), fill=col("#fff3a0"))
    return icon(f)


def sword(rot=0):
    def f(d):
        d.polygon([(32, 0), (36, 8), (36, 42), (28, 42), (28, 8)], fill=col("#e8eef2"))
        d.polygon([(32, 0), (36, 8), (36, 42), (32, 42)], fill=col("#9fb0bd"))
        d.rectangle((18, 42, 46, 46), fill=col("#ffd23f"))
        d.rectangle((29, 46, 35, 57), fill=col("#6b3f24"))
        d.ellipse((27, 55, 37, 63), fill=col("#ffd23f"))
    im = icon(f)
    return im.rotate(rot, Image.NEAREST, expand=True) if rot else im


def pawn(main="#f4efe0", shade="#b9b09a"):
    def f(d):
        d.polygon([(25, 24), (39, 24), (46, 52), (18, 52)], fill=col(main))
        d.polygon([(32, 24), (39, 24), (46, 52), (32, 52)], fill=col(shade))
        d.ellipse((20, 4, 44, 28), fill=col(main))
        d.pieslice((20, 4, 44, 28), -70, 90, fill=col(shade))
        d.ellipse((25, 8, 31, 14), fill=col("#ffffff"))
        d.rectangle((20, 24, 44, 28), fill=col(shade))
        d.rounded_rectangle((12, 50, 52, 60), 3, fill=col(main))
        d.rectangle((12, 56, 52, 60), fill=col(shade))
    return icon(f)


def big_star(r, main="#ffd23f", shade="#c98a12"):
    n = r * 2 + 6
    def f(d):
        pts = []
        for i in range(10):
            a = -math.pi / 2 + i * math.pi / 5
            k = r if i % 2 == 0 else r * 0.42
            pts.append((n / 2 + math.cos(a) * k, n / 2 + math.sin(a) * k))
        d.polygon(pts, fill=col(main))
        for i in range(0, 10, 2):
            d.polygon([pts[i], pts[(i + 1) % 10], (n / 2, n / 2)], fill=col(shade))
    return icon(f, n)


def castle(main="#b9b6c9", shade="#7d7a94"):
    def f(d):
        d.rectangle((14, 28, 50, 60), fill=col(main))
        d.rectangle((32, 28, 50, 60), fill=col(shade))
        for x in (6, 44):
            d.rectangle((x, 14, x + 14, 60), fill=col(main))
            d.rectangle((x + 8, 14, x + 14, 60), fill=col(shade))
            for k in range(3):
                d.rectangle((x + k * 5, 8, x + k * 5 + 3, 14), fill=col(main))
            d.rectangle((x + 5, 22, x + 8, 30), fill=col(INK))
        for k in range(5):
            d.rectangle((16 + k * 7, 22, 20 + k * 7, 28), fill=col(main))
        d.pieslice((24, 40, 40, 62), 180, 360, fill=col(INK))
        d.rectangle((24, 50, 40, 60), fill=col(INK))
    return icon(f)


def globe(sea="#3b8fd6", land="#5fc26b"):
    def f(d):
        d.ellipse((4, 4, 60, 60), fill=col(sea))
        d.pieslice((4, 4, 60, 60), -60, 80, fill=col("#2a6aa8"))
        for poly_pts in ([(14, 16), (26, 10), (34, 18), (28, 30), (18, 32), (12, 24)], [(36, 30), (48, 26), (54, 36), (46, 48), (38, 44)], [(18, 40), (28, 38), (30, 50), (22, 54)]):
            d.polygon(poly_pts, fill=col(land))
        d.arc((4, 4, 60, 60), 0, 360, fill=col("#bfe3ff"))
        d.ellipse((14, 10, 22, 18), fill=col("#ffffff", 120))
    return icon(f)


def train():
    def f(d):
        d.rectangle((6, 26, 52, 46), fill=col("#d7263d"))
        d.rectangle((6, 38, 52, 46), fill=col("#8f1d1d"))
        d.rectangle((38, 12, 56, 46), fill=col("#b81f2c"))
        d.rectangle((42, 17, 52, 27), fill=col("#bfe3ff"))
        d.rectangle((12, 12, 20, 26), fill=col("#2a2f45"))
        d.rectangle((10, 9, 22, 13), fill=col("#14162a"))
        d.ellipse((26, 20, 36, 28), fill=col("#ffd23f"))
        d.polygon([(6, 46), (0, 54), (10, 54)], fill=col("#2a2f45"))
        d.rectangle((4, 30, 8, 36), fill=col("#fff3a0"))
        for x in (14, 30, 46):
            d.ellipse((x - 7, 42, x + 7, 56), fill=col("#14162a"))
            d.ellipse((x - 3, 46, x + 3, 52), fill=col("#9fb0bd"))
    return icon(f)


def hexes(c, color, alpha=0.5, r=11, y0=0, y1=H):
    im = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(im)
    dx, dy = r * 1.5, r * math.sqrt(3) / 2
    for i in range(-1, int(W / dx) + 2):
        for j in range(-1, int(H / dy / 2) + 2):
            cx, cy = i * dx, j * dy * 2 + (dy if i % 2 else 0)
            pts = [(cx + r * math.cos(k * math.pi / 3), cy + r * math.sin(k * math.pi / 3)) for k in range(6)]
            d.polygon(pts, outline=255)
    m = (np.array(im) > 0) & (YS >= y0) & (YS < y1)
    c.tint(m, color, alpha)


def checker(c, y0, light, dark, cell=15):
    for y in range(y0, H):
        k = (y - y0) / (H - y0)
        scale = 0.45 + 0.55 * k
        row = int(((y - y0) / (H - y0)) ** 0.6 * 6)
        for x in range(W):
            u = int(math.floor((x - W / 2) / (cell * scale)))
            c.px[y, x] = rgb(light if (u + row) % 2 == 0 else dark)
    c.tint(YS >= y0, INK, np.clip(1 - (YS - y0) / 30.0, 0, 1) * 0.8)


def titles(c, lines):
    for text, font, size, fill, y, kw in lines:
        c.paste(logo(text, font, size, fill, **kw), 60, y)


def unciv():
    c = Cover()
    c.fill(np.hypot(XS - 60, YS - 100) / 110.0, ["#2fb7a0", "#167a86", "#0f3f66", "#0a1f3d"], 8)
    hexes(c, "#bff7ea", 0.35)
    c.glow(60, 104, 54, "#fff6b0", 0.8)
    c.paste(at(2.1, globe), 60, 116, "#06142a", 3, 4)
    c.paste(crown(), 60, 62, "#06142a")
    c.vignette(0.7)
    titles(c, [("UNCIV", "CASTELAR.TTF", 30, ["#fff8c8", "#ffd23f", "#d98a12"], 22, dict(outline="#0a1f3d", shadow="#06142a", sdy=3, edge="#ffffff"))])
    return c


def freeciv():
    c = Cover()
    c.fill(YS / H, ["#1a1446", "#3a2a86", "#8a4fb0", "#f08a5c", "#ffd98a"], 9)
    c.rays(60, 120, 14, "#fff1b8", 0.35, spin=0.2)
    c.glow(60, 120, 60, "#fff1b8", 0.9)
    for x in range(W):
        hgt = int(20 + 9 * math.sin(x * 0.07 + 1) + 5 * math.sin(x * 0.19))
        c.rect(x, H - hgt, x + 1, H, "#231a4a")
    c.paste(at(2.05, castle), 60, 110, "#120c2c", 3, 4)
    for x in (30, 90):
        c.rect(x, 44, x + 1, 62, "#231a4a")
        c.poly([(x + 1, 44), (x + 13, 48), (x + 1, 53)], "#e43b44")
    titles(c, [("FREECIV", "FELIXTI.TTF", 26, ["#ffffff", "#fff3c4", "#ffd23f"], 22, dict(outline="#1a1446", shadow="#0c0828", sdy=3, edge="#ffffff"))])
    return c


def sevenkingdoms():
    c = Cover()
    c.fill(np.hypot(XS - 60, YS - 96) / 110.0, ["#c0392b", "#8f1d1d", "#4a0f18", "#1f060c"], 8)
    c.rays(60, 100, 14, "#ffcf5c", 0.3, spin=0.11, r0=24)
    c.glow(60, 100, 50, "#ffcf5c", 0.9)
    for i in range(7):
        a = math.pi + (i + 0.5) / 7 * math.pi
        small = at(0.53, crown)
        c.paste(small, 60 + math.cos(a) * 46, 126 + math.sin(a) * 50 + (10 if i in (0, 6) else 0), "#1f060c")
    c.paste(sword(40), 44, 128, "#1f060c")
    c.paste(sword(-40), 76, 128, "#1f060c")
    c.vignette(0.8)
    titles(c, [
        ("SEVEN", "ENGR.TTF", 22, ["#fff8c8", "#ffd23f", "#c98a12"], 16, dict(outline="#1f060c", shadow="#000000", edge="#ffffff")),
        ("KINGDOMS", "ENGR.TTF", 18, ["#fff8c8", "#ffd23f", "#c98a12"], 40, dict(outline="#1f060c", shadow="#000000", edge="#ffffff")),
    ])
    return c


def wesnoth():
    c = Cover()
    c.fill(YS / H, ["#143d2b", "#1f6b45", "#6fae5a", "#e9d98a"], 8)
    c.rays(60, 104, 12, "#fff6b0", 0.35, spin=0.26)
    c.glow(60, 104, 56, "#fff6b0", 0.9)
    for x in range(0, W, 3):
        hgt = int(26 + 14 * abs(math.sin(x * 0.13)) + 6 * math.sin(x * 0.41))
        c.poly([(x - 6, H), (x, H - hgt), (x + 6, H)], "#0e2f20")
    c.paste(at(1.45, sword, 42), 46, 104, "#0a2418", 3, 4)
    c.paste(at(1.45, sword, -42), 74, 104, "#0a2418", 3, 4)
    def shield(d):
        d.polygon([(10, 8), (54, 8), (54, 34), (32, 60), (10, 34)], fill=col("#2a5fb0"))
        d.polygon([(32, 8), (54, 8), (54, 34), (32, 60)], fill=col("#1d3f7a"))
        d.polygon([(10, 8), (54, 8), (54, 14), (10, 14)], fill=col("#ffd23f"))
        d.polygon([(29, 14), (35, 14), (35, 56), (32, 60), (29, 56)], fill=col("#ffd23f"))
    c.paste(icon(shield), 60, 112, "#0a2418", 3, 4)
    titles(c, [
        ("BATTLE FOR", "FELIXTI.TTF", 12, ["#fffbe6", "#ffe9b0"], 12, dict(outline="#0e2f20", ow=1, shadow="#0a2418", sdy=1)),
        ("Wesnoth", "MATURASC.TTF", 32, ["#fffbe6", "#ffe08a", "#e3a531"], 36, dict(outline="#0e2f20", shadow="#0a2418", sdy=3, edge="#ffffff")),
    ])
    return c


def lgeneral():
    c = Cover()
    c.fill((XS * 0.4 + YS) / (H + W * 0.4), ["#6b7a45", "#4b5e3a", "#2f3f28", "#1a2418"], 8)
    blot = (np.sin(XS * 0.16 + 2) * np.cos(YS * 0.13) + np.sin((XS - YS) * 0.09)) > 0.55
    c.tint(blot, "#1a2418", 0.75)
    blot2 = (np.sin(XS * 0.11 - 1) * np.cos(YS * 0.19 + 2) + np.cos((XS + YS) * 0.07)) > 0.8
    c.tint(blot2, "#a8a070", 0.6)
    c.glow(60, 104, 50, "#fff3a0", 0.6)
    c.paste(big_star(34), 60, 100, "#10160e", 3, 4)
    for i, x in enumerate((20, 46, 74, 100)):
        c.paste(big_star(9), x, 144 - (4 if i in (1, 2) else 0), "#10160e")
    c.vignette(0.8)
    c.paste(slab(108, 26, "#1a2418", 0, "#a8a070"), 60, 26)
    titles(c, [("LGENERAL", "STENCIL.TTF", 22, ["#fffbe6", "#e9e0b0", "#b8ad78"], 26, dict(outline="#1a2418", ow=1, shadow="#000000", sdy=1, max_w=102))])
    return c


def asc():
    c = Cover()
    c.fill(np.hypot(XS - 60, YS - 104) / 100.0, ["#1f5a4a", "#123a36", "#0a1f24", "#050c12"], 8)
    hexes(c, "#3ddc84", 0.5, r=12, y0=56)
    for r in (20, 36, 52):
        ringm = np.abs(np.hypot(XS - 60, YS - 108) - r) < 0.8
        c.tint(ringm, "#3ddc84", 0.9)
    ang = np.arctan2(YS - 108, XS - 60)
    sweep = (ang > -1.2) & (ang < -0.6) & (np.hypot(XS - 60, YS - 108) < 52)
    c.tint(sweep, "#3ddc84", 0.5)
    for x, y in ((78, 92), (44, 124), (88, 130), (36, 94)):
        c.rect(x - 1, y - 1, x + 2, y + 2, "#eaffb0")
    c.paste(big_star(12, "#3ddc84", "#1f8a52"), 60, 108, "#050c12")
    c.vignette(0.8)
    kw = dict(outline="#050c12", ow=1, shadow="#000000", sdy=1, spacing=1)
    titles(c, [
        ("ADVANCED", "AGENCYB.TTF", 17, ["#eaffb0", "#3ddc84"], 12, kw),
        ("STRATEGIC", "AGENCYB.TTF", 17, ["#eaffb0", "#3ddc84"], 28, kw),
        ("COMMAND", "AGENCYB.TTF", 22, ["#ffffff", "#eaffb0", "#3ddc84"], 46, kw),
    ])
    return c


def pockettactics():
    c = Cover()
    c.fill((XS + YS) / (W + H), ["#ffd166", "#ff9a3c", "#e4572e", "#7a2a4a"], 8)
    hexes(c, "#ffffff", 0.35, r=14, y0=60)
    c.glow(60, 110, 54, "#fff6b0", 0.8)
    c.paste(at(0.8, pawn, "#3b8fd6", "#1f5a96"), 30, 124, "#4a1530")
    c.paste(at(0.8, pawn, "#e43b44", "#8f1d1d"), 92, 124, "#4a1530")
    c.paste(at(1.5, pawn), 60, 108, "#4a1530", 3, 4)
    c.paste(at(0.5, sword, -30), 96, 84, "#4a1530")
    kw = dict(outline="#3a1030", shadow="#12c2e9", sdy=3, edge="#ffffff")
    titles(c, [
        ("POCKET", "GILLUBCD.TTF", 26, ["#ffffff", "#fff3c4"], 18, dict(kw, tilt=3)),
        ("TACTICS", "GILLUBCD.TTF", 26, ["#fff3a0", "#ffd23f"], 44, dict(kw, tilt=3)),
    ])
    return c


def dreamchess():
    c = Cover()
    c.fill(YS / H, ["#0c0a2a", "#2a1a5e", "#6a3fa0", "#e08ad0"], 8)
    c.stars(50, 11, y1=100)
    c.glow(86, 62, 34, "#ffe9ff", 0.9)
    moon = np.hypot(XS - 86, YS - 62) < 14
    c.fill((XS - 72 + YS - 48) / 40.0, ["#ffffff", "#f4d8ff", "#c8a0e0"], 4, moon)
    c.px[np.hypot(XS - 92, YS - 58) < 12] = c.px[2, 2]
    checker(c, 112, "#e8d8ff", "#3a2a6a")
    c.paste(at(0.75, pawn, "#2a1a4a", "#120a26"), 24, 112, "#0c0a2a")
    c.paste(at(1.56, pawn), 62, 104, "#0c0a2a", 4, 5)
    titles(c, [("DreamChess", "FORTE.TTF", 26, ["#ffffff", "#ffd8ff", "#e08ad0"], 24, dict(outline="#1a1040", shadow="#0c0a2a", sdy=3, tilt=5, edge="#ffffff"))])
    return c


def nicechess():
    c = Cover()
    c.fill(YS / H, ["#5ec8e8", "#a8e2f7", "#fff6d8"], 6)
    c.rays(60, 100, 12, "#ffffff", 0.4, spin=0.15)
    checker(c, 104, "#fff6d8", "#c98a4a")
    c.paste(at(1.25, pawn, "#3a2a22", "#1f1612"), 88, 104, "#5a3a1a", 3, 4)
    c.paste(at(1.44, pawn), 40, 108, "#5a3a1a", 3, 4)
    titles(c, [
        ("NICE", "BERNHC.TTF", 30, ["#ffffff", "#fff3c4"], 18, dict(outline="#3a2a22", shadow="#1b5fa0", sdy=3, edge="#ffffff", spacing=2)),
        ("CHESS", "BERNHC.TTF", 30, ["#fff3a0", "#ffb52e"], 48, dict(outline="#3a2a22", shadow="#1b5fa0", sdy=3, edge="#ffffff", spacing=2)),
    ])
    return c


def openttd():
    c = Cover()
    c.fill(YS / H, ["#2f8fd8", "#7fcdf2", "#d8f3ff"], 6)
    c.glow(96, 60, 30, "#fff6b0", 1.0)
    c.px[np.hypot(XS - 96, YS - 60) < 11] = rgb("#fff3a0")
    far = YS > 96 + 6 * np.sin(XS * 0.08)
    c.fill((YS - 96) / 30.0, ["#8fd66a", "#5fb04a"], 3, far)
    near = YS > 124
    c.fill((YS - 124) / 36.0, ["#4a9a3c", "#2f7030", "#1f4f26"], 4, near)
    for x in range(-10, W, 9):
        c.poly([(x, 138), (x + 4, 138), (x + 2, 146), (x - 2, 146)], "#5a3a22")
    c.rect(0, 136, W, 138, "#c8ccd4")
    c.rect(0, 144, W, 146, "#9aa0ac")
    for cx, cy, r in ((34, 76, 9), (24, 64, 12), (10, 54, 14)):
        c.px[np.hypot(XS - cx, YS - cy) < r] = rgb("#ffffff")
        c.tint(np.hypot(XS - cx - 2, YS - cy - 3) < r - 2, "#c8d8e8", 0.6)
    c.paste(at(1.6, train), 66, 104, "#1f4f26", 3, 3)
    titles(c, [("OpenTTD", "BRITANIC.TTF", 28, ["#fff8c8", "#ffd23f", "#f08c2e"], 24, dict(outline="#1b3f6a", shadow="#12304a", sdy=3, tilt=-3, edge="#ffffff"))])
    return c


def football(w=66, h=40):
    """A football drawn at its final size, lit from the top left."""
    im = Image.new("RGBA", (w + 4, h + 4), (0, 0, 0, 0))
    def lens(dx, dy, grow):
        pts = []
        for i in range(41):
            t = i / 40 * math.pi
            pts.append((2 + dx + w / 2 - math.cos(t) * (w / 2 + grow), 2 + dy + h / 2 - math.sin(t) ** 0.8 * (h / 2 + grow)))
        for i in range(41):
            t = i / 40 * math.pi
            pts.append((2 + dx + w / 2 + math.cos(t) * (w / 2 + grow), 2 + dy + h / 2 + math.sin(t) ** 0.8 * (h / 2 + grow)))
        return pts
    whole = Image.new("L", im.size, 0)
    ImageDraw.Draw(whole).polygon(lens(0, 0, 0), fill=255)
    def layer(color, pts=None, box=None):
        m = Image.new("L", im.size, 0)
        d = ImageDraw.Draw(m)
        if pts:
            d.polygon(pts, fill=255)
        else:
            d.rectangle(box, fill=255)
        im.paste(Image.new("RGBA", im.size, col(color)), (0, 0), Image.fromarray(np.minimum(np.array(m), np.array(whole))))
    layer("#5a3320", lens(0, 0, 0))
    layer("#a8663c", lens(-2, -4, -1))
    layer("#c98552", lens(-5, -9, -6))
    for x in (0.17, 0.83):
        layer("#f6efe0", box=(2 + w * x - 2, 0, 2 + w * x + 1, h + 4))
    d = ImageDraw.Draw(im)
    d.rectangle((2 + w * 0.36, 2 + h * 0.26, 2 + w * 0.64, 2 + h * 0.26 + 1), fill=col("#f6efe0"))
    for k in range(5):
        x = 2 + w * (0.38 + k * 0.06)
        d.rectangle((x, 2 + h * 0.26 - 3, x + 1, 2 + h * 0.26 + 4), fill=col("#f6efe0"))
    return outlined(pad(im, 2), INK, 1)


def gridiron():
    c = Cover()
    c.fill(YS / 104.0, ["#0b1030", "#1b2a6b", "#3b4fb0", "#8a6fd0"], 8)
    c.stars(36, 11, y1=64)
    c.rays(60, 100, 12, "#ffd23f", 0.3, spin=0.2, r0=18)
    for x in (10, 110):
        c.glow(x, 44, 40, "#fff6d0", 0.9)
        c.rect(x - 1, 44, x + 1, 104, "#0b1030")
        c.rect(x - 7, 38, x + 7, 46, "#fff6d0")
    c.glow(60, 100, 56, "#ffe9a0", 0.8)
    turf = YS >= 104
    c.fill((YS - 104) / 56.0, ["#1f7a3a", "#2e9c46", "#48b85a"], 5, turf)
    stripe = turf & (np.floor((XS - 60) / np.maximum(1.0, (YS - 58) * 0.26) + 100) % 2 == 0)
    c.tint(stripe, "#0f4a24", 0.35)
    for k in range(-5, 6):
        x0, x1 = 60 + k * 12, 60 + k * 15 * 2.2
        c.poly([(x0, 104), (x0 + 1, 104), (x1 + 2, 160), (x1, 160)], "#e8f5e0")
    c.rect(0, 103, 120, 105, "#e8f5e0")
    for x in (40, 78):
        c.rect(x, 56, x + 2, 90, "#ffd23f")
    c.rect(40, 88, 80, 90, "#ffd23f")
    c.rect(59, 88, 61, 104, "#c98a12")
    c.paste(football().rotate(28, Image.NEAREST, expand=True), 60, 110, "#0b1030", 3, 5)
    c.vignette(0.6)
    c.paste(slab(110, 22, "#8f1d1d", 8, "#2a0d0d"), 60, 22)
    c.paste(logo("GRIDIRON", "impact.ttf", 27, ["#fff8c8", "#ffd23f", "#f08c2e"], "#101530", 2, "#070a1c", 3, edge="#ffffff", max_w=106, spacing=1), 60, 22)
    c.paste(logo("DYNASTY", "ariblk.ttf", 15, ["#ffffff", "#dfe6f5", "#9fb0d8"], "#101530", 2, "#070a1c", 2, max_w=96, spacing=2), 60, 45)
    return c


def crown_country():
    c = Cover()
    c.fill(YS / 118.0, ["#2a1a4a", "#7a3a7a", "#e0705a", "#ffd98a"], 9)
    c.rays(60, 92, 14, "#fff1b8", 0.3, spin=0.1, r0=20)
    c.glow(60, 92, 60, "#fff1b8", 0.9)
    def diamond(cx, cy, hw, hh):
        return [(cx, cy - hh), (cx + hw, cy), (cx, cy + hh), (cx - hw, cy)]
    c.poly([(2, 122), (60, 151), (118, 122), (118, 160), (2, 160)], "#3a2a1c")
    c.poly([(2, 122), (60, 151), (60, 160), (2, 160)], "#5a3f26")
    top = (np.abs(XS - 60) / 58.0 + np.abs(YS - 122) / 29.0) <= 1
    c.fill((YS - 93) / 58.0, ["#3f9a48", "#57b93f", "#8fd14a"], 5, top)
    sky = c.px.copy()
    for k in range(-3, 4):
        x, y = 60 + k * 14.5, 93 + k * 7.25
        c.poly([(x - 58, y + 29), (x, y), (x + 0.6, y), (x - 57.4, y + 29)], "#2f7d3a")
        c.poly([(x + 58, y + 29), (x, y), (x - 0.6, y), (x + 57.4, y + 29)], "#2f7d3a")
    for cx, cy, colr in ((24, 122, "#e6c64a"), (38.5, 129, "#d9b23a"), (96, 122, "#e6c64a"), (81.5, 129, "#d9b23a")):
        c.poly(diamond(cx, cy, 14, 7), colr)
        for i in (-4, 0, 4):
            c.poly([(cx - 7 + i, cy + i / 2 + 3.5), (cx + 7 + i, cy + i / 2 - 3.5), (cx + 7.6 + i, cy + i / 2 - 3.2), (cx - 6.4 + i, cy + i / 2 + 3.8)], "#a8862a")
    c.poly([(56, 122), (64, 122), (64, 148), (60, 150), (56, 148)], "#c9b58a")
    c.px[~top] = sky[~top]
    c.paste(at(0.9, castle, "#d9d3c2", "#9a917c"), 60, 100, "#2a4a2a", 2, 3)
    c.vignette(0.55)
    c.paste(at(0.5, crown), 60, 12, "#2a1a4a", 1, 2)
    c.paste(logo("CROWN", "georgiab.ttf", 27, ["#fff8c8", "#ffd23f", "#d98a12"], "#2a1a4a", 2, "#160c2c", 3, arc=-3, edge="#ffffff", max_w=104, spacing=1), 60, 36)
    c.paste(logo("& COUNTRY", "georgiab.ttf", 13, ["#ffffff", "#fff3c4", "#ffd98a"], "#2a1a4a", 2, "#160c2c", 2, max_w=100, spacing=1), 60, 56)
    return c


def wordmark():
    text = logo("HOLESHOT", "impact.ttf", 46, ["#fff6d0", "#ffb000", "#e86a10"], "#0c0d12", 3, "#e3262e", 4, max_w=400, edge="#ffffff", spacing=2)
    w, h = text.size
    shear = 0.28
    text = text.transform((w + int(h * shear), h), Image.AFFINE, (1, shear, -h * shear, 0, 1, 0), Image.NEAREST)
    out = Image.new("RGBA", (text.width + 70, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(out)
    for i, c0 in enumerate(("#e3262e", "#ffb000", "#ffb000")):
        x = 6 + i * 18
        d.polygon([(x, h - 10), (x + 11, h - 10), (x + 11 + (h - 20) * shear, 10), (x + (h - 20) * shear, 10)], fill=col(c0), outline=col("#0c0d12"))
    out.alpha_composite(text, (62, 0))
    return out.resize((out.width * 2, out.height * 2), Image.NEAREST)


COVERS = {
    "unciv": unciv,
    "freeciv": freeciv,
    "sevenkingdoms": sevenkingdoms,
    "wesnoth": wesnoth,
    "lgeneral": lgeneral,
    "asc": asc,
    "pockettactics": pockettactics,
    "dreamchess": dreamchess,
    "nicechess": nicechess,
    "openttd": openttd,
    "orchard-drop": orchard,
    "conquest": conquest,
    "patience": patience,
    "doubles": doubles,
    "crate-packer": crates,
    "last-hand": lasthand,
    "hi-lo-heist": heist,
    "showdown": showdown,
    "gridiron-dynasty": gridiron,
    "crown-and-country": crown_country,
}

# With cover ids as arguments, only those covers are drawn; with none, everything is, plus the logo and preview.
ONLY = sys.argv[1:]
for name in ONLY:
    assert name in COVERS, "No cover called " + name
OUT.mkdir(exist_ok=True)
if not ONLY:
    wordmark().save(OUT.parent / "logo.png")
COLS = 6
sheet = Image.new("RGB", ((W * 2 + 8) * COLS + 8, (H * 2 + 8) * math.ceil(len(COVERS) / COLS) + 8), "#15161c")
for i, (name, fn) in enumerate(COVERS.items()):
    if ONLY and name not in ONLY:
        continue
    im = fn().image()
    frame = ImageDraw.Draw(im)
    frame.rectangle((0, 0, W - 1, H - 1), outline=tuple(int(v) for v in rgb(INK)))
    big = im.resize((W * 2, H * 2), Image.NEAREST)
    big.save(OUT / (name + ".png"))
    sheet.paste(big, (8 + (i % COLS) * (W * 2 + 8), 8 + (i // COLS) * (H * 2 + 8)))
if not ONLY:
    sheet.save(HERE / "preview.png")
