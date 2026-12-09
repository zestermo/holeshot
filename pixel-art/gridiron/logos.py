import math
from pathlib import Path
import numpy as np
from PIL import Image

# Team badges for Gridiron Dynasty. Every badge is described in shapes on a -1..1 square and rasterised three
# times, at 32 and 16 pixels and at 48 for the midfield paint under the close camera, so no size is a scaled copy
# of another.
# Run: python pixel-art/gridiron/logos.py   (writes assets/gridiron_logos.png and .lua, and a preview here)
HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "holeshotgames" / "app" / "assets"
BIG, SMALL, FIELD = 32, 16, 48

PAL = {
    "black": "#0e0f17", "night": "#1a1c2c", "steel": "#333c57", "slate": "#566c86", "silver": "#94b0c2", "white": "#f4f4f4",
    "plum": "#5d275d", "wine": "#b13e53", "red": "#e43b44", "coral": "#ef7d57", "sun": "#ffcd75", "gold": "#e6b422",
    "lime": "#a7f070", "green": "#38b764", "teal": "#257179", "navy": "#29366f", "blue": "#3b5dc9", "sky": "#41a6f6",
    "ice": "#73eff7", "pink": "#f5a0b4", "purple": "#8f4aa8", "brown": "#8a5a3b", "bark": "#5a3a28", "cream": "#f6e7c1",
}
INK = (14, 15, 23)


def rgb(name):
    h = PAL[name].lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(c, d, k):
    return tuple(int(round(c[i] + (d[i] - c[i]) * k)) for i in range(3))


def lum(c):
    return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]


class G:
    """A grid of pixel centres in -1..1 and the shapes drawn on it. Thin strokes never fall under 1.25 pixels."""

    def __init__(self, n):
        self.n = n
        ys, xs = np.mgrid[0:n, 0:n]
        self.X = (xs + 0.5) / n * 2 - 1
        self.Y = (ys + 0.5) / n * 2 - 1
        self.px = 2 / n

    def w(self, v):
        return max(v, 1.25 * self.px)

    def disc(self, cx, cy, r):
        return (self.X - cx) ** 2 + (self.Y - cy) ** 2 <= r * r

    def oval(self, cx, cy, rx, ry):
        return ((self.X - cx) / rx) ** 2 + ((self.Y - cy) / ry) ** 2 <= 1

    def ring(self, cx, cy, r, w):
        d = np.hypot(self.X - cx, self.Y - cy)
        return (d <= r) & (d >= r - self.w(w))

    def arc(self, cx, cy, r, w, a0, a1):
        """Part of a ring from a0 to a1 degrees, clockwise on screen from the right (90 is straight down)."""
        ang = np.degrees(np.arctan2(self.Y - cy, self.X - cx)) % 360
        span = (ang - a0) % 360
        return self.ring(cx, cy, r, w) & (span <= (a1 - a0))

    def box(self, x0, y0, x1, y1):
        if x1 - x0 < 1.25 * self.px:
            m = (x0 + x1) / 2
            x0, x1 = m - 0.63 * self.px, m + 0.63 * self.px
        if y1 - y0 < 1.25 * self.px:
            m = (y0 + y1) / 2
            y0, y1 = m - 0.63 * self.px, m + 0.63 * self.px
        return (self.X >= x0) & (self.X <= x1) & (self.Y >= y0) & (self.Y <= y1)

    def seg(self, a, b, w):
        w = self.w(w)
        ax, ay, bx, by = a[0], a[1], b[0], b[1]
        dx, dy = bx - ax, by - ay
        t = np.clip(((self.X - ax) * dx + (self.Y - ay) * dy) / (dx * dx + dy * dy), 0, 1)
        return np.hypot(self.X - (ax + t * dx), self.Y - (ay + t * dy)) <= w / 2

    def poly(self, pts):
        inside = np.zeros(self.X.shape, bool)
        n = len(pts)
        for i in range(n):
            x0, y0 = pts[i]
            x1, y1 = pts[(i + 1) % n]
            if y0 == y1:
                continue
            cond = ((y0 > self.Y) != (y1 > self.Y)) & (self.X < (x1 - x0) * (self.Y - y0) / (y1 - y0) + x0)
            inside ^= cond
        return inside

    def spokes(self, cx, cy, r0, r1, n, duty=0.0, turn=0.0):
        d = np.hypot(self.X - cx, self.Y - cy)
        ang = np.arctan2(self.Y - cy, self.X - cx) + turn
        return (d >= r0) & (d <= r1) & (np.cos(ang * n) > duty)


