import copy
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from kit import ASSETS, write_lua

# The honours for Gridiron Dynasty: sixteen rivalry trophies, each a prize on a wooden plinth (cups, a shield, a
# bell, a cask and the like, with three from the garage and the drag strip), and four medals (an empty place,
# bronze, silver and gold).
# Like the club emblems (logos.py) every piece is described in shapes, painted in layers with a key line between
# them, and rasterised once for each size the game shows it at, so no size is a scaled copy of another: trophies at
# 48 and 24 pixels, medals at 24 and 12. The small sizes leave out the detail the big ones carry. Metal is painted
# in five steps of light, from deep shade to shine.
# Run: python pixel-art/gridiron/honours.py   (writes assets/gridiron_honours.png and .lua, and a preview here)
HERE = Path(__file__).resolve().parent
TROPHY = (48, 24)
MEDAL = (24, 12)
# Samples taken across each pixel, by size.
SS = {48: 4, 24: 6, 12: 8}

# The palette of the club emblems.
PAL = {
    "black": "#0e0f17", "night": "#1a1c2c", "steel": "#333c57", "slate": "#566c86", "silver": "#94b0c2", "white": "#f4f4f4",
    "plum": "#5d275d", "wine": "#b13e53", "red": "#e43b44", "coral": "#ef7d57", "sun": "#ffcd75", "gold": "#e6b422",
    "lime": "#a7f070", "green": "#38b764", "teal": "#257179", "navy": "#29366f", "blue": "#3b5dc9", "sky": "#41a6f6",
    "ice": "#73eff7", "pink": "#f5a0b4", "purple": "#8f4aa8", "brown": "#8a5a3b", "bark": "#5a3a28", "cream": "#f6e7c1",
}
INK = (14, 15, 23)
WHITE = (244, 244, 244)

# Materials: five colours each, from deep shade (0) through the plain colour (2) to the shine (4).
MAT = {
    "chrome": ("steel", "slate", "silver", "silver+", "white"),
    "steel": ("night", "steel", "slate", "silver", "white"),
    "iron": ("black", "night", "steel", "slate", "silver"),
    "stone": ("steel", "slate", "silver-", "silver", "silver+"),
    "gold": ("bark", "brown", "gold", "sun", "cream"),
    "brass": ("bark", "gold-", "sun", "cream", "white"),
    "copper": ("bark", "brown", "coral", "sun", "cream"),
    "bronze": ("bark-", "bark", "brown", "coral", "sun"),
    "patina": ("night", "teal-", "teal", "green", "lime"),
    "wood": ("bark-", "bark", "brown", "brown+", "sun"),
    "plinth": ("black", "bark-", "bark", "brown", "brown+"),
    "blue": ("night", "navy", "blue", "sky", "ice"),
    "hot": ("wine", "red", "coral", "sun", "cream"),
    "glass": ("coral", "gold", "sun", "cream", "white"),
    "amber": ("brown", "gold-", "gold", "sun", "white"),
    "green": ("teal", "teal", "green", "lime", "white"),
}


def rgb(name):
    h = PAL[name].lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(c, d, k):
    return tuple(int(round(c[i] + (d[i] - c[i]) * k)) for i in range(3))