# ---------------------------------------------------------------- the 32 marks
# Each returns the mark, and optionally a second mask cut back out of it.

def burnouts(g):
    tire = g.ring(0.12, 0.1, 0.44, 0.17) | g.disc(0.12, 0.1, 0.12)
    smoke = g.poly([(-0.2, -0.22), (-0.66, -0.52), (-0.42, -0.2), (-0.7, -0.14), (-0.36, 0.0)])
    return tire | smoke


def squalls(g):
    return g.poly([(0.12, -0.62), (-0.34, 0.06), (-0.04, 0.06), (-0.2, 0.62), (0.36, -0.14), (0.06, -0.14), (0.34, -0.62)])


def swells(g):
    crest = g.disc(-0.02, 0.02, 0.52) & ~g.disc(0.2, -0.08, 0.38) & (g.Y < 0.4)
    return crest | g.box(-0.6, 0.36, 0.6, 0.54)


def marquee(g):
    pts = []
    for i in range(10):
        r = 0.64 if i % 2 == 0 else 0.27
        a = -math.pi / 2 + i * math.pi / 5
        pts.append((math.cos(a) * r, math.sin(a) * r + 0.04))
    return g.poly(pts)


def prospectors(g):
    handle = g.seg((-0.42, 0.56), (0.26, -0.26), 0.14)
    head = g.arc(-0.2, 0.3, 0.86, 0.17, 262, 338)
    return handle | head


def stampede(g):
    horns = g.arc(0, -0.3, 0.56, 0.17, 5, 175)
    head = g.poly([(-0.24, 0.02), (0.24, 0.02), (0.13, 0.6), (-0.13, 0.6)])
    return horns | head


def bighorns(g):
    horn = g.arc(0, 0, 0.56, 0.2, 60, 330)
    return horn | g.disc(0.0, 0.0, 0.16)


def jackpots(g):
    return g.box(-0.42, -0.54, 0.44, -0.28) | g.seg((0.32, -0.4), (-0.1, 0.56), 0.26)


def scorpions(g):
    tail = g.arc(-0.04, 0.02, 0.48, 0.18, 95, 355)
    sting = g.poly([(0.24, -0.06), (0.64, -0.06), (0.44, 0.34)])
    return tail | sting | g.disc(0.0, 0.5, 0.14)


def wranglers(g):
    shoe = g.arc(0, -0.06, 0.56, 0.22, 122, 418)
    return shoe, g.disc(-0.44, -0.1, 0.045) | g.disc(0.44, -0.1, 0.045) | g.disc(0, -0.5, 0.045)


def gushers(g):
    legs = g.seg((-0.38, 0.6), (0.0, -0.22), 0.12) | g.seg((0.38, 0.6), (0.0, -0.22), 0.12)
    ties = g.seg((-0.2, 0.22), (0.2, 0.22), 0.1) | g.seg((-0.3, 0.44), (0.2, 0.22), 0.09)
    gush = g.disc(0, -0.46, 0.15) | g.disc(-0.24, -0.4, 0.09) | g.disc(0.24, -0.4, 0.09)
    return legs | ties | gush


def dusters(g):
    blades = np.zeros(g.X.shape, bool)
    for k in range(3):
        a = math.radians(-90 + k * 120)
        tip = (math.cos(a) * 0.6, math.sin(a) * 0.6)
        mid = (math.cos(a) * 0.3, math.sin(a) * 0.3)
        blades |= g.seg((0, 0), tip, 0.12) | g.oval(mid[0], mid[1], 0.16 + 0.1 * abs(math.cos(a)), 0.16 + 0.1 * abs(math.sin(a)))
    return blades | g.disc(0, 0, 0.16), g.disc(0, 0, 0.06)


def pitmasters(g):
    flame = g.disc(0, 0.2, 0.38) | g.poly([(-0.34, 0.06), (-0.04, -0.66), (0.14, -0.2), (0.3, -0.36), (0.36, 0.1)])
    return flame, g.disc(0.02, 0.32, 0.15) | g.poly([(-0.1, 0.24), (0.02, 0.0), (0.14, 0.24)])


def twisters(g):
    return (g.box(-0.58, -0.56, 0.6, -0.36) | g.box(-0.44, -0.27, 0.5, -0.08) | g.box(-0.34, 0.01, 0.24, 0.2)
            | g.box(-0.12, 0.29, 0.22, 0.46) | g.box(0.0, 0.52, 0.16, 0.64))


def plainsmen(g):
    stalk = g.seg((0, 0.62), (0, -0.3), 0.1)
    grains = g.oval(0, -0.5, 0.11, 0.17)
    for k in range(3):
        y = -0.3 + k * 0.25
        grains |= g.oval(-0.2, y, 0.14, 0.11) | g.oval(0.2, y, 0.14, 0.11)
    return stalk | grains


def lumberjacks(g):
    handle = g.seg((-0.4, 0.58), (0.14, -0.42), 0.14)
    blade = g.poly([(-0.02, -0.58), (0.5, -0.56), (0.64, -0.04), (0.3, -0.16), (0.12, -0.2)])
    return handle | blade


def motors(g):
    gear = g.disc(0, 0, 0.44) | g.spokes(0, 0, 0.3, 0.62, 8, 0.25)
    return gear, g.disc(0, 0, 0.17)


def foundry(g):
    top = g.box(-0.4, -0.36, 0.56, -0.08) | g.poly([(-0.4, -0.36), (-0.68, -0.3), (-0.4, -0.14)])
    waist = g.box(-0.16, -0.08, 0.26, 0.26)
    base = g.poly([(-0.42, 0.54), (-0.2, 0.24), (0.3, 0.24), (0.52, 0.54)])
    return top | waist | base


def forge(g):
    handle = g.seg((-0.44, 0.56), (0.16, -0.16), 0.14)
    hx, hy = 0.6 / 0.92, -0.72 / 0.92
    cx, cy = 0.2, -0.26
    px, py = -hy, hx
    a, b = 0.42, 0.2
    head = g.poly([(cx + px * a + hx * b, cy + py * a + hy * b), (cx + px * a - hx * b, cy + py * a - hy * b),
                   (cx - px * a - hx * b, cy - py * a - hy * b), (cx - px * a + hx * b, cy - py * a + hy * b)])
    return handle | head


def mallets(g):
    return g.box(-0.08, -0.1, 0.08, 0.62) | g.box(-0.5, -0.52, 0.5, -0.1), g.box(-0.31, -0.52, -0.25, -0.1) | g.box(0.25, -0.52, 0.31, -0.1)


def skyline(g):
    towers = (g.box(-0.6, 0.02, -0.34, 0.58) | g.box(-0.28, -0.3, -0.02, 0.58) | g.box(0.04, -0.52, 0.3, 0.58)
              | g.box(0.36, -0.12, 0.6, 0.58) | g.box(0.14, -0.7, 0.2, -0.5))
    return towers, g.box(-0.2, -0.18, -0.1, -0.06) | g.box(0.12, -0.38, 0.22, -0.26) | g.box(0.12, -0.14, 0.22, -0.02)


def lanterns(g):
    body = g.box(-0.28, -0.26, 0.28, 0.38) | g.box(-0.36, 0.38, 0.36, 0.54)
    cap = g.poly([(-0.36, -0.26), (0.36, -0.26), (0.18, -0.46), (-0.18, -0.46)]) | g.ring(0, -0.5, 0.17, 0.08)
    return body | cap, g.box(-0.14, -0.14, 0.14, 0.26)


def keystones(g):
    return g.poly([(-0.62, -0.54), (0.62, -0.54), (0.62, -0.26), (0.44, -0.26), (0.3, 0.56), (-0.3, 0.56), (-0.44, -0.26), (-0.62, -0.26)])


def smelters(g):
    pot = g.poly([(-0.5, -0.5), (0.5, -0.5), (0.32, 0.06), (-0.32, 0.06)]) | g.box(-0.62, -0.5, 0.62, -0.38)
    drops = g.poly([(-0.1, 0.16), (0.1, 0.16), (0.0, 0.42)]) | g.disc(0, 0.54, 0.1)
    return pot | drops


def copperheads(g):
    upper = g.arc(0.02, -0.24, 0.3, 0.19, 90, 350)
    lower = g.arc(0.02, 0.26, 0.3, 0.19, 270, 470)
    head = g.oval(0.34, -0.3, 0.2, 0.15)
    return upper | lower | head, g.disc(0.4, -0.34, 0.04)


def heatwave(g):
    return g.disc(0, 0, 0.32) | g.spokes(0, 0, 0.4, 0.66, 8, 0.35)


def tides(g):
    moon = g.disc(-0.02, -0.12, 0.44) & ~g.disc(0.2, -0.24, 0.38)
    return moon | g.box(-0.6, 0.42, 0.6, 0.56)