def spline(pts, closed, per=10):
    """Points along a smooth curve through pts."""
    P = np.array(pts, float)
    n = len(P)
    out = []
    for i in (range(n) if closed else range(n - 1)):
        p1, p2 = P[i], P[(i + 1) % n]
        p0 = P[(i - 1) % n] if (closed or i > 0) else p1
        p3 = P[(i + 2) % n] if (closed or i + 2 < n) else p2
        for t in np.linspace(0, 1, per, endpoint=False):
            out.append(0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
    if not closed:
        out.append(P[-1])
    return out


def shift(m, dx, dy):
    out = np.zeros_like(m)
    h, w = m.shape
    xs0, xs1 = max(0, dx), min(w, w + dx)
    ys0, ys1 = max(0, dy), min(h, h + dy)
    out[ys0:ys1, xs0:xs1] = m[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx]
    return out


def dilate(m):
    return m | shift(m, 1, 0) | shift(m, -1, 0) | shift(m, 0, 1) | shift(m, 0, -1)


def ray(cx, cy, r, deg):
    a = math.radians(deg)
    return (cx + math.cos(a) * r, cy + math.sin(a) * r)


class G:
    """One piece at one size: a grid of sample points, the shapes that can be laid on it and the layers painted so
    far. Shapes are given in the units of the piece's big size, measured from the middle of the cell (a trophy
    runs from -24 to 24, a medal from -12 to 12), so one unit is a pixel when big is true and two when it is not."""

    def __init__(self, n, units, key):
        self.n, self.ss = n, SS[n]
        N = n * self.ss
        ys, xs = np.mgrid[0:N, 0:N]
        self.X = (xs + 0.5) / N * units - units / 2
        self.Y = (ys + 0.5) / N * units - units / 2
        self.px = units / n
        self.key = key
        self.idx = np.zeros((N, N), np.uint8)
        self.table = [None, INK]
        self.names = {"K": 1}
        self.big = self.px <= 1

    # -- a moved, turned, scaled or mirrored view of the same canvas
    def at(self, cx=0.0, cy=0.0, s=1.0, rot=0.0, flip=False):
        v = copy.copy(self)
        a = math.radians(rot)
        dx, dy = self.X - cx, self.Y - cy
        v.X = (dx * math.cos(a) + dy * math.sin(a)) / s
        v.Y = (-dx * math.sin(a) + dy * math.cos(a)) / s
        if flip:
            v.X = -v.X
        v.px = self.px / s
        return v

    def both(self, fn):
        """A shape and its mirror image across the middle."""
        return fn(self) | fn(self.at(flip=True))

    # -- shapes
    def w(self, v, least=1.3):
        return max(v, least * self.px)

    def disc(self, cx, cy, r):
        return (self.X - cx) ** 2 + (self.Y - cy) ** 2 <= r * r

    def oval(self, cx, cy, rx, ry, rot=0.0):
        a = math.radians(rot)
        dx, dy = self.X - cx, self.Y - cy
        u, v = dx * math.cos(a) + dy * math.sin(a), -dx * math.sin(a) + dy * math.cos(a)
        return (u / rx) ** 2 + (v / ry) ** 2 <= 1

    def ring(self, cx, cy, r, w):
        d = np.hypot(self.X - cx, self.Y - cy)
        return (d <= r) & (d >= r - self.w(w))

    def arc(self, cx, cy, r, w, a0, a1):
        """Part of a ring from a0 to a1 degrees, clockwise on screen from the right (90 is straight down)."""
        ang = np.degrees(np.arctan2(self.Y - cy, self.X - cx)) % 360
        return self.ring(cx, cy, r, w) & (((ang - a0) % 360) <= (a1 - a0))

    def box(self, x0, y0, x1, y1):
        least = 1.3 * self.px
        if x1 - x0 < least:
            m = (x0 + x1) / 2
            x0, x1 = m - least / 2, m + least / 2
        if y1 - y0 < least:
            m = (y0 + y1) / 2
            y0, y1 = m - least / 2, m + least / 2
        return (self.X >= x0) & (self.X <= x1) & (self.Y >= y0) & (self.Y <= y1)

    def rbox(self, x0, y0, x1, y1, r):
        cx, cy = np.clip(self.X, x0 + r, x1 - r), np.clip(self.Y, y0 + r, y1 - r)
        return np.hypot(self.X - cx, self.Y - cy) <= r

    def seg(self, a, b, w):
        w = self.w(w)
        dx, dy = b[0] - a[0], b[1] - a[1]
        t = np.clip(((self.X - a[0]) * dx + (self.Y - a[1]) * dy) / max(1e-9, dx * dx + dy * dy), 0, 1)
        return np.hypot(self.X - (a[0] + t * dx), self.Y - (a[1] + t * dy)) <= w / 2

    def poly(self, pts):
        inside = np.zeros(self.X.shape, bool)
        n = len(pts)
        for i in range(n):
            x0, y0 = pts[i]
            x1, y1 = pts[(i + 1) % n]
            if y0 == y1:
                continue
            inside ^= ((y0 > self.Y) != (y1 > self.Y)) & (self.X < (x1 - x0) * (self.Y - y0) / (y1 - y0) + x0)
        return inside

    def blob(self, pts, per=8):
        """A smooth closed shape through the points."""
        return self.poly([tuple(p) for p in spline(pts, True, per)])

    def curve(self, pts, w0, w1=None, per=8):
        """A smooth stroke through the points, w0 wide at the start and w1 at the end."""
        w1 = w0 if w1 is None else w1
        s = spline(pts, False, per)
        out = np.zeros(self.X.shape, bool)
        for i in range(len(s) - 1):
            k = (i + 0.5) / (len(s) - 1)
            out |= self.seg(s[i], s[i + 1], w0 + (w1 - w0) * k)
        return out

    def star(self, cx, cy, r0, r1, n=5, rot=-90.0):
        pts = []
        for i in range(n * 2):
            r = r0 if i % 2 == 0 else r1
            a = math.radians(rot + i * 180 / n)
            pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
        return self.poly(pts)

    def spokes(self, cx, cy, r0, r1, n, duty=0.0, turn=0.0):
        d = np.hypot(self.X - cx, self.Y - cy)
        ang = np.arctan2(self.Y - cy, self.X - cx) + math.radians(turn)
        return (d >= r0) & (d <= r1) & (np.cos(ang * n) > duty)

    def none(self):
        return np.zeros(self.X.shape, bool)

    # -- light: each gives a step of light, 0 to 4, for every sample
    def bands(self, coord, stops, last):
        """Steps along a coordinate: stops are (upper limit, step) from the low end, last is the step beyond."""
        lv = np.full(coord.shape, last, np.int8)
        for limit, val in reversed(stops):
            lv[coord < limit] = val
        return lv

    def cyl(self, a0, a1, axis="x"):
        """A round bar lying between a0 and a1, lit from the top left."""
        t = ((self.X if axis == "x" else self.Y) - a0) / (a1 - a0)
        return self.bands(t, [(0.1, 2), (0.3, 3), (0.42, 4), (0.68, 2), (0.9, 1)], 0)

    def ball(self, cx, cy, r):
        dx, dy = (self.X - cx) / r, (self.Y - cy) / r
        k = -(dx * 0.6 + dy * 0.8)
        lv = np.full(k.shape, 2, np.int8)
        lv[k > 0.38] = 3
        lv[k < -0.3] = 1
        lv[k < -0.72] = 0
        lv[(dx + 0.36) ** 2 + (dy + 0.46) ** 2 < 0.05] = 4
        return lv

    def lit(self, mask, d=1.0, base=2):
        """A flat piece: a step lighter along its top and left edges, a step darker along the bottom and right."""
        r = max(1, int(round(d * self.ss)))
        lv = np.full(mask.shape, base, np.int8)
        lv[mask & ~shift(mask, r, r)] = base + 1
        lv[mask & ~shift(mask, -r, -r)] = base - 1
        return lv

    # -- paint
    def col(self, name):
        if name not in self.names:
            base, k = name, 0
            while base[-1] in "+-":
                k += 1 if base[-1] == "+" else -1
                base = base[:-1]
            c = rgb(base)
            c = mix(c, WHITE, 0.32 * k) if k > 0 else mix(c, INK, 0.3 * -k)
            self.names[name] = len(self.table)
            self.table.append(c)
        return self.names[name]

    def grow(self, mask, px):
        r = int(round(px * self.ss))
        if r <= 0:
            return mask
        im = Image.fromarray(mask.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(r * 2 + 1))
        return np.asarray(im) > 0

    def keyline(self, mask, line, clip):
        # The key line falls only on what is already painted: against the empty cell the outline does the job.
        lw = self.key * line
        if lw > 0:
            edge = self.grow(mask, lw) & (self.idx > 0)
            if clip is not None:
                edge &= clip
            self.idx[edge] = 1

    def p(self, color, mask, line=1.0, clip=None):
        """Paints a layer in one colour with a key line round it. line scales the line (0 for none); clip keeps it
        inside a mask."""
        if clip is not None:
            mask = mask & clip
        self.keyline(mask, line, clip)
        self.idx[mask] = self.col(color)

    def m(self, mat, mask, lv=2, line=1.0, clip=None):
        """Paints a layer in a material, each sample in the colour of its step of light."""
        if clip is not None:
            mask = mask & clip
        self.keyline(mask, line, clip)
        lv = np.clip(np.broadcast_to(np.asarray(lv), mask.shape), 0, 4)
        for k, name in enumerate(MAT[mat]):
            self.idx[mask & (lv == k)] = self.col(name)

    def cut(self, mask):
        self.idx[mask] = 0

    # -- the finished pixels, and whether the artwork reaches the edge of the cell (where its outline would be lost)
    def finish(self):
        n, ss = self.n, self.ss
        counts = np.zeros((len(self.table), n, n), np.float32)
        for i in range(len(self.table)):
            counts[i] = (self.idx == i).reshape(n, ss, n, ss).sum(axis=(1, 3))
        # A pixel is part of the piece when at least half of it is covered; it then takes the commonest colour on
        # it, a key line counting for more so that it keeps its pixel against the colours either side.
        solid = counts[1:].sum(axis=0) >= ss * ss * 0.5
        counts[1] *= 1.45
        small = np.where(solid, counts[1:].argmax(axis=0) + 1, 0)
        out = np.zeros((n, n, 4), np.uint8)
        out[dilate(solid)] = (*INK, 255)
        for i in range(2, len(self.table)):
            out[small == i] = (*self.table[i], 255)
        out[small == 1] = (*INK, 255)
        clipped = bool(solid[0].any() or solid[-1].any() or solid[:, 0].any() or solid[:, -1].any())
        return out, clipped


# ------------------------------------------------------------------------------------------------- the trophies
# Each paints its layers on o, back to front, standing on y = 12 (the top of the plinth) and keeping inside
# -22..22 across and above -23.

def plinth(g):
    # Dark wood in two steps, with a brass plate on the front.
    if g.big:
        base = g.box(-14, 16, 14, 23)
        g.m("plinth", base, g.lit(base))
        tier = g.box(-11, 12, 11, 16)
        g.m("plinth", tier, g.lit(tier, base=3))
        plate = g.box(-6, 17.5, 6, 21.5)
        g.m("gold", plate, g.lit(plate, base=3), 0.6)
        g.p("brown", g.box(-4, 19, 4, 20), 0)
    else:
        g.m("plinth", g.box(-14, 16, 14, 22), g.bands(g.Y, [(18, 3), (20, 2)], 1))
        g.m("plinth", g.box(-10, 14, 10, 16), 3, 0)
        g.m("gold", g.box(-4, 18, 4, 20), g.bands(g.X, [(-2, 4)], 2), 0)


def piston(o):
    # Crown and rings above, the connecting rod and its big end below.
    if o.big:
        o.m("chrome", o.box(-8.6, 4.4, 8.6, 8.2), 1)
    rod = o.poly([(-2.6, -6), (2.6, -6), (3.8, 4), (-3.8, 4)])
    o.m("chrome", rod | o.disc(0, 6.2, 6), o.cyl(-6, 6))
    o.p("night", o.disc(0, 6.2, 2.6), 0.7)
    if o.big:
        o.p("slate", o.box(-0.7, -4.5, 0.7, 1.5), 0)
    head = o.rbox(-11, -22.5, 11, -5.5, 1.6)
    o.m("chrome", head, o.cyl(-11, 11))
    if o.big:
        for y in (-20, -17, -14):
            o.p("steel", o.box(-12, y, 12, y + 1.1), 0, clip=head)
        o.p("steel", o.disc(0, -9.5, 2.6), 0.7)
        o.p("slate", o.disc(0, -9.5, 1.2), 0)
    else:
        for y in (-19.5, -15.5):
            o.p("steel", o.box(-12, y, 12, y + 1.6), 0, clip=head)
        o.p("steel", o.disc(0, -9, 2.2), 0)


def mirrored(left):
    """A closed outline from its left-hand edge, given top to bottom."""
    left = [tuple(q) for q in left]
    return left + [(-x, y) for x, y in reversed(left)]


def pacific(o):
    # A two-handled silver loving cup with a band of blue sea round the bowl.
    foot = o.poly([(-2, 5), (2, 5), (8.5, 12), (-8.5, 12)])
    o.m("chrome", foot | o.box(-1.8, -3, 1.8, 6) | o.disc(0, 1.6, 3), o.cyl(-6, 6))
    handles = o.both(lambda v: v.curve([(-9.5, -18.5), (-18, -19.5), (-20.5, -12), (-8, -5.5)], 2.4))
    o.m("chrome", handles, o.lit(handles, 0.6))
    bowl = o.poly(mirrored(spline([(-11.5, -21), (-11, -12), (-7.5, -5.5), (-2, -2.5)], False, 6)))
    o.m("chrome", bowl, o.cyl(-11.5, 11.5))
    if o.big:
        wave = o.Y - 1.1 * np.sin(o.X * 0.95)
        o.m("blue", (wave > -15.5) & (wave < -8.5), o.bands(wave, [(-13, 3)], 2), 0.7, clip=bowl)
        o.p("white", np.abs(wave + 13) < 0.55, 0, clip=bowl)
    else:
        o.m("blue", o.box(-12, -16, 12, -10), o.bands(o.Y, [(-14, 3)], 2), 0, clip=bowl)
    o.m("chrome", o.rbox(-12.6, -23, 12.6, -20.4, 1.2), o.bands(o.X, [(-8, 3), (-3, 4), (6, 3)], 2))


def summit(o):
    # A shield with a silver rim: a snow-capped peak against a blue sky, the sun beside it.
    def shape(x, y):
        low = np.clip((y + 7) / 18.5, 0, 1)
        return (y >= -22.5) & (y <= 11.5) & (np.abs(x) <= 14.5 * (1 - low ** 1.9))
    o.m("chrome", o.box(-4.5, 9.2, 4.5, 12), o.cyl(-4.5, 4.5))
    outer = shape(o.X, o.Y)
    o.m("chrome", outer, o.lit(outer, 1.3))
    k = 0.84 if o.big else 0.78
    field = shape(o.X / k, (o.Y + 5.5) / k - 5.5)
    o.m("blue", field, o.bands(o.Y, [(-12, 2)], 3), 0.7 if o.big else 0)
    o.p("sun", o.disc(8, -15.5, 2.2), 0, clip=field)
    peak = o.poly([(-14, 5), (-2.5, -15), (2, -8.5), (5, -11.5), (14, 5), (14, 13), (-14, 13)])
    o.p("slate", peak, 0.7 if o.big else 0, clip=field)
    o.p("steel", o.poly([(-2.5, -15), (2, -8.5), (5, -11.5), (14, 5), (14, 13), (2, 13), (-1, -4)]), 0, clip=field & peak)
    o.p("white", o.poly([(-2.5, -15), (-6.4, -8.2), (-4.2, -9.6), (-2.6, -7.4), (-0.8, -9.6), (0.8, -8), (2, -8.5)]), 0, clip=field)
    if o.big:
        o.p("white", o.poly([(5, -11.5), (3.3, -9.3), (5, -9.9), (6.4, -8.6), (7.2, -8.9)]), 0, clip=field)


def horseshoe(o):
    # A gold horseshoe, open end up, with its nail holes.
    shoe = o.oval(0, -4.5, 15, 16.5) & ~o.oval(0, -5.5, 8.3, 11.5) & ~o.poly([(0, -3), (-7.6, -24), (7.6, -24)])
    o.m("gold", shoe, o.lit(shoe, 1.3))
    if o.big:
        groove = o.oval(0, -5, 12.2, 14.4) & ~o.oval(0, -5, 11.2, 13.4) & (o.Y > -15.5)
        o.p("brown", groove, 0, clip=shoe)
        for a in (128, 156, 184, 212):
            o.p("bark", o.both(lambda v: v.disc(-11.7 * math.cos(math.radians(a - 180)), -5 + 13.9 * math.sin(math.radians(a)), 1.0)), 0)
    else:
        o.p("bark", o.both(lambda v: v.box(-12, -14, -10, -12) | v.box(-12, -8, -10, -6) | v.box(-12, -2, -10, 0) | v.box(-8, 4, -6, 6)), 0)


def desert(o):
    # A slim copper column carrying a gold sun of many points. The small one stands half a pixel off the middle
    # and its sun is set out pixel by pixel: a block of five by five with eight rays.
    if not o.big:
        o = o.at(1, 0)
        o.m("copper", o.box(-5, 10, 5, 12), o.bands(o.X, [(-1, 3)], 2))
        o.m("copper", o.box(-3, -4, 3, 10), o.bands(o.X, [(-1, 3), (1, 2)], 1))
        o.m("gold", o.box(-1, -22, 1, -4) | o.box(-9, -14, 9, -12) | o.both(lambda v: v.box(-7, -20, -5, -18) | v.box(-7, -8, -5, -6)), 2)
        o.m("gold", o.box(-5, -18, 5, -8), o.bands(o.X + o.Y, [(-13, 4), (-9, 3)], 2), 0)
        return
    o.m("copper", o.box(-5.5, 9.4, 5.5, 12), o.cyl(-5.5, 5.5))
    o.m("copper", o.box(-2.3, -2, 2.3, 10), o.cyl(-2.3, 2.3))
    o.m("copper", o.box(-4.2, -2.6, 4.2, -0.2), o.cyl(-4.2, 4.2))
    cx, cy = 0, -12.4
    burst = o.star(cx, cy, 10.6, 5.2, 8)
    if o.big:
        burst |= o.star(cx, cy, 8, 5.2, 8, -67.5)
    o.m("gold", burst, o.lit(burst, 1.0))
    o.m("gold", o.disc(cx, cy, 4.3), o.ball(cx, cy, 4.3) + 1, 0.8 if o.big else 0)


def branding(o):
    # A branding iron on end, its loop handle down: the brand is a star in a ring, hot from the fire, shown
    # against the black of its own back plate so that the star reads on any background.
    grip = o.ring(0, 7.2, 4.8, 2)
    o.m("iron", grip, o.lit(grip, 0.7, 3))
    o.m("iron", o.box(-1.3, -1, 1.3, 3.4), 3)
    o.m("hot", o.box(-1.3, -4.5, 1.3, -1), 0, 0)
    cx, cy = 0, -13
    o.p("black", o.disc(cx, cy, 9.8))
    o.m("hot", o.ring(cx, cy, 9.8, 2.0), o.bands(o.Y, [(cy - 5, 2), (cy + 4, 1)], 0), 0)
    if o.big:
        star = o.star(cx, cy + 0.3, 7.4, 3.1)
    else:
        # Small, the star is set out pixel by pixel, six across and five down.
        star = o.box(-2, -18, 2, -16) | o.box(-6, -16, 6, -14) | o.box(-4, -14, 4, -10) | o.both(lambda v: v.box(-6, -10, -2, -8))
    o.m("hot", star, o.bands(o.Y, [(cy - 3.5, 4), (cy + 1.5, 3)], 2), 0)


def prairie(o):
    # A brass bell hung in a wooden frame.
    posts = o.both(lambda v: v.box(-16.5, -19, -13, 12))
    o.m("wood", posts, o.lit(posts, 1.0))
    if o.big:
        o.m("wood", o.both(lambda v: v.seg((-12.5, -12.5), (-7.5, -17.5), 1.8)), 1)
    beam = o.box(-19.5, -22.8, 19.5, -18)
    o.m("wood", beam, o.lit(beam, 1.0))
    o.m("iron", o.box(-1.1, -18, 1.1, -13.5), 3, 0.6)
    o.m("gold", o.box(-0.7, 5, 0.7, 9), 1, 0)
    o.m("gold", o.disc(0, 9.4, 1.9), 1)
    bell = o.poly(mirrored(spline([(-2.6, -14.6), (-5.6, -11), (-6.6, -4), (-9, 3), (-11, 6.6)], False, 6)))
    o.m("brass", bell, o.cyl(-11, 11))
    if o.big:
        o.p("gold-", o.box(-12, -2.2, 12, -1.2) | o.box(-12, 2.6, 12, 3.4), 0, clip=bell)
    o.m("brass", o.rbox(-11.6, 5.2, 11.6, 7.8, 1.2), o.cyl(-11.6, 11.6))


def vane(o):
    # A weather vane: a bison gone green over a copper arrow, the compass arms crossed on the pole below.
    o.m("copper", o.box(-4.5, 9.6, 4.5, 12), 2)
    o.m("copper", o.box(-1.2, -12, 1.2, 12), o.cyl(-1.2, 1.2))
    arms = o.seg((-10.5, 3), (10.5, 3), 1.5) | o.disc(-10.5, 3, 1.8) | o.disc(10.5, 3, 1.8)
    if o.big:
        arms |= o.seg((-5.5, 6.4), (5.5, -0.4), 1.5) | o.disc(-5.5, 6.4, 1.6) | o.disc(5.5, -0.4, 1.6)
    o.m("copper", arms, o.lit(arms, 0.6))
    o.m("copper", o.disc(0, -5.6, 2.5), o.ball(0, -5.6, 2.5))
    arrow = (o.seg((-17, -12.4), (19, -12.4), 1.8) | o.poly([(-22, -12.4), (-15.5, -16.6), (-15.5, -8.2)])
             | o.poly([(13.5, -16.6), (21.6, -16.6), (18.6, -12.4), (21.6, -8.2), (13.5, -8.2), (16, -12.4)]))
    o.m("copper", arrow, o.lit(arrow, 0.8))
    bison = (o.poly([(-10.5, -17.5), (-9, -20.2), (-5.5, -22.8), (-1, -22.2), (4, -20.6), (8.5, -20.4), (10.2, -18), (9, -15.4),
                     (3, -15), (-3, -14.8), (-7, -15), (-9.5, -15.4)]) | o.disc(-10, -17, 2.6)
             | o.seg((-6, -15.5), (-8, -13.2), 1.5) | o.seg((-3.5, -15.5), (-2.4, -13.2), 1.5) | o.seg((5.5, -15.5), (4, -13.2), 1.5)
             | o.seg((8, -16), (10.2, -13.4), 1.5) | o.seg((9.6, -19.6), (12.4, -20.8), 1.1))
    o.m("patina", bison, o.lit(bison, 0.8))
    if o.big:
        o.p("cream", o.seg((-9, -19.6), (-10.4, -20.8), 0.9), 0)


def crankshaft(o):
    # A length of crankshaft on end: bright journals on the centre line, the pins thrown out to either side
    # between dark webs.
    for x0, y0, x1, y1 in ((-2.8, -23, 2.8, -18), (-11, -17, -5, -11.5), (-3, -9.5, 3, -4.5), (5, -2.5, 11, 3), (-3, 5, 3, 9.5)):
        o.m("chrome", o.box(x0, y0, x1, y1), o.cyl(x0, x1), 0)
    for x0, y0, x1, y1 in ((-12.5, -19.5, 4.5, -16.5), (-12.5, -12, 4.5, -9), (-4.5, -5, 12.5, -2), (-4.5, 2.5, 12.5, 5.5)):
        web = o.rbox(x0, y0, x1, y1, 1.3) if o.big else o.box(x0, y0, x1, y1)
        o.m("iron", web, o.lit(web, 1.0) if o.big else 2, 0)
    o.m("steel", o.box(-7.5, 9, 7.5, 12), o.cyl(-7.5, 7.5))


def cask(o):
    # An oak barrel on its side in a cradle: iron hoops, the bung on top and a brass tap in the end.
    cx, cy, rx, ry = -2, -6, 17.5, 12
    o.m("wood", o.box(cx - 13, 9, cx + 13, 12) | o.at(cx, 0).both(lambda v: v.poly([(-13, 12), (-12.5, 2), (-6, 7), (-6, 12)])), 1)
    o.m("brass", o.box(cx + rx - 1, cy + 3, cx + rx + 5.4, cy + 5.4), 2)
    o.m("brass", o.box(cx + rx + 2.2, cy - 0.4, cx + rx + 4, cy + 3), 3)
    o.m("wood", o.box(cx - 1.7, cy - ry - 1.4, cx + 1.7, cy - ry + 2), 1)
    barrel = (np.abs(o.X - cx) <= rx) & (np.abs(o.Y - cy) <= ry * (1 - 0.2 * ((o.X - cx) / rx) ** 2))
    o.m("wood", barrel, o.bands(o.Y - cy, [(-9, 2), (-4.5, 3), (3.5, 2), (8.5, 1)], 0))
    if o.big:
        o.p("bark", o.box(-30, cy - 4.5, 30, cy - 3.7) | o.box(-30, cy + 0.4, 30, cy + 1.2) | o.box(-30, cy + 5.2, 30, cy + 6), 0, clip=barrel)
    for x in ((-15, -8, 8, 15) if o.big else (-14, -6, 6, 14)):
        hoop = np.abs(o.X - cx - x) <= (1.1 if o.big else 1.0)
        o.m("iron", hoop, o.bands(o.Y - cy, [(-6, 3), (5, 2)], 1), 0, clip=barrel)


def lantern(o):
    # A harbour lantern: a dark iron frame, the glass lit from inside and a ring to carry it by.
    o.m("iron", o.ring(0, -20.2, 2.8, 1.3), 3)
    o.m("iron", o.box(-2.8, -18.6, 2.8, -15.5), 2)
    roof = o.poly([(-10.5, -12.2), (-4.5, -17), (4.5, -17), (10.5, -12.2)])
    o.m("iron", roof, o.lit(roof, 1.0))
    glass = o.box(-8, -12.4, 8, 6)
    o.m("glass", glass, o.bands(np.hypot(o.X, (o.Y + 2) * 0.75), [(2.4, 4), (4.8, 3), (7.2, 2)], 1), 0.8)
    if o.big:
        o.p("coral", o.blob([(0, -7.5), (2.2, -2.5), (1.5, 1.2), (-1.5, 1.2), (-2.2, -2.5)]), 0)
        o.p("white", o.blob([(0, -3.6), (1, -1), (0, 0.6), (-1, -1)]), 0)
        o.p("steel", o.box(-8, -6.8, 8, -5.8) | o.box(-8, 0.2, 8, 1.2), 0)
    else:
        o.p("coral", o.box(-2, -6, 2, 2), 0)
    bars = o.both(lambda v: v.box(-9, -12.4, -7, 6))
    o.m("iron", bars, o.bands(o.X, [(-7.9, 3), (7, 2)], 1), 0)
    base = o.rbox(-10.5, 6, 10.5, 9.8, 1)
    o.m("iron", base, o.lit(base, 1.0))
    o.m("iron", o.box(-8, 9.6, 8, 12), 1)


def keystone(o):
    # The wedge at the top of an arch, cut from grey stone with a band of gold let into its face, on its narrow end.
    def wedge(inset):
        return o.poly([(-16 + inset, -22.5 + inset), (16 - inset, -22.5 + inset), (8.8 - inset * 0.8, 12 - inset), (-8.8 + inset * 0.8, 12 - inset)])
    stone = wedge(0)
    o.m("stone", stone, o.lit(stone, 1.3))
    if o.big:
        o.m("gold", wedge(3) & ~wedge(4.6), o.bands(o.X + o.Y, [(-8, 3)], 2), 0)
        face = wedge(4.6)
        o.m("stone", face, o.lit(face, 1.0, 3), 0)
        for x, y in ((-6, -13), (4, -14.5), (5, -2), (-3, 1), (1, 5), (-5, -6)):
            o.p("slate", o.box(x, y, x + 1, y + 1), 0)
    else:
        o.m("gold", wedge(2) & ~wedge(4.4), 2, 0)
        o.m("stone", wedge(4.4), 3, 0)


def dogwood(o):
    # A tall, slender gold cup with a lid and finial, a white dogwood flower on the bowl. The small one stands
    # half a pixel off the middle so that the flower has a pixel for its heart.
    if not o.big:
        o = o.at(1, 0)
    foot = o.poly([(-1.6, 6.5), (1.6, 6.5), (7.6, 12), (-7.6, 12)])
    o.m("gold", foot | o.box(-1.4, 0.5, 1.4, 7) | o.disc(0, 3.6, 2.6), o.cyl(-5, 5))
    bowl = o.poly(mirrored(spline([(-7.4, -14.5), (-7.2, -8), (-4.8, -2.5), (-1.4, 1)], False, 6)))
    o.m("gold", bowl, o.cyl(-7.4, 7.4))
    o.m("gold", o.box(-1, -21, 1, -18.5), 2, 0)
    o.m("gold", o.disc(0, -21.3, 1.6), 3)
    lid = o.poly([(-8, -14), (-8, -15.6), (-4, -19), (4, -19), (8, -15.6), (8, -14)])
    o.m("gold", lid, o.cyl(-8, 8))
    if o.big:
        fx, fy = 0, -8
        petals = o.disc(fx - 2.6, fy, 2.2) | o.disc(fx + 2.6, fy, 2.2) | o.disc(fx, fy - 2.6, 2.2) | o.disc(fx, fy + 2.6, 2.2)
        o.p("white", petals, 0.6)
        o.p("silver", o.seg((fx - 2.2, fy - 2.2), (fx + 2.2, fy + 2.2), 0.8) | o.seg((fx - 2.2, fy + 2.2), (fx + 2.2, fy - 2.2), 0.8), 0, clip=petals)
        o.p("wine", o.box(fx - 4.8, fy - 0.5, fx - 4, fy + 0.5) | o.box(fx + 4, fy - 0.5, fx + 4.8, fy + 0.5)
            | o.box(fx - 0.5, fy - 4.8, fx + 0.5, fy - 4) | o.box(fx - 0.5, fy + 4, fx + 0.5, fy + 4.8), 0)
        o.p("gold", o.disc(fx, fy, 1.2), 0)
    else:
        o.p("white", o.box(-1, -12, 1, -6) | o.box(-3, -10, 3, -8), 0)
        o.p("gold", o.box(-1, -10, 1, -8), 0)


def guitar(o):
    # A silver guitar standing on its end.
    if o.big:
        o.m("chrome", o.both(lambda v: v.box(-4.6, -22.2, -2.6, -21) | v.box(-4.6, -20.2, -2.6, -19)), 1)
    o.m("iron", o.box(-1.7, -19, 1.7, -9), 2)
    if o.big:
        for y in (-17, -15, -13, -11):
            o.p("slate", o.box(-1.7, y, 1.7, y + 0.8), 0)
    head = o.rbox(-2.9, -23, 2.9, -18.4, 0.8)
    o.m("chrome", head, o.lit(head, 0.8))
    body = o.disc(0, 4, 8.2) | o.disc(0, -5.6, 6.2) | o.box(-4.8, -5, 4.8, 3)
    o.m("chrome", body, o.lit(body, 1.4))
    if o.big:
        o.p("white", o.arc(0, 4, 6.2, 1, 185, 245) | o.arc(0, -5.6, 4.4, 1, 190, 250), 0)
        o.p("slate", o.ring(0, -1.2, 3.5, 0.9), 0)
    o.p("night", o.disc(0, -1.2, 2.5 if o.big else 2.2), 0)
    o.p("steel", o.box(-3.8, 6, 3.8, 7.6) if o.big else o.box(-4, 6, 4, 8), 0)
    if o.big:
        o.p("white", o.box(-0.45, -18.4, 0.45, 6), 0)


def lights(o):
    # The starting tree: three pairs of ambers down the post and the greens at the bottom.
    o.m("steel", o.box(-5, 9.6, 5, 12), 2)
    if o.big:
        o.m("steel", o.box(-1.8, -21, 1.8, 12), o.cyl(-1.8, 1.8))
        o.m("steel", o.disc(0, -20.6, 2.4), 3)
        for i, y in enumerate((-14.2, -7.6, -1, 5.6)):
            lamp = "amber" if i < 3 else "green"
            o.m("iron", o.box(-7, y - 1, 7, y + 1), 2, 0.6)
            o.m("iron", o.both(lambda v: v.disc(-7.6, y, 3.6)), 2)
            for x in (-7.6, 7.6):
                o.m(lamp, o.disc(x, y, 2.5), 2, 0)
                o.m(lamp, o.disc(x - 0.5, y - 0.5, 1.5), 3, 0)
                o.m(lamp, o.box(x - 1.5, y - 1.5, x - 0.5, y - 0.5), 4, 0)
    else:
        # Small, each lamp is a block of four pixels with a dark row between one pair and the next.
        o.m("steel", o.box(-2, -22, 2, 12), o.bands(o.X, [(0, 3)], 2), 0)
        for i, y in enumerate((-18, -12, -6, 0)):
            lamp = "amber" if i < 3 else "green"
            o.m("iron", o.box(-6, y, 6, y + 4), 2, 0)
            o.m("steel", o.box(-2, y, 2, y + 4), o.bands(o.X, [(0, 3)], 2), 0)
            for x in (-10, 6):
                o.m(lamp, o.box(x, y, x + 4, y + 4), 2, 0)
                o.m(lamp, o.box(x, y, x + 2, y + 2), 3, 0)


def trumpet(o):
    # A brass trumpet stood bell up in its stand: the bell, the loop of tube to one side and the three valves
    # to the other.
    for y in (-5, -1, 3):
        o.m("brass", o.box(-7, y - 1, 0, y + 1), o.cyl(y - 1, y + 1, "y"), 0)
        o.m("brass", o.disc(-7.6, y, 1.5) if o.big else o.box(-8, y - 1, -6, y + 1), 3, 0)
    loop = o.rbox(-1, -8, 9.4, 6.6, 4.6) & ~o.rbox(1.6, -5.4, 6.8, 4, 2.4)
    o.m("brass", loop, o.lit(loop, 0.7))
    o.m("brass", o.box(-1.3, -11, 1.3, 9.5), o.cyl(-1.3, 1.3))
    bell = o.poly(mirrored(spline([(-10.5, -22.8), (-6.5, -20.6), (-3, -16), (-1.3, -9.5)], False, 6)))
    o.m("brass", bell, o.bands(o.X, [(-4.5, 2), (-1.5, 3), (0.2, 4), (4.5, 2)], 1))
    o.m("brass", o.box(-10.5, -23, 10.5, -21.6), o.bands(o.X, [(2, 3)], 2), 0)
    stand = o.poly([(-6.5, 12), (-2.4, 7), (2.4, 7), (6.5, 12)])
    o.m("iron", stand, o.lit(stand, 0.8, 3))


TROPHIES = [
    ("THE CHROME PISTON", piston), ("THE PACIFIC CUP", pacific), ("THE SUMMIT SHIELD", summit), ("THE LUCKY HORSESHOE", horseshoe),
    ("THE DESERT STAR", desert), ("THE BRANDING IRON", branding), ("THE PRAIRIE BELL", prairie), ("THE WEATHER VANE", vane),
    ("THE STEEL CRANKSHAFT", crankshaft), ("THE OAK CASK", cask), ("THE HARBOR LANTERN", lantern), ("THE KEYSTONE", keystone),
    ("THE DOGWOOD CUP", dogwood), ("THE SILVER GUITAR", guitar), ("THE STARTING LIGHTS", lights), ("THE BRASS TRUMPET", trumpet),
]


# --------------------------------------------------------------------------------------------------- the medals
# A round medal on a short ribbon, keeping inside -10..10 (the big gold one a little more). The empty place is the
# same shape in the dark, its edge broken into dashes.
RIBBON = {"bronze": ("teal", "cream"), "silver": ("blue", "white"), "gold": ("red", "sun")}
METAL = {"bronze": "bronze", "silver": "chrome", "gold": "gold"}
MEDALS = ["none", "bronze", "silver", "gold"]


def medal(g, kind):
    # The small one is laid out on its own so that the disc comes out eight pixels across.
    cy, r = (3.2, 6.8) if g.big else (2, 8)
    strap = g.poly([(-5.5, -10), (5.5, -10), (3.8, -2), (-3.8, -2)]) if g.big else g.box(-5.5, -10, 5.5, -4)
    disc = g.disc(0, cy, r)
    if kind == "none":
        g.p("steel", strap)
        if g.big:
            g.p("night", g.poly([(-4.2, -9), (4.2, -9), (2.9, -2), (-2.9, -2)]), 0)
        else:
            g.p("night", g.box(-3.5, -8, 3.5, -4), 0)
        g.p("night", disc)
        edge = g.ring(0, cy, r, 1.2)
        g.p("slate", edge & g.spokes(0, cy, 0, r + 1, 8, 0.0, 11), 0) if g.big else g.p("steel", edge, 0)
        return
    band, stripe = RIBBON[kind]
    mat = METAL[kind]
    g.p(band, strap)
    g.p(stripe, g.box(-1.3, -11, 1.3, 0), 0, clip=strap)
    if g.big:
        g.p(band + "-", g.box(2.6, -11, 6, 0), 0, clip=strap)
    if kind == "gold" and g.big:
        # Gold alone has rays round its edge.
        g.m(mat, g.disc(0, cy, 6.3) | g.spokes(0, cy, 0, 7.7, 12, 0.3, 15), 2)
        disc = g.disc(0, cy, 6.3)
    g.m(mat, disc, g.lit(disc, 1.0))
    if g.big:
        field = g.disc(0, cy, 4.7 if kind == "gold" else 5.0)
        g.m(mat, field, 4 - g.lit(field, 1.0), 0)
    if kind == "silver":
        g.m(mat, g.star(0, cy + 0.2, 3.9, 1.7) if g.big else g.box(-2, 2, 2, 6), 4, 0)
    elif kind == "gold":
        g.p("cream", g.star(0, cy + 0.3, 3.9, 1.7) if g.big else g.star(0, cy + 0.2, 4.4, 2.2), 0)


# ------------------------------------------------------------------------------------------------------ output
def trophy(n, fn):
    g = G(n, 48, 1.0 if n == TROPHY[0] else 0.5)
    plinth(g)
    fn(g if g.big else g.at(0, 2))
    return g.finish()


def award(n, kind):
    g = G(n, 24, 1.0 if n == MEDAL[0] else 0.0)
    medal(g, kind)
    return g.finish()


def main():
    tb, ts = TROPHY
    mb, ms = MEDAL
    sheet = np.zeros((tb + ts + mb + ms, len(TROPHIES) * tb, 4), np.uint8)
    for i, (name, fn) in enumerate(TROPHIES):
        for size, top in ((tb, 0), (ts, tb)):
            img, clipped = trophy(size, fn)
            sheet[top:top + size, i * size:(i + 1) * size] = img
            if clipped:
                print(f"{name} reaches the edge of its cell at {size}")
    for j, kind in enumerate(MEDALS):
        for size, top in ((mb, tb + ts), (ms, tb + ts + mb)):
            img, clipped = award(size, kind)
            sheet[top:top + size, j * size:(j + 1) * size] = img
            if clipped:
                print(f"the {kind} medal reaches the edge of its cell at {size}")
    ASSETS.mkdir(parents=True, exist_ok=True)
    out = Image.fromarray(sheet, "RGBA")
    out.save(ASSETS / "gridiron_honours.png")
    names = ", ".join(f'"{name}"' for name, _ in TROPHIES)
    kinds = ", ".join(f'"{k}"' for k in MEDALS)
    write_lua(ASSETS / "gridiron_honours.lua", "-- Generated by pixel-art/gridiron/honours.py\n"
              "return {\n"
              f"  trophy = {{ n = {len(TROPHIES)}, big = {tb}, small = {ts}, bigY = 0, smallY = {tb}, names = {{ {names} }} }},\n"
              f"  medal = {{ n = {len(MEDALS)}, big = {mb}, small = {ms}, bigY = {tb + ts}, smallY = {tb + ts + mb}, names = {{ {kinds} }} }},\n"
              "}\n")

    # The preview: the sheet four times over on the dark of a panel, each piece named, and the sheet at its own
    # size on three backgrounds in the space beside the medals.
    k, head = 4, 18
    font = ImageFont.load_default()
    prev = Image.new("RGBA", (out.width * k, head + out.height * k), (26, 28, 44, 255))
    prev.alpha_composite(out.resize((out.width * k, out.height * k), Image.NEAREST), (0, head))
    d = ImageDraw.Draw(prev)
    for i, (name, _) in enumerate(TROPHIES):
        d.text((i * tb * k + 4, 4), f"{i + 1} {name}", font=font, fill=(244, 244, 244, 255))
    d.text((len(MEDALS) * mb * k + 12, head + (tb + ts) * k + 4), "medals 24: " + ", ".join(MEDALS), font=font, fill=(244, 244, 244, 255))
    d.text((len(MEDALS) * mb * k + 12, head + (tb + ts + mb) * k + 4), "medals 12", font=font, fill=(244, 244, 244, 255))
    x = 716
    for label, colour in (("x1 on a panel", (51, 60, 87, 255)), ("x1 on cream", (246, 231, 193, 255)), ("x1 on the field", (56, 140, 80, 255))):
        y = head + (tb + ts) * k + 22
        d.text((x, y - 14), label, font=font, fill=(244, 244, 244, 255))
        Image.Image.paste(prev, Image.new("RGBA", (out.width + 8, out.height + 8), colour), (x, y))
        prev.alpha_composite(out, (x + 4, y + 4))
        x += out.width + 16
    prev.save(HERE / "honours_preview.png")


main()