def strings(g):
    body = g.disc(-0.16, 0.26, 0.32) | g.disc(0.06, -0.02, 0.22)
    neck = g.seg((0.1, -0.06), (0.5, -0.56), 0.13) | g.box(0.4, -0.66, 0.62, -0.48)
    return body | neck, g.disc(-0.12, 0.22, 0.1)


def throttle(g):
    dial = g.arc(0, 0.2, 0.6, 0.15, 180, 360)
    needle = g.seg((0, 0.2), (0.3, -0.24), 0.11)
    return dial | needle | g.disc(0, 0.2, 0.12)


def riverboats(g):
    wheel = g.ring(0, 0, 0.58, 0.12)
    for k in range(4):
        a = math.radians(k * 45)
        wheel |= g.seg((-math.cos(a) * 0.5, -math.sin(a) * 0.5), (math.cos(a) * 0.5, math.sin(a) * 0.5), 0.09)
    return wheel | g.disc(0, 0, 0.14)


def bluesmen(g):
    note = g.oval(-0.2, 0.38, 0.24, 0.18) | g.box(-0.04, -0.56, 0.08, 0.38)
    flag = g.poly([(0.08, -0.56), (0.5, -0.3), (0.5, -0.04), (0.08, -0.28)])
    return note | flag


def krewe(g):
    mask = g.oval(0, 0.06, 0.64, 0.3) | g.poly([(-0.14, -0.2), (0, -0.66), (0.14, -0.2)])
    mask |= g.poly([(-0.4, -0.12), (-0.3, -0.5), (-0.14, -0.2)]) | g.poly([(0.4, -0.12), (0.3, -0.5), (0.14, -0.2)])
    return mask, g.oval(-0.28, 0.04, 0.15, 0.1) | g.oval(0.28, 0.04, 0.15, 0.1)


# Order matches gridiron/teams.lua. shape: 0 shield, 1 roundel, 2 hexagon, 3 plate.
TEAMS = [
    ("PDX", "wine", "sun", burnouts, 1), ("SEA", "teal", "silver", squalls, 0), ("SDG", "sky", "cream", swells, 1), ("LAX", "purple", "gold", marquee, 3),
    ("DEN", "brown", "gold", prospectors, 0), ("SLC", "red", "white", stampede, 0), ("BOI", "blue", "coral", bighorns, 1), ("LVG", "black", "red", jackpots, 2),
    ("ARI", "coral", "night", scorpions, 1), ("DAL", "navy", "silver", wranglers, 0), ("HOU", "steel", "coral", gushers, 2), ("ABQ", "gold", "teal", dusters, 1),
    ("KCP", "red", "gold", pitmasters, 0), ("OKL", "slate", "sun", twisters, 2), ("OMA", "green", "cream", plainsmen, 0), ("MIN", "plum", "white", lumberjacks, 2),
    ("DET", "navy", "silver", motors, 1), ("CHI", "night", "coral", foundry, 3), ("CLE", "bark", "coral", forge, 2), ("MKE", "green", "gold", mallets, 3),
    ("NYS", "blue", "white", skyline, 3), ("BOS", "wine", "cream", lanterns, 0), ("PHI", "teal", "white", keystones, 2), ("PIT", "black", "gold", smelters, 0),
    ("CAR", "brown", "sun", copperheads, 1), ("ATL", "red", "night", heatwave, 1), ("MIA", "sky", "coral", tides, 0), ("NSH", "plum", "sun", strings, 3),
    ("IND", "blue", "gold", throttle, 2), ("STL", "navy", "red", riverboats, 1), ("MEM", "sky", "night", bluesmen, 3), ("NOL", "purple", "green", krewe, 0),
]


def badge(g, kind):
    if kind == 1:
        return g.disc(0, 0, 0.93)
    if kind == 2:
        return (np.abs(g.X) <= 0.9) & (np.abs(g.Y) + np.abs(g.X) * 0.48 <= 1.17)
    if kind == 3:
        return (np.abs(g.X) <= 0.94) & (np.abs(g.Y) <= 0.94) & (np.abs(g.X) + np.abs(g.Y) <= 1.62)
    top = (g.Y >= -0.94) & (g.Y <= 0.1) & (np.abs(g.X) <= 0.92)
    point = (g.Y > 0.1) & (np.abs(g.X) <= 0.92 - np.clip(g.Y - 0.1, 0, 2) ** 1.6 * 1.08)
    return top | point


def shift(m, dx, dy):
    out = np.zeros_like(m)
    h, w = m.shape
    xs0, xs1 = max(0, dx), min(w, w + dx)
    ys0, ys1 = max(0, dy), min(h, h + dy)
    out[ys0:ys1, xs0:xs1] = m[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx]
    return out


def erode(m):
    return m & shift(m, 1, 0) & shift(m, -1, 0) & shift(m, 0, 1) & shift(m, 0, -1)


def dilate(m):
    return m | shift(m, 1, 0) | shift(m, -1, 0) | shift(m, 0, 1) | shift(m, 0, -1)


def render(n, team):
    _, jersey, helmet, mark, kind = team
    g = G(n)
    jc, hc = rgb(jersey), rgb(helmet)
    # A dark club colour needs a lighter rim, and a dark mark a lighter edge, or the badge turns into a blot.
    dark_field = lum(jc) < 60
    b = badge(g, kind)
    inner = erode(b)
    field = erode(inner) if n >= BIG else inner
    res = mark(g)
    m, cut = res if isinstance(res, tuple) else (res, None)
    # The mark is drawn a little smaller than the field so it never touches the rim.
    k = 0.8 if n >= BIG else 0.84
    gs = G(n)
    gs.X, gs.Y = g.X / k, g.Y / k + (0.08 if kind == 0 else 0)
    res = mark(gs)
    m, cut = res if isinstance(res, tuple) else (res, None)
    m &= field
    if cut is not None:
        m &= ~cut

    img = np.zeros((n, n, 4), np.uint8)

    def put(mask, c):
        img[mask] = (c[0], c[1], c[2], 255)

    put(b, INK)
    put(inner, mix(hc, INK, 0.1) if n >= BIG else jc)
    put(field, jc)
    if n >= BIG:
        put(field & ~shift(field, 1, 1), mix(jc, (255, 255, 255), 0.28 if not dark_field else 0.16))
        put(field & ~shift(field, -1, -1), mix(jc, INK, 0.35))
        put(dilate(m) & field & ~m, mix(jc, INK, 0.55 if not dark_field else 0.2))
    put(m, hc)
    if n >= BIG:
        put(m & ~shift(m, 1, 1), mix(hc, (255, 255, 255), 0.45))
        put(m & ~shift(m, -1, -1) & shift(m, 1, 1), mix(hc, INK, 0.3))
    return img


def main():
    n = len(TEAMS)
    sheet = np.zeros((BIG + SMALL + FIELD, FIELD * n, 4), np.uint8)
    for i, team in enumerate(TEAMS):
        sheet[0:BIG, i * BIG:(i + 1) * BIG] = render(BIG, team)
        sheet[BIG:BIG + SMALL, i * SMALL:(i + 1) * SMALL] = render(SMALL, team)
        sheet[BIG + SMALL:, i * FIELD:(i + 1) * FIELD] = render(FIELD, team)
    ASSETS.mkdir(parents=True, exist_ok=True)
    Image.fromarray(sheet, "RGBA").save(ASSETS / "gridiron_logos.png")
    (ASSETS / "gridiron_logos.lua").write_text(
        "-- Generated by pixel-art/gridiron/logos.py\n"
        f"return {{ n = {n}, big = {BIG}, small = {SMALL}, smallY = {BIG}, field = {FIELD}, fieldY = {BIG + SMALL} }}\n", encoding="utf-8", newline="\n")

    cols, k = 8, 5
    rows = (n + cols - 1) // cols
    prev = Image.new("RGBA", (cols * (BIG + 4) * k, rows * (BIG + 4) * k + (SMALL + 4) * 3 * 2), (26, 28, 44, 255))
    out = Image.fromarray(sheet, "RGBA")
    for i in range(n):
        cell = out.crop((i * BIG, 0, (i + 1) * BIG, BIG)).resize((BIG * k, BIG * k), Image.NEAREST)
        prev.alpha_composite(cell, ((i % cols) * (BIG + 4) * k + 2 * k, (i // cols) * (BIG + 4) * k + 2 * k))
        small = out.crop((i * SMALL, BIG, (i + 1) * SMALL, BIG + SMALL)).resize((SMALL * 3, SMALL * 3), Image.NEAREST)
        prev.alpha_composite(small, ((i % 16) * (SMALL + 4) * 3 + 6, rows * (BIG + 4) * k + (i // 16) * (SMALL + 4) * 3 + 6))
    prev.save(HERE / "logos_preview.png")


main()
