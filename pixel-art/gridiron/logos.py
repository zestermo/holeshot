import copy
import math
import sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

# Club emblems for Gridiron Dynasty: one for each of the 32 clubs, one for the league and one for each conference
# (1 to 35), then 16 spares a founded club can wear (36 to 51): the nine emblems clubs used to wear and seven more
# animals.
# Every emblem is a small illustration described in shapes on a -1..1 square, painted in layers with a key line
# round each one, and rasterised once for every size the game uses (96, 48, 32 and 16 pixels), so no size is a
# scaled copy of another. The small sizes leave out the detail the big ones carry.
# Run: python pixel-art/gridiron/logos.py           (writes assets/gridiron_logos.png and .lua, and a preview here)
#      python pixel-art/gridiron/logos.py PDX OWLS  (draws only those, on a working sheet here, and writes no assets)
HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "holeshotgames" / "app" / "assets"
SIZES = (96, 48, 32, 16)
COLS = 18
# Samples taken across each pixel, the share of the square the artwork fills, the width of a key line and the
# width of the outline and of the pale rim outside it, all by size.
SS = {96: 3, 48: 4, 32: 4, 16: 6}
FIT = {96: 0.9, 48: 0.9, 32: 0.92, 16: 0.86}
KEY = {96: 1.5, 48: 1.0, 32: 0.85, 16: 0.0}
EDGE = {96: 2, 48: 1, 32: 1, 16: 1}
RIM = {96: 2, 48: 1, 32: 0, 16: 0}

PAL = {
    "black": "#0e0f17", "night": "#1a1c2c", "steel": "#333c57", "slate": "#566c86", "silver": "#94b0c2", "white": "#f4f4f4",
    "plum": "#5d275d", "wine": "#b13e53", "red": "#e43b44", "coral": "#ef7d57", "sun": "#ffcd75", "gold": "#e6b422",
    "lime": "#a7f070", "green": "#38b764", "teal": "#257179", "navy": "#29366f", "blue": "#3b5dc9", "sky": "#41a6f6",
    "ice": "#73eff7", "pink": "#f5a0b4", "purple": "#8f4aa8", "brown": "#8a5a3b", "bark": "#5a3a28", "cream": "#f6e7c1",
}
INK = (14, 15, 23)
WHITE = (244, 244, 244)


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


class G:
    """One emblem at one size: a grid of sample points in -1..1, the shapes that can be laid on it and the layers
    painted so far. big, mid and small say how much detail the size can carry."""

    def __init__(self, n, team=None):
        self.n, self.ss = n, SS[n]
        N = n * self.ss
        ys, xs = np.mgrid[0:N, 0:N]
        self.X = ((xs + 0.5) / N * 2 - 1) / FIT[n]
        self.Y = ((ys + 0.5) / N * 2 - 1) / FIT[n]
        self.px = 2 / n / FIT[n]
        self.idx = np.zeros((N, N), np.uint8)
        self.table = [None, INK]
        self.names = {"K": 1}
        self.team = team or ("night", "white")
        self.big, self.mid, self.small = n >= 48, n >= 32, n < 32
        self.huge = n >= 96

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

    def wedge(self, cx, cy, r, a0, a1):
        ang = np.degrees(np.arctan2(self.Y - cy, self.X - cx)) % 360
        return self.disc(cx, cy, r) & (((ang - a0) % 360) <= (a1 - a0))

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

    # -- paint
    def col(self, name):
        if name not in self.names:
            base, k = name, 0
            while base[-1] in "+-":
                k += 1 if base[-1] == "+" else -1
                base = base[:-1]
            base = {"A": self.team[0], "B": self.team[1], "W": "white", "C": "cream"}.get(base, base)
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

    def p(self, color, mask, line=1.0, clip=None):
        """Paints a layer with a key line round it. line scales the line (0 for none); clip keeps it inside a mask."""
        if clip is not None:
            mask = mask & clip
        lw = KEY[self.n] * line
        if lw > 0:
            edge = self.grow(mask, lw)
            if clip is not None:
                edge &= clip
            self.idx[edge] = 1
        self.idx[mask] = self.col(color)

    def cut(self, mask):
        self.idx[mask] = 0

    def filled(self):
        return self.idx > 0

    # -- the finished pixels
    def finish(self, rim=WHITE):
        n, ss = self.n, self.ss
        counts = np.zeros((len(self.table), n, n), np.float32)
        for i in range(len(self.table)):
            counts[i] = (self.idx == i).reshape(n, ss, n, ss).sum(axis=(1, 3))
        counts[1] *= 1.45  # a key line keeps its pixel against the colours either side of it
        small = counts.argmax(axis=0)
        solid = small > 0
        edge = solid
        for k in range(EDGE[n]):
            edge = dilate(edge, diag=(k == 0 and EDGE[n] > 1))
        out = np.zeros((n, n, 4), np.uint8)
        if RIM[n]:
            halo = edge
            for k in range(RIM[n]):
                halo = dilate(halo, diag=(k == 0 and RIM[n] > 1))
            out[halo] = (*rim, 255)
        out[edge] = (*INK, 255)
        for i in range(2, len(self.table)):
            m = small == i
            c = self.table[i]
            out[m] = (*c, 255)
            if n >= 32:
                lit = m & ~shift(m, 1, 1) & shift(m, -1, -1)
                out[lit] = (*mix(c, WHITE, 0.4), 255)
            if n >= 48:
                dim = m & ~shift(m, -1, -1) & shift(m, 1, 1)
                out[dim] = (*mix(c, INK, 0.28), 255)
        out[small == 1] = (*INK, 255)
        return out


def shift(m, dx, dy):
    out = np.zeros_like(m)
    h, w = m.shape
    xs0, xs1 = max(0, dx), min(w, w + dx)
    ys0, ys1 = max(0, dy), min(h, h + dy)
    out[ys0:ys1, xs0:xs1] = m[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx]
    return out


def dilate(m, diag=False):
    out = m | shift(m, 1, 0) | shift(m, -1, 0) | shift(m, 0, 1) | shift(m, 0, -1)
    if diag:
        out |= shift(m, 1, 1) | shift(m, -1, -1) | shift(m, 1, -1) | shift(m, -1, 1)
    return out


def ray(cx, cy, r, deg):
    a = math.radians(deg)
    return (cx + math.cos(a) * r, cy + math.sin(a) * r)


# ------------------------------------------------------------------------------------------------- the emblems
# Each paints its layers on g, back to front. "A" is the club's shirt colour and "B" its helmet colour; a + or -
# after a colour lightens or darkens it.

# ---- marks
MARKS = {}


def mark(key):
    def wrap(fn):
        MARKS[key] = fn
        return fn
    return wrap


def shield(g, s=1.0):
    v = g.at(0, 0, s) if s != 1 else g
    top = (v.Y >= -0.9) & (v.Y <= 0.05) & (np.abs(v.X) <= 0.84)
    return top | ((v.Y > 0.05) & (np.abs(v.X) <= 0.84 - np.clip(v.Y - 0.05, 0, 2) ** 1.6 * 0.95))


@mark("PDX")
def burnouts(g):
    # A drag slick lighting up, and the smoke rolling off it.
    g.p("A", g.disc(0, 0.04, 0.9))
    if g.mid:
        g.p("A-", g.ring(0, 0.04, 0.8, 0.07), 0)
    smoke = (g.disc(-0.6, 0.46, 0.3) | g.disc(-0.8, 0.1, 0.24) | g.disc(-0.58, -0.3, 0.34) | g.disc(-0.16, -0.64, 0.32)
             | g.disc(0.32, -0.74, 0.22) | g.disc(-0.34, 0.08, 0.42))
    g.p("W", smoke)
    if g.mid:
        g.p("silver", g.disc(-0.5, 0.6, 0.2) | g.disc(-0.7, 0.2, 0.14) | g.disc(-0.42, -0.16, 0.22) | g.disc(-0.02, -0.5, 0.2), 0, clip=smoke)
    cx, cy = 0.24, 0.26
    g.p("night", g.disc(cx, cy, 0.58))
    if g.mid:
        g.p("steel", g.arc(cx, cy, 0.51, 0.08, 185, 285), 0)
    g.p("B", g.disc(cx, cy, 0.34), 0.8)
    holes = g.disc(cx, cy, 0.08 if g.mid else 0.13)
    if g.mid:
        for k in range(5):
            holes |= g.disc(*ray(cx, cy, 0.2, -90 + k * 72), 0.07)
    g.p("night", holes, 0)


@mark("SEA")
def squalls(g):
    # A storm cloud over the sound, throwing a bolt.
    shield = g.poly([(-0.78, -0.5), (0.78, -0.5), (0.78, 0.22), (0, 0.98), (-0.78, 0.22)])
    g.p("A", shield)
    if g.mid:
        rain = g.none()
        for x in (-0.5, -0.24, 0.5, 0.68):
            rain |= g.seg((x, 0.14), (x - 0.1, 0.42), 0.05)
        g.p("ice", rain, 0, clip=shield)
    g.p("sun", g.poly([(0.14, -0.1), (-0.3, 0.44), (-0.02, 0.44), (-0.2, 0.94), (0.4, 0.2), (0.1, 0.2), (0.38, -0.1)]))
    cloud = (g.disc(-0.52, -0.3, 0.34) | g.disc(-0.1, -0.5, 0.42) | g.disc(0.42, -0.36, 0.38) | g.disc(0.74, -0.12, 0.22)
             | g.disc(-0.78, -0.1, 0.2) | g.rbox(-0.96, -0.3, 0.96, 0.1, 0.19))
    g.p("B", cloud)
    g.p("W", g.disc(-0.52, -0.4, 0.22) | g.disc(-0.1, -0.62, 0.28) | g.disc(0.42, -0.48, 0.24), 0, clip=cloud)
    if g.mid:
        g.p("slate", g.box(-1, -0.04, 1, 0.2), 0, clip=cloud)


@mark("SWELLS")
def swells(g):
    # A wave standing up and curling under the afternoon sun.
    back = g.disc(0, 0, 0.92)
    g.p("A", back)
    g.p("sun", g.disc(0.46, -0.42, 0.25), 0.8)
    c = (-0.12, 0.16)
    body = (g.disc(c[0], c[1], 0.76) & ~g.disc(0.26, 0.28, 0.5) & (g.Y < 0.5)) | g.box(-1, 0.44, 1, 1)
    g.p("blue", body, clip=back)
    if g.mid:
        g.p("navy", g.arc(0.26, 0.28, 0.6, 0.1, 160, 290), 0, clip=body & back)
    foam = g.arc(c[0], c[1], 0.8, 0.13, 195, 350) | g.disc(*ray(c[0], c[1], 0.62, 356), 0.15)
    for a in (205, 232, 259, 286, 313, 338):
        foam |= g.disc(*ray(c[0], c[1], 0.74, a), 0.115)
    g.p("C", foam)
    if g.mid:
        g.p("W", g.curve([(-0.9, 0.6), (-0.5, 0.54), (-0.1, 0.62), (0.3, 0.54), (0.9, 0.62)], 0.07), 0, clip=back)


@mark("MARQUEE")
def marquee(g):
    # A theatre sign on opening night: a star in a ring of bulbs.
    if g.mid:
        g.p("sun", g.star(-0.78, -0.66, 0.2, 0.06, 4) | g.star(0.8, -0.6, 0.16, 0.05, 4) | g.star(0.84, 0.8, 0.13, 0.04, 4) | g.star(-0.84, 0.74, 0.15, 0.045, 4), 0.7)
    g.p("B", g.disc(0, 0.14, 0.8))
    g.p("A", g.disc(0, 0.14, 0.64), 0.8)
    if g.mid:
        bulbs = g.none()
        for k in range(12):
            bulbs |= g.disc(*ray(0, 0.14, 0.72, k * 30 + 15), 0.05)
        g.p("W", bulbs, 0)
    g.p("B", g.star(0, 0.16, 0.56, 0.23))
    if g.big:
        g.p("sun", g.star(0, 0.16, 0.3, 0.125), 0)


@mark("PROSPECTORS")
def prospectors(g):
    # Pick and shovel crossed under the front range, and what they came for.
    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    g.p("A-", g.poly([(-0.92, 0.34), (-0.42, -0.5), (-0.12, -0.04), (0.25, -0.7), (0.92, 0.34)]), 0.7, clip=back)
    snow = (g.poly([(-0.42, -0.5), (-0.58, -0.22), (-0.46, -0.3), (-0.38, -0.2), (-0.28, -0.3)])
            | g.poly([(0.25, -0.7), (0.05, -0.36), (0.18, -0.44), (0.28, -0.32), (0.42, -0.44)]))
    g.p("W", snow, 0, clip=back)
    g.p("C", g.seg((0.72, 0.8), (-0.36, -0.28), 0.12))
    v = g.at(-0.46, -0.38, 1, -45)
    g.p("silver", v.poly([(-0.17, 0.14), (0.17, 0.14), (0.18, -0.12), (0, -0.34), (-0.18, -0.12)]))
    g.p("C", g.seg((-0.72, 0.8), (0.48, -0.4), 0.12))
    g.p("silver", g.curve([(0.52, -0.5), (0.3, -0.6), (0.04, -0.56)], 0.2, 0.05) | g.curve([(0.52, -0.5), (0.72, -0.34), (0.8, -0.04)], 0.2, 0.05))
    g.p("B", g.poly([(-0.2, 0.5), (-0.06, 0.34), (0.16, 0.38), (0.26, 0.56), (0.1, 0.74), (-0.14, 0.7)]))
    if g.big:
        g.p("sun", g.poly([(-0.1, 0.48), (0.02, 0.4), (0.12, 0.46), (0.0, 0.54)]), 0)


@mark("SLC")
def stampede(g):
    # A bull with his head down.
    g.p("C", g.both(lambda v: v.curve([(-0.3, -0.34), (-0.68, -0.36), (-0.92, -0.6), (-0.84, -0.96)], 0.28, 0.05)))
    g.p("A-", g.both(lambda v: v.blob([(-0.36, -0.2), (-0.72, -0.14), (-0.86, 0.04), (-0.5, 0.08)])))
    head = g.blob([(0, -0.56), (0.42, -0.44), (0.52, -0.05), (0.36, 0.36), (0.32, 0.74), (0, 0.94), (-0.32, 0.74), (-0.36, 0.36), (-0.52, -0.05), (-0.42, -0.44)])
    g.p("A", head)
    if g.mid:
        g.p("A-", g.poly([(-0.22, -0.56), (0, -0.2), (0.22, -0.56)]), 0, clip=head)
    g.p("B", g.oval(0, 0.64, 0.36, 0.3), 0.8, clip=g.grow(head, 0))
    g.p("K", g.both(lambda v: v.oval(-0.15, 0.64, 0.07, 0.1, 20)), 0)
    g.p("W", g.both(lambda v: v.poly([(-0.4, -0.1), (-0.12, 0.06), (-0.14, 0.2), (-0.38, 0.1)])), 0.7)
    if g.mid:
        g.p("K", g.both(lambda v: v.disc(-0.24, 0.08, 0.055)), 0)
        g.p("K", g.both(lambda v: v.seg((-0.46, -0.18), (-0.08, 0.04), 0.09)), 0)
    if g.big:
        g.p("gold", g.arc(0, 0.84, 0.17, 0.06, 15, 165), 0.6)


@mark("BOI")
def bighorns(g):
    # A ram in profile, all horn.
    head = g.blob([(-0.1, -0.58), (0.32, -0.52), (0.62, -0.2), (0.9, 0.3), (0.88, 0.54), (0.64, 0.62), (0.38, 0.44), (0.22, 0.62),
                   (0.12, 0.96), (-0.46, 0.96), (-0.52, 0.3), (-0.42, -0.2)])
    g.p("A", head)
    g.p("A+", g.oval(0.8, 0.46, 0.2, 0.17), 0, clip=head)
    g.p("K", g.oval(0.84, 0.4, 0.05, 0.035, 30), 0)
    if g.mid:
        g.p("K", g.seg((0.66, 0.54), (0.84, 0.54), 0.04), 0)
        g.p("A-", g.blob([(0.02, -0.3), (0.2, -0.44), (0.3, -0.3), (0.14, -0.2)]), 0.7)
    g.p("W", g.poly([(0.22, -0.16), (0.5, -0.04), (0.44, 0.08), (0.24, 0.0)]), 0.7)
    if g.mid:
        g.p("K", g.disc(0.38, -0.02, 0.05), 0)
        g.p("K", g.seg((0.16, -0.24), (0.54, -0.08), 0.08), 0)
    c = (-0.34, -0.06)
    pts = [ray(c[0], c[1], 0.72 - 0.58 * t, -52 - 500 * t) for t in np.linspace(0, 1, 16)]
    horn = g.curve(pts, 0.36, 0.1, per=5)
    g.p("B", horn)
    if g.big:
        ridges = g.none()
        for i in range(1, 13):
            t = i / 14
            a, r = -52 - 500 * t, 0.72 - 0.58 * t
            ridges |= g.seg(ray(c[0], c[1], r - 0.2, a), ray(c[0], c[1], r + 0.2, a), 0.03)
        g.p("B-", ridges, 0, clip=horn)


@mark("LVG")
def jackpots(g):
    # A lucky seven on the diamond.
    g.p("B", g.poly([(0, -0.98), (0.82, 0), (0, 0.98), (-0.82, 0)]))
    g.p("A", g.poly([(0, -0.8), (0.67, 0), (0, 0.8), (-0.67, 0)]), 0.8)
    g.p("B", g.poly([(-0.36, -0.4), (0.4, -0.4), (0.4, -0.2), (0.08, 0.52), (-0.2, 0.52), (0.12, -0.16), (-0.36, -0.16)]))
    if g.big:
        g.p("W", g.box(-0.3, -0.36, 0.32, -0.31), 0)
    if g.mid:
        g.p("gold", g.star(-0.32, 0.22, 0.16, 0.05, 4) | g.star(0.36, 0.2, 0.11, 0.035, 4) | g.star(0, -0.62, 0.1, 0.03, 4), 0)

@mark("ARI")
def scorpions(g):
    # A scorpion from above, tail cocked.
    g.p("B", g.disc(0, 0, 0.92))
    if g.mid:
        g.p("A-", g.ring(0, 0, 0.84, 0.06), 0)
    if g.mid:
        legs = g.none()
        for y, dx in ((0.14, 0.52), (0.3, 0.5), (0.46, 0.42)):
            legs |= g.both(lambda v: v.seg((-0.1, y), (-dx, y + 0.02), 0.06) | v.seg((-dx, y + 0.02), (-dx - 0.1, y + 0.2), 0.06))
        g.p("A", legs, 0.6)
    g.p("A", g.both(lambda v: v.curve([(-0.14, 0.06), (-0.46, -0.04), (-0.54, -0.34)], 0.13)))
    claw = g.both(lambda v: v.oval(-0.54, -0.54, 0.17, 0.25, -12))
    g.p("A", claw)
    g.p("B", g.both(lambda v: v.poly([(-0.56, -0.86), (-0.5, -0.5), (-0.42, -0.84)])), 0)
    tail = [(0.0, 0.7), (0.24, 0.86), (0.56, 0.78), (0.76, 0.5), (0.78, 0.16), (0.62, -0.08)]
    s = spline(tail, False, 6)
    for i in range(0, len(s), 5):
        g.p("A", g.disc(s[i][0], s[i][1], 0.135 - 0.012 * (i / 5)), 0.8)
    g.p("A", g.poly([(0.74, -0.06), (0.5, -0.14), (0.3, 0.14), (0.56, 0.06)]))
    g.p("A", g.oval(0, 0.48, 0.22, 0.26))
    g.p("A", g.oval(0, 0.16, 0.27, 0.25))
    if g.mid:
        g.p("A-", g.box(-0.3, 0.44, 0.3, 0.49) | g.box(-0.3, 0.58, 0.3, 0.63), 0, clip=g.oval(0, 0.48, 0.22, 0.26))
        g.p("W", g.both(lambda v: v.disc(-0.1, 0.04, 0.045)), 0)


@mark("DAL")
def wranglers(g):
    # A boot and spur inside a loop of rope.
    g.p("C", g.disc(0, 0, 0.92))
    if g.big:
        twist = g.none()
        for k in range(24):
            twist |= g.seg(ray(0, 0, 0.76, k * 15), ray(0, 0, 0.93, k * 15 + 9), 0.035)
        g.p("brown", twist, 0)
    g.p("A", g.disc(0, 0, 0.76), 0.8)
    g.p("sun", g.seg((-0.4, 0.42), (-0.66, 0.48), 0.07), 0.7)
    g.p("sun", g.star(-0.72, 0.5, 0.16, 0.07, 6), 0.7)
    boot = g.blob([(-0.38, -0.74), (-0.12, -0.6), (0.16, -0.76), (0.2, -0.3), (0.18, 0.04), (0.5, 0.22), (0.8, 0.4), (0.84, 0.56), (0.3, 0.58),
                   (0.02, 0.5), (-0.04, 0.72), (-0.44, 0.72), (-0.46, 0.3), (-0.44, -0.2)])
    g.p("B", boot)
    g.p("bark", g.box(-0.5, 0.5, -0.02, 0.8) | g.box(-0.02, 0.5, 1, 0.62), 0, clip=boot)
    if g.mid:
        stitch = g.none()
        for dy in (0.0, 0.2):
            stitch |= g.seg((-0.3, -0.44 + dy), (-0.11, -0.24 + dy), 0.05) | g.seg((-0.11, -0.24 + dy), (0.08, -0.44 + dy), 0.05)
        g.p("A", stitch | g.curve([(0.44, 0.5), (0.5, 0.36), (0.42, 0.2)], 0.045), 0, clip=boot)
        g.p("W", g.curve([(-0.44, 0.04), (-0.1, 0.1), (0.18, 0.02)], 0.05), 0, clip=boot)


@mark("HOU")
def gushers(g):
    # A derrick coming in: oil over the crown block.
    back = g.disc(0, 0.06, 0.88)
    g.p("B", back)
    if g.mid:
        g.p("sun", g.disc(0, 0.06, 0.66), 0)
    g.p("A", g.box(-1, 0.64, 1, 1), 0.7, clip=back)
    frame = g.both(lambda v: v.seg((-0.4, 0.68), (-0.08, -0.42), 0.09))
    frame |= g.box(-0.36, 0.38, 0.36, 0.45) | g.box(-0.26, 0.08, 0.26, 0.15) | g.box(-0.16, -0.2, 0.16, -0.13)
    if g.mid:
        frame |= g.seg((-0.34, 0.4), (0.24, 0.12), 0.05) | g.seg((0.34, 0.4), (-0.24, 0.12), 0.05)
        frame |= g.seg((-0.24, 0.1), (0.15, -0.16), 0.05) | g.seg((0.24, 0.1), (-0.15, -0.16), 0.05)
    g.p("A", frame, 0.7)
    oil = (g.box(-0.08, -0.8, 0.08, -0.38) | g.disc(0, -0.82, 0.2) | g.disc(-0.28, -0.74, 0.17) | g.disc(0.28, -0.74, 0.17)
           | g.disc(-0.5, -0.56, 0.13) | g.disc(0.5, -0.56, 0.13))
    oil |= g.both(lambda v: v.oval(-0.62, -0.28, 0.07, 0.11) | v.oval(-0.4, -0.3, 0.05, 0.08))
    g.p("night", oil)
    if g.mid:
        g.p("slate", g.arc(0, -0.82, 0.14, 0.05, 190, 280) | g.arc(-0.28, -0.74, 0.11, 0.05, 190, 270), 0)


@mark("DUSTERS")
def dusters(g):
    # A crop duster coming straight at you, low over the mesa.
    g.p("A", g.disc(0, 0, 0.9))
    if g.mid:
        g.p("sun", g.disc(0, 0, 0.72), 0)
    g.p("night", g.both(lambda v: v.seg((-0.14, 0.24), (-0.3, 0.56), 0.06)), 0.6)
    g.p("night", g.both(lambda v: v.disc(-0.32, 0.62, 0.11)), 0.6)
    g.p("B", g.rbox(-0.8, 0.12, 0.8, 0.27, 0.07))
    g.p("B-", g.both(lambda v: v.seg((-0.62, -0.2), (-0.54, 0.14), 0.05)), 0.6)
    g.p("B", g.rbox(-0.98, -0.38, 0.98, -0.2, 0.08))
    g.p("B", g.disc(0, 0, 0.31))
    g.p("silver", g.disc(0, 0, 0.21), 0.7)
    if g.big:
        g.p("slate", g.spokes(0, 0, 0.08, 0.2, 7, 0.45), 0)
    g.p("bark", g.oval(0, 0, 0.065, 0.52, 28), 0.7)
    g.p("W", g.disc(0, 0, 0.07), 0.7)


@mark("KCP")
def pitmasters(g):
    # The fire, and the tools that tend it.
    g.p("silver", g.seg((-0.46, 0.5), (0.56, -0.52), 0.08))
    g.p("silver", g.seg((0.52, -0.46), (0.62, -0.86), 0.06) | g.seg((0.52, -0.46), (0.9, -0.6), 0.06))
    g.p("bark", g.seg((-0.84, 0.88), (-0.48, 0.52), 0.16))
    g.p("silver", g.seg((0.46, 0.5), (-0.5, -0.46), 0.08))
    g.p("silver", g.at(-0.64, -0.62, 1, -45).rbox(-0.18, -0.26, 0.18, 0.2, 0.05))
    g.p("bark", g.seg((0.84, 0.88), (0.48, 0.52), 0.16))
    pts = [(0.02, -0.96), (0.2, -0.5), (0.4, -0.64), (0.58, -0.1), (0.52, 0.4), (0.26, 0.72), (0, 0.8), (-0.28, 0.72), (-0.54, 0.38),
           (-0.56, -0.05), (-0.36, -0.42), (-0.24, -0.2), (-0.14, -0.58)]
    g.p("A", g.blob(pts))
    g.p("coral", g.at(0.0, 0.24, 0.7).blob(pts), 0)
    g.p("B", g.at(0.02, 0.36, 0.46).blob(pts), 0)
    if g.mid:
        g.p("W", g.at(0.02, 0.5, 0.22).blob(pts), 0)


@mark("OKL")
def twisters(g):
    # A funnel on the ground under a yellow sky.
    back = g.disc(0, 0, 0.9)
    g.p("B", back)
    if g.mid:
        g.p("B-", g.box(-1, 0.66, 1, 1), 0, clip=back)
    g.p("C", g.disc(-0.24, 0.82, 0.15) | g.disc(0.08, 0.86, 0.17) | g.disc(0.34, 0.8, 0.12), 0.7)
    bands = [(-0.62, 0.0, 0.86, 0.2), (-0.36, 0.08, 0.64, 0.17), (-0.12, -0.04, 0.47, 0.15), (0.1, 0.07, 0.34, 0.13),
             (0.3, -0.02, 0.24, 0.115), (0.48, 0.07, 0.16, 0.1), (0.64, 0.02, 0.1, 0.09)]
    for i, (cy, cx, rx, ry) in reversed(list(enumerate(bands))):
        g.p("A" if i % 2 == 0 else "A+", g.oval(cx, cy, rx, ry))
    if g.big:
        g.p("night", g.box(-0.66, 0.2, -0.58, 0.27) | g.box(0.56, 0.06, 0.63, 0.12) | g.box(-0.5, 0.48, -0.44, 0.53) | g.box(0.4, 0.52, 0.47, 0.57), 0)


@mark("OMA")
def plainsmen(g):
    # A bison standing against the sunrise.
    sh = shield(g)
    g.p("A", sh)
    g.p("B", g.disc(0.3, -0.26, 0.46), 0.7, clip=sh)
    g.p("A-", g.box(-1, 0.58, 1, 1), 0.7, clip=sh)
    legs = g.box(-0.44, 0.3, -0.3, 0.66) | g.box(-0.22, 0.3, -0.09, 0.66) | g.box(0.44, 0.2, 0.56, 0.66) | g.box(0.6, 0.2, 0.71, 0.62)
    body = g.blob([(-0.82, 0.28), (-0.74, -0.04), (-0.52, -0.4), (-0.2, -0.56), (0.3, -0.28), (0.72, -0.18), (0.8, 0.08), (0.7, 0.34),
                   (0.3, 0.32), (-0.3, 0.44), (-0.6, 0.56), (-0.74, 0.44)])
    g.p("bark", legs | body | g.curve([(0.76, -0.1), (0.9, 0.06), (0.88, 0.34)], 0.06))
    if g.mid:
        g.p("bark-", g.blob([(-0.82, 0.28), (-0.74, -0.04), (-0.52, -0.4), (-0.2, -0.56), (-0.02, -0.2), (-0.14, 0.3), (-0.6, 0.56), (-0.74, 0.44)]), 0, clip=body)
        g.p("W", g.disc(-0.66, 0.1, 0.04), 0)
    g.p("C", g.curve([(-0.56, -0.1), (-0.68, -0.2), (-0.7, -0.36)], 0.1, 0.03), 0.6)


@mark("MIN")
def lumberjacks(g):
    # Two axes crossed over a white pine.
    g.p("A", g.disc(0, 0, 0.9))
    if g.mid:
        g.p("A+", g.ring(0, 0, 0.82, 0.05), 0)
    tree = (g.poly([(0, -0.86), (0.3, -0.42), (-0.3, -0.42)]) | g.poly([(0, -0.62), (0.42, -0.06), (-0.42, -0.06)])
            | g.poly([(0, -0.3), (0.54, 0.34), (-0.54, 0.34)]) | g.box(-0.08, 0.3, 0.08, 0.58))
    g.p("B", tree)
    g.p("sun", g.both(lambda v: v.seg((-0.68, 0.84), (0.42, -0.32), 0.11)))
    head = lambda v: v.at(0.44, -0.36, 1, 45).poly([(-0.1, -0.13), (0.12, -0.17), (0.38, -0.32), (0.45, 0.0), (0.38, 0.32), (0.12, 0.15), (-0.1, 0.13)])
    g.p("silver", g.both(head))
    if g.mid:
        edge = lambda v: v.at(0.44, -0.36, 1, 45).poly([(0.3, -0.28), (0.38, -0.32), (0.45, 0.0), (0.38, 0.32), (0.3, 0.28), (0.36, 0.0)])
        g.p("W", g.both(edge), 0)

@mark("DET")
def motors(g):
    # A piston in a gear.
    g.p("B", g.disc(0, 0, 0.76) | g.spokes(0, 0, 0.6, 0.96, 10, 0.3))
    g.p("A", g.disc(0, 0, 0.6), 0.8)
    g.p("silver", g.seg((0, -0.1), (0, 0.4), 0.15) | g.disc(0, 0.42, 0.17))
    g.p("A", g.disc(0, 0.42, 0.07), 0)
    piston = g.rbox(-0.32, -0.5, 0.32, 0.04, 0.04)
    g.p("W", piston)
    if g.mid:
        g.p("slate", g.box(-0.4, -0.38, 0.4, -0.34) | g.box(-0.4, -0.27, 0.4, -0.23), 0, clip=piston)
        g.p("silver", g.box(-0.4, -0.12, 0.4, 0.1), 0, clip=piston)
        g.p("slate", g.disc(0, -0.05, 0.07), 0)


@mark("CHI")
def foundry(g):
    # Hammer on anvil, and the spark between them.
    hexa = [(0, -0.97), (0.84, -0.485), (0.84, 0.485), (0, 0.97), (-0.84, 0.485), (-0.84, -0.485)]
    g.p("B", g.poly(hexa))
    g.p("A", g.at(0, 0, 0.84).poly(hexa), 0.8)
    anvil = (g.box(-0.42, 0.08, 0.5, 0.28) | g.poly([(-0.42, 0.08), (-0.76, 0.13), (-0.42, 0.26)]) | g.poly([(-0.12, 0.28), (0.26, 0.28), (0.2, 0.46), (-0.06, 0.46)])
             | g.poly([(-0.32, 0.68), (-0.14, 0.46), (0.28, 0.46), (0.46, 0.68)]))
    g.p("silver", anvil)
    if g.mid:
        g.p("W", g.box(-0.42, 0.08, 0.5, 0.12), 0, clip=anvil)
    g.p("C", g.seg((0.2, -0.24), (0.68, -0.72), 0.09))
    g.p("slate", g.at(0.14, -0.18, 1, 45).rbox(-0.27, -0.13, 0.27, 0.14, 0.03))
    g.p("sun", g.star(-0.14, 0.0, 0.3, 0.09, 6))
    if g.mid:
        g.p("B", g.disc(-0.5, -0.22, 0.045) | g.disc(-0.36, -0.42, 0.04) | g.disc(-0.02, -0.46, 0.04) | g.disc(-0.56, 0.0, 0.035), 0)
        g.p("W", g.star(-0.14, 0.0, 0.13, 0.05, 6), 0)


@mark("FORGE")
def forge(g):
    # Tongs lifting a white-hot bar out of the fire.
    g.p("B", shield(g))
    sh = shield(g, 0.86)
    g.p("A", sh, 0.8)
    fire = [(-0.6, 0.5), (-0.5, 0.02), (-0.36, 0.26), (-0.22, -0.12), (-0.06, 0.2), (0.1, -0.02), (0.22, 0.26), (0.4, 0.08), (0.5, 0.5), (0, 0.9)]
    g.p("B", g.poly(fire), 0.7, clip=sh)
    g.p("sun", g.at(-0.04, 0.5, 0.6).poly([(x + 0.04, y - 0.5) for x, y in fire]), 0, clip=sh)
    g.p("silver", g.seg((0.92, 0.3), (0.22, -0.36), 0.07) | g.seg((0.74, 0.5), (0.34, -0.5), 0.07))
    bar = g.at(-0.1, -0.42, 1, -18)
    g.p("sun", bar.rbox(-0.5, -0.13, 0.5, 0.13, 0.03))
    if g.mid:
        g.p("W", bar.rbox(-0.4, -0.05, 0.3, 0.04, 0.02), 0)


@mark("MKE")
def mallets(g):
    # A cooper's mallet across the barrel it built.
    g.p("A", g.disc(0, 0, 0.9))
    if g.mid:
        g.p("A-", g.ring(0, 0, 0.82, 0.06), 0)
    barrel = g.oval(-0.14, 0.08, 0.47, 0.72) & g.box(-1, -0.5, 1, 0.66)
    g.p("brown", barrel)
    if g.big:
        g.p("bark", g.oval(-0.14, 0.08, 0.3, 0.72) & ~g.oval(-0.14, 0.08, 0.26, 0.72) | g.oval(-0.14, 0.08, 0.1, 0.72) & ~g.oval(-0.14, 0.08, 0.06, 0.72), 0, clip=barrel)
    g.p("B", g.box(-1, -0.4, 1, -0.3) | g.box(-1, 0.46, 1, 0.56) | g.box(-1, -0.08, 1, 0.0) | g.box(-1, 0.16, 1, 0.24), 0, clip=barrel)
    g.p("C", g.seg((0.84, 0.86), (0.12, -0.3), 0.1))
    head = g.at(0.08, -0.38, 1, -32)
    g.p("bark", head.rbox(-0.32, -0.18, 0.32, 0.18, 0.04))
    if g.mid:
        g.p("B", head.box(-0.26, -0.18, -0.2, 0.18) | head.box(0.2, -0.18, 0.26, 0.18), 0)


@mark("NYS")
def skyline(g):
    # Towers over the harbour at first light.
    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    if g.mid:
        g.p("A+", g.spokes(0, 0.6, 0.1, 2, 12, 0.5, 15) & (g.Y < 0.6), 0, clip=back)
    g.p("silver", g.box(-0.74, 0.02, -0.5, 0.62) | g.box(0.2, -0.14, 0.44, 0.62) | g.poly([(0.2, -0.14), (0.44, -0.32), (0.44, -0.14)]))
    g.p("B", g.box(-0.46, -0.28, -0.2, 0.62) | g.box(0.5, 0.12, 0.72, 0.62) | g.box(-0.5, -0.34, -0.16, -0.28))
    g.p("B", g.box(-0.14, -0.5, 0.14, 0.62) | g.box(-0.09, -0.68, 0.09, -0.5) | g.poly([(-0.04, -0.68), (0.04, -0.68), (0, -0.98)]))
    if g.big:
        win = g.none()
        for x0, x1, y0 in ((-0.4, -0.26, -0.2), (-0.08, 0.08, -0.42), (0.26, 0.38, -0.06), (-0.68, -0.56, 0.1), (0.56, 0.66, 0.2)):
            y = y0
            while y < 0.5:
                win |= g.box(x0, y, x1, y + 0.05)
                y += 0.13
        g.p("A", win, 0)
    g.p("A-", g.box(-1, 0.62, 1, 1), 0.7, clip=back)
    if g.mid:
        g.p("W", g.curve([(-0.6, 0.76), (-0.3, 0.72), (0, 0.78), (0.3, 0.72), (0.6, 0.78)], 0.05), 0, clip=back)


@mark("BOS")
def lanterns(g):
    # A lantern lit in the dark.
    g.p("A", g.disc(0, 0, 0.9))
    g.p("A+", g.disc(0, 0.06, 0.66), 0)
    if g.mid:
        g.p("sun", g.spokes(0, 0.06, 0.54, 0.78, 12, 0.6, 15), 0)
    g.p("B", g.ring(0, -0.72, 0.15, 0.06), 0.7)
    g.p("night", g.poly([(-0.32, -0.42), (0.32, -0.42), (0.14, -0.64), (-0.14, -0.64)]))
    g.p("night", g.poly([(-0.32, -0.42), (0.32, -0.42), (0.4, 0.5), (-0.4, 0.5)]))
    g.p("sun", g.poly([(-0.24, -0.34), (0.24, -0.34), (0.3, 0.42), (-0.3, 0.42)]), 0)
    g.p("coral", g.blob([(0, -0.22), (0.14, 0.06), (0.1, 0.3), (-0.1, 0.3), (-0.14, 0.06)]), 0)
    if g.mid:
        g.p("W", g.blob([(0, 0.0), (0.06, 0.16), (0, 0.28), (-0.06, 0.16)]), 0)
    g.p("night", g.rbox(-0.48, 0.5, 0.48, 0.68, 0.05))
    if g.big:
        g.p("B", g.box(-0.32, -0.45, 0.32, -0.41) | g.box(-0.48, 0.5, 0.48, 0.54), 0)


@mark("PHI")
def keystones(g):
    # The stone that holds the arch, and the bell inside it.
    key = [(-0.92, -0.86), (0.92, -0.86), (0.92, -0.46), (0.72, -0.46), (0.52, 0.92), (-0.52, 0.92), (-0.72, -0.46), (-0.92, -0.46)]
    g.p("B", g.poly(key))
    g.p("A", g.at(0, 0, 0.8).poly(key), 0.8)
    g.p("bark", g.box(-0.13, -0.54, 0.13, -0.4), 0.7)
    g.p("gold", g.blob([(0, -0.44), (0.22, -0.34), (0.27, 0.08), (0.42, 0.36), (0, 0.4), (-0.42, 0.36), (-0.27, 0.08), (-0.22, -0.34)]))
    g.p("gold", g.disc(0, 0.48, 0.09), 0.7)
    if g.mid:
        g.p("sun", g.box(-0.3, 0.2, 0.3, 0.26) | g.oval(-0.08, -0.14, 0.05, 0.18), 0)


@mark("PIT")
def smelters(g):
    # A ladle tipping a heat of steel.
    g.p("B", shield(g))
    sh = shield(g, 0.86)
    g.p("A", sh, 0.8)
    g.p("sun", g.curve([(0.16, -0.34), (0.36, -0.14), (0.4, 0.3), (0.4, 0.62)], 0.16, 0.1), 0.7)
    g.p("sun", g.oval(0.3, 0.64, 0.36, 0.1), 0.7, clip=sh)
    if g.mid:
        g.p("W", g.curve([(0.24, -0.26), (0.38, -0.08), (0.4, 0.3), (0.4, 0.6)], 0.05), 0)
        g.p("B", g.disc(-0.14, 0.5, 0.04) | g.disc(0.02, 0.36, 0.035) | g.disc(0.7, 0.38, 0.035) | g.disc(-0.3, 0.6, 0.03), 0)
    v = g.at(-0.22, -0.3, 1, 35)
    g.p("slate", g.arc(-0.22, -0.4, 0.5, 0.07, 200, 340), 0.7)
    g.p("silver", v.poly([(-0.36, -0.26), (0.36, -0.26), (0.27, 0.28), (-0.27, 0.28)]))
    g.p("sun", v.box(-0.3, -0.26, 0.36, -0.18), 0)
    if g.mid:
        g.p("slate", v.box(-0.4, -0.06, 0.4, 0.02), 0, clip=v.poly([(-0.36, -0.26), (0.36, -0.26), (0.27, 0.28), (-0.27, 0.28)]))
        g.p("slate", v.disc(0, -0.02, 0.07), 0)

@mark("CAR")
def copperheads(g):
    # A copperhead coiled to strike.
    g.p("A", g.disc(0, 0.06, 0.88))
    if g.mid:
        g.p("A-", g.ring(0, 0.06, 0.8, 0.06), 0)
    path = [(-0.66, 0.6), (-0.2, 0.8), (0.4, 0.72), (0.62, 0.38), (0.26, 0.12), (-0.36, 0.14), (-0.7, -0.14), (-0.56, -0.52), (-0.2, -0.64), (0.06, -0.52)]
    body = g.curve(path, 0.1, 0.3)
    g.p("B", body)
    s = spline(path, False, 8)
    marks = g.none()
    for i in range(6, len(s) - 4, 7):
        marks |= g.disc(s[i][0], s[i][1], 0.07 + 0.05 * i / len(s))
    g.p("A-", marks, 0, clip=body)
    head = g.at(0.28, -0.5, 1, -8)
    g.p("B", head.blob([(-0.26, -0.18), (0.08, -0.22), (0.44, -0.08), (0.48, 0.04), (0.1, 0.22), (-0.26, 0.18)]))
    g.p("red", head.seg((0.44, 0.0), (0.58, 0.0), 0.05) | head.seg((0.58, 0.0), (0.68, -0.09), 0.045) | head.seg((0.58, 0.0), (0.68, 0.09), 0.045), 0.6)
    g.p("K", head.oval(0.14, -0.06, 0.08, 0.045, 15), 0)
    if g.big:
        g.p("A-", head.seg((-0.16, 0.0), (0.02, 0.0), 0.08), 0)


@mark("HEATWAVE")
def heatwave(g):
    # The sun in July, and it knows it.
    long, short = g.none(), g.none()
    for k in range(12):
        v = g.at(0, 0, 1, k * 30)
        tongue = v.blob([(-0.16, -0.46), (-0.06, -0.74), (0.08, -0.98 if k % 2 == 0 else -0.84), (0.15, -0.7), (0.16, -0.46)])
        if k % 2 == 0:
            long |= tongue
        else:
            short |= tongue
    g.p("coral", short)
    g.p("A", long)
    g.p("sun", g.disc(0, 0, 0.56))
    if g.mid:
        g.p("gold", g.arc(0, 0, 0.56, 0.08, 20, 160), 0)
    g.p("B", g.both(lambda v: v.rbox(-0.46, -0.22, -0.05, 0.08, 0.09)) | g.box(-0.08, -0.17, 0.08, -0.1) | g.both(lambda v: v.seg((-0.44, -0.14), (-0.56, -0.2), 0.05)), 0.7)
    if g.mid:
        g.p("slate", g.both(lambda v: v.seg((-0.38, -0.02), (-0.26, -0.14), 0.045)), 0)
        g.p("K", g.arc(0, 0.12, 0.26, 0.055, 30, 150), 0)


@mark("TIDES")
def tides(g):
    # A sailfish clearing the water at high tide.
    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    g.p("C", g.disc(-0.42, -0.44, 0.24), 0.7)
    g.p("blue", g.box(-1, 0.5, 1, 1), 0.7, clip=back)
    if g.mid:
        g.p("W", g.curve([(-0.8, 0.62), (-0.4, 0.56), (0, 0.64), (0.4, 0.56), (0.8, 0.64)], 0.06), 0, clip=back)
    g.p("W", g.disc(-0.62, 0.46, 0.1) | g.disc(-0.44, 0.5, 0.12) | g.disc(-0.78, 0.5, 0.07), 0.6)
    g.p("B", g.blob([(0.44, -0.42), (0.36, -0.86), (0.0, -0.98), (-0.36, -0.74), (-0.42, -0.26), (0.0, -0.4)]))
    if g.big:
        rays = g.none()
        for x, y in ((0.26, -0.82), (0.04, -0.9), (-0.18, -0.8), (-0.32, -0.6)):
            rays |= g.seg((0.1, -0.36), (x, y), 0.03)
        g.p("B-", rays, 0, clip=g.blob([(0.44, -0.42), (0.36, -0.86), (0.0, -0.98), (-0.36, -0.74), (-0.42, -0.26), (0.0, -0.4)]))
    g.p("navy", g.poly([(-0.52, 0.14), (-0.92, -0.1), (-0.76, 0.2), (-0.88, 0.56), (-0.48, 0.26)]))
    g.p("navy", g.curve([(0.5, -0.36), (0.98, -0.68)], 0.1, 0.03))
    body = g.blob([(0.66, -0.42), (0.48, -0.46), (0.1, -0.42), (-0.3, -0.2), (-0.56, 0.12), (-0.48, 0.24), (-0.2, 0.04), (0.2, -0.1), (0.5, -0.2), (0.66, -0.32)])
    g.p("navy", body)
    g.p("W", g.blob([(0.56, -0.26), (0.2, -0.14), (-0.2, 0.0), (-0.44, 0.18), (-0.2, 0.06), (0.2, -0.08), (0.5, -0.18)]), 0, clip=body)
    g.p("navy", g.blob([(0.2, -0.12), (0.12, 0.2), (0.0, 0.1), (0.04, -0.08)]), 0.6)
    if g.mid:
        g.p("W", g.disc(0.46, -0.36, 0.045), 0)


@mark("STRINGS")
def strings(g):
    # A flat-top guitar on a pick.
    pick = [(-0.9, -0.62), (0, -0.92), (0.9, -0.62), (0.62, 0.3), (0, 0.98), (-0.62, 0.3)]
    g.p("B", g.blob(pick))
    g.p("A", g.at(0, 0, 0.86).blob(pick), 0.8)
    v = g.at(-0.04, 0.06, 1, 40)
    g.p("bark", v.box(-0.06, -0.78, 0.06, -0.1) | v.rbox(-0.1, -0.98, 0.1, -0.74, 0.03))
    g.p("B", v.disc(0, 0.4, 0.36) | v.disc(0, 0.0, 0.27))
    if g.mid:
        g.p("gold", v.ring(0, 0.4, 0.36, 0.06) | v.ring(0, 0.0, 0.27, 0.06), 0, clip=v.disc(0, 0.4, 0.36) | v.disc(0, 0.0, 0.27))
    g.p("K", v.disc(0, 0.14, 0.1), 0)
    g.p("bark", v.box(-0.13, 0.52, 0.13, 0.58), 0)
    if g.big:
        g.p("W", v.box(-0.035, -0.74, -0.02, 0.54) | v.box(0.02, -0.74, 0.035, 0.54), 0)
        g.p("W", v.disc(-0.1, -0.9, 0.025) | v.disc(0.1, -0.9, 0.025) | v.disc(-0.1, -0.8, 0.025) | v.disc(0.1, -0.8, 0.025), 0)


@mark("IND")
def throttle(g):
    # The needle in the red, between the flags.
    def cloth(v):
        return v.poly([(-0.9, -0.84), (-0.3, -0.94), (-0.22, -0.44), (-0.8, -0.34)])

    g.p("silver", g.both(lambda v: v.seg((-0.52, 0.46), (-0.92, -0.88), 0.06)), 0.7)
    flags = g.both(cloth)
    g.p("W", flags)
    if g.mid:
        u = g.at(0, 0, 1, 8)
        w = g.at(0, 0, 1, -8)
        chk = (cloth(g) & ((np.floor(u.X / 0.15) + np.floor(u.Y / 0.15)) % 2 == 0)) | (cloth(g.at(flip=True)) & ((np.floor(w.X / 0.15) + np.floor(w.Y / 0.15)) % 2 == 0))
        g.p("K", chk, 0)
    c = (0, 0.16)
    g.p("B", g.disc(c[0], c[1], 0.72))
    g.p("night", g.disc(c[0], c[1], 0.59), 0.7)
    g.p("red", g.arc(c[0], c[1], 0.57, 0.12, 318, 392), 0)
    if g.mid:
        ticks = g.none()
        for a in range(150, 320, 28):
            ticks |= g.seg(ray(c[0], c[1], 0.43, a), ray(c[0], c[1], 0.55, a), 0.045)
        g.p("W", ticks, 0)
    g.p("coral", g.seg(c, ray(c[0], c[1], 0.48, -42), 0.08), 0)
    g.p("B", g.disc(c[0], c[1], 0.1), 0.6)


@mark("STL")
def riverboats(g):
    # A sternwheeler coming up the river.
    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    g.p("silver", g.disc(0.12, -0.76, 0.12) | g.disc(-0.1, -0.82, 0.15) | g.disc(-0.36, -0.78, 0.12) | g.disc(-0.56, -0.68, 0.09), 0.7)
    g.p("blue", g.box(-1, 0.5, 1, 1), 0.7, clip=back)
    if g.mid:
        g.p("W", g.curve([(-0.8, 0.68), (-0.4, 0.62), (0, 0.7), (0.4, 0.62), (0.8, 0.7)], 0.05), 0, clip=back)
    g.p("night", g.box(0.16, -0.62, 0.27, -0.1) | g.box(0.34, -0.62, 0.45, -0.1))
    g.p("B", g.box(0.16, -0.54, 0.27, -0.46) | g.box(0.34, -0.54, 0.45, -0.46), 0)
    g.p("W", g.box(-0.1, -0.32, 0.12, -0.12))
    g.p("W", g.box(-0.36, -0.12, 0.52, 0.1))
    g.p("W", g.box(-0.46, 0.1, 0.62, 0.32))
    g.p("W", g.poly([(-0.52, 0.32), (0.84, 0.32), (0.66, 0.54), (-0.46, 0.54)]))
    g.p("B", g.box(-0.4, -0.15, 0.56, -0.1) | g.box(-0.5, 0.07, 0.66, 0.12) | g.box(-0.14, -0.35, 0.16, -0.31), 0)
    if g.big:
        win = g.none()
        for x in np.arange(-0.28, 0.46, 0.15):
            win |= g.box(x, -0.04, x + 0.07, 0.05)
        for x in np.arange(-0.38, 0.56, 0.15):
            win |= g.box(x, 0.17, x + 0.07, 0.27)
        g.p("A", win | g.box(-0.04, -0.26, 0.06, -0.19), 0)
    wheel = g.disc(-0.62, 0.34, 0.3)
    g.p("B", wheel)
    if g.mid:
        spk = g.none()
        for k in range(4):
            spk |= g.seg(ray(-0.62, 0.34, 0.3, k * 45), ray(-0.62, 0.34, 0.3, k * 45 + 180), 0.04)
        g.p("B-", spk | g.ring(-0.62, 0.34, 0.2, 0.04), 0, clip=wheel)
    g.p("W", g.disc(-0.62, 0.34, 0.07), 0)


@mark("BLUESMEN")
def bluesmen(g):
    # A tenor horn on Beale Street after midnight.
    g.p("A", g.disc(0, 0, 0.92))
    g.p("B", g.disc(0, 0, 0.78), 0.8)
    g.p("K", g.seg((-0.5, -0.74), (-0.32, -0.72), 0.07), 0)
    horn = [(-0.34, -0.72), (-0.14, -0.66), (-0.06, -0.4), (-0.04, 0.2), (0.02, 0.52), (0.18, 0.72), (0.42, 0.66), (0.52, 0.4), (0.56, 0.1)]
    g.p("gold", g.curve(horn, 0.08, 0.26))
    g.p("gold", g.oval(0.58, 0.02, 0.24, 0.11, -12))
    g.p("bark", g.oval(0.58, 0.0, 0.16, 0.055, -12), 0)
    if g.mid:
        g.p("sun", g.disc(-0.04, -0.2, 0.05) | g.disc(-0.03, 0.0, 0.05) | g.disc(-0.02, 0.2, 0.055) | g.disc(0.02, 0.4, 0.06), 0)
        g.p("A", g.oval(-0.5, 0.3, 0.1, 0.075, -20) | g.box(-0.43, -0.06, -0.39, 0.3) | g.poly([(-0.43, -0.06), (-0.22, 0.04), (-0.22, 0.16), (-0.43, 0.06)]), 0)
        g.p("A", g.oval(0.42, -0.42, 0.075, 0.055, -20) | g.box(0.46, -0.66, 0.5, -0.42), 0)


@mark("NOL")
def krewe(g):
    # A carnival mask and its plumes.
    leaf = [(0, -0.98), (0.17, -0.66), (0.15, -0.3), (0, -0.1), (-0.15, -0.3), (-0.17, -0.66)]
    for rot, colour in ((-30, "B"), (30, "B"), (0, "gold")):
        v = g.at(0, 0.02, 1, rot)
        g.p(colour, v.blob(leaf))
        if g.mid:
            g.p("K", v.box(-0.012, -0.84, 0.012, -0.2), 0)
    mask = [(0, -0.14), (0.42, -0.3), (0.96, -0.42), (0.88, 0.12), (0.52, 0.46), (0.18, 0.38), (0, 0.16), (-0.18, 0.38), (-0.52, 0.46), (-0.88, 0.12), (-0.96, -0.42), (-0.42, -0.3)]
    g.p("gold", g.blob(mask))
    g.p("A", g.at(0, 0.02, 0.84).blob(mask), 0.7)
    g.p("K", g.both(lambda v: v.oval(-0.44, 0.04, 0.2, 0.11, 14)), 0)
    if g.mid:
        g.p("B", g.poly([(0, -0.16), (0.08, -0.04), (0, 0.08), (-0.08, -0.04)]), 0.6)
        g.p("gold", g.both(lambda v: v.curve([(-0.84, 0.14), (-0.96, 0.44), (-0.8, 0.7), (-0.9, 0.92)], 0.06)), 0.6)


# ---- the animals
@mark("ABQ")
def roadrunners(g):
    # A roadrunner flat out across the mesa, crest up and tail streaming.
    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    if g.mid:
        g.p("A+", g.disc(0, 0, 0.72), 0)
    g.p("A-", g.box(-1, 0.66, 1, 1), 0.7, clip=back)
    if g.mid:
        g.p("C", g.disc(-0.66, 0.62, 0.1) | g.disc(-0.48, 0.66, 0.07) | g.disc(-0.8, 0.54, 0.06), 0.6)
    g.p("B-", g.poly([(-0.26, -0.1), (-0.94, -0.52), (-0.99, -0.36), (-0.8, -0.3), (-0.88, -0.16), (-0.28, 0.16)]))
    legs = (g.seg((0.04, 0.2), (0.32, 0.4), 0.08) | g.seg((0.32, 0.4), (0.24, 0.66), 0.06) | g.seg((0.24, 0.66), (0.44, 0.68), 0.06)
            | g.seg((-0.1, 0.2), (-0.36, 0.42), 0.08) | g.seg((-0.36, 0.42), (-0.62, 0.36), 0.06) | g.seg((-0.62, 0.36), (-0.7, 0.5), 0.06))
    g.p("bark", legs, 0.7)
    g.p("bark", g.poly([(0.7, -0.56), (0.99, -0.45), (0.7, -0.38)]), 0.7)
    g.p("B-", g.poly([(0.54, -0.58), (0.3, -0.94), (0.4, -0.62), (0.12, -0.76), (0.36, -0.46)]), 0.7)
    body = g.oval(-0.04, 0.06, 0.4, 0.23, -12)
    g.p("B", body | g.curve([(0.2, -0.02), (0.4, -0.2), (0.52, -0.42)], 0.24, 0.18) | g.oval(0.56, -0.46, 0.2, 0.15, -10))
    g.p("C", g.oval(0.02, 0.22, 0.36, 0.14, -12), 0, clip=body)
    if g.mid:
        g.p("B-", g.blob([(-0.34, -0.04), (0.04, -0.12), (0.2, 0.0), (-0.08, 0.12), (-0.36, 0.1)]), 0)
        g.p("W", g.disc(0.6, -0.5, 0.07), 0)
        g.p("K", g.disc(0.62, -0.5, 0.035), 0)


@mark("SDG")
def stingrays(g):
    # A stingray gliding over the sand flats, seen from above.
    back = g.disc(0, 0, 0.92)
    g.p("A", back)
    if g.mid:
        g.p("A-", g.ring(0, 0, 0.84, 0.06), 0)
    v = g.at(0.06, -0.06, 1, 28)
    g.p("B-", v.curve([(0, 0.3), (0.05, 0.6), (-0.1, 0.84), (-0.36, 0.98)], 0.11, 0.03))
    wings = v.blob([(0, -0.66), (0.24, -0.42), (0.6, -0.22), (0.92, 0.06), (0.5, 0.2), (0.2, 0.4), (0, 0.46), (-0.2, 0.4), (-0.5, 0.2),
                    (-0.92, 0.06), (-0.6, -0.22), (-0.24, -0.42)])
    g.p("B", wings)
    g.p("B-", v.blob([(0, -0.5), (0.19, -0.2), (0.15, 0.2), (0, 0.42), (-0.15, 0.2), (-0.19, -0.2)]), 0, clip=wings)
    if g.mid:
        g.p("K", v.both(lambda u: u.oval(-0.12, -0.32, 0.05, 0.075)), 0)
    if g.big:
        g.p("W", v.both(lambda u: u.disc(-0.5, 0.02, 0.05) | u.disc(-0.36, -0.12, 0.04) | u.disc(-0.34, 0.14, 0.04) | u.disc(-0.66, 0.04, 0.035)), 0)


@mark("MIA")
def barracudas(g):
    # A barracuda on the hunt: all jaw.
    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    if g.mid:
        g.p("A-", g.ring(0, 0, 0.82, 0.06), 0)
    v = g.at(0.02, 0.02, 0.94, -24)
    g.p("B", v.poly([(-0.6, 0), (-0.98, -0.36), (-0.82, 0), (-0.98, 0.36)])
        | v.poly([(0.16, -0.16), (0.0, -0.46), (-0.14, -0.14)]) | v.poly([(-0.3, -0.14), (-0.44, -0.38), (-0.5, -0.1)])
        | v.poly([(0.1, 0.14), (-0.04, 0.42), (-0.12, 0.12)]) | v.poly([(-0.3, 0.12), (-0.44, 0.34), (-0.5, 0.08)]))
    body = v.blob([(-0.66, -0.07), (-0.3, -0.19), (0.2, -0.21), (0.6, -0.15), (0.94, -0.05), (1.0, 0.06), (0.62, 0.17), (0.2, 0.2),
                   (-0.3, 0.15), (-0.66, 0.07)])
    g.p("silver", body)
    g.p("W", v.blob([(0.44, 0.08), (0.1, 0.03), (-0.66, 0.02), (-0.66, 0.2), (0.3, 0.24)]), 0, clip=body)
    if g.mid:
        bars = g.none()
        for x in (-0.44, -0.26, -0.08, 0.1, 0.28):
            bars |= v.seg((x, -0.24), (x - 0.07, -0.04), 0.06)
        g.p("slate", bars, 0, clip=body)
    g.p("K", v.poly([(0.46, 0.05), (0.97, -0.03), (0.99, 0.08)]), 0)
    if g.big:
        teeth = g.none()
        for x in (0.62, 0.74, 0.86):
            teeth |= v.poly([(x - 0.035, -0.01), (x + 0.035, -0.02), (x, 0.06)]) | v.poly([(x + 0.025, 0.08), (x + 0.095, 0.08), (x + 0.06, 0.01)])
        g.p("W", teeth, 0)
    if g.mid:
        g.p("sun", v.disc(0.56, -0.07, 0.07), 0.6)
        g.p("K", v.disc(0.58, -0.07, 0.035), 0)


@mark("ATL")
def firebirds(g):
    # A bird of flame going up off its own embers.
    g.p("B", g.disc(0, 0.04, 0.8))
    wing = [(-0.06, 0.0), (-0.28, -0.3), (-0.5, -0.96), (-0.66, -0.56), (-0.92, -0.7), (-0.84, -0.3), (-0.99, -0.12), (-0.8, 0.02),
            (-0.62, 0.22), (-0.3, 0.3), (-0.06, 0.3)]
    tongue = [(-0.14, 0.0), (0.14, 0.0), (0.17, 0.32), (0.0, 0.78), (-0.13, 0.4)]

    def spread(v, s):
        return v.at(-0.12 * (1 - s), 0.16 * (1 - s), s).poly(wing)

    def tail(s):
        return g.at(0, 0.2, s).blob(tongue) | g.at(0, 0.2, s * 0.86, 34).blob(tongue) | g.at(0, 0.2, s * 0.86, -34).blob(tongue)

    g.p("A", g.both(lambda v: spread(v, 1)) | tail(1))
    g.p("coral", g.both(lambda v: spread(v, 0.74)) | tail(0.74), 0)
    if g.mid:
        g.p("sun", g.both(lambda v: spread(v, 0.46)) | tail(0.46), 0)
    g.p("coral", g.poly([(0.04, -0.7), (-0.1, -0.98), (-0.04, -0.72), (-0.3, -0.86), (-0.08, -0.6), (-0.3, -0.58), (-0.04, -0.46)]), 0.7)
    g.p("gold", g.poly([(0.2, -0.68), (0.5, -0.58), (0.46, -0.4), (0.38, -0.5), (0.2, -0.46)]), 0.7)
    g.p("sun", g.oval(0, 0.1, 0.18, 0.3) | g.curve([(0, -0.1), (0.02, -0.36), (0.09, -0.5)], 0.22, 0.18) | g.disc(0.1, -0.56, 0.15))
    if g.mid:
        g.p("K", g.disc(0.16, -0.6, 0.04), 0)
    if g.big:
        g.p("gold", g.seg((-0.1, 0.0), (0, 0.08), 0.04) | g.seg((0, 0.08), (0.1, 0.0), 0.04) | g.seg((-0.1, 0.14), (0, 0.22), 0.04) | g.seg((0, 0.22), (0.1, 0.14), 0.04), 0)


@mark("LAX")
def impalas(g):
    # An impala at the top of its leap, horns laid back.
    g.p("A", g.disc(0, 0, 0.9))
    if g.mid:
        g.p("A+", g.ring(0, 0, 0.82, 0.05), 0)
    v = g.at(0.06, 0.12, 0.84, -15)
    g.p("B-", v.curve([(0.36, 0.04), (0.56, 0.26), (0.8, 0.3)], 0.1, 0.05) | v.curve([(-0.46, 0.08), (-0.62, 0.34), (-0.86, 0.42)], 0.12, 0.05), 0.8)
    g.p("C", v.curve([(0.5, -0.5), (0.38, -0.64), (0.44, -0.8), (0.34, -0.92)], 0.07, 0.04)
        | v.curve([(0.6, -0.5), (0.52, -0.66), (0.6, -0.8), (0.52, -0.94)], 0.07, 0.04), 0.8)
    g.p("B-", v.poly([(0.46, -0.44), (0.26, -0.54), (0.44, -0.32)]), 0.8)
    body = v.blob([(-0.56, -0.02), (-0.4, -0.2), (-0.06, -0.2), (0.26, -0.28), (0.44, -0.18), (0.46, 0.0), (0.3, 0.1), (-0.1, 0.1),
                   (-0.4, 0.14), (-0.56, 0.1)])
    near = v.curve([(0.4, 0.0), (0.66, 0.14), (0.92, 0.1)], 0.1, 0.05) | v.curve([(-0.5, 0.04), (-0.74, 0.24), (-0.98, 0.2)], 0.13, 0.05)
    g.p("B", body | near | v.curve([(0.34, -0.14), (0.46, -0.3), (0.54, -0.42)], 0.22, 0.14) | v.oval(0.62, -0.4, 0.17, 0.085, 22))
    g.p("C", v.blob([(-0.5, 0.06), (-0.1, 0.02), (0.3, 0.02), (0.3, 0.14), (-0.1, 0.14), (-0.5, 0.16)]), 0, clip=body)
    g.p("W", v.poly([(-0.54, -0.04), (-0.7, 0.04), (-0.56, 0.08)]), 0.7)
    if g.mid:
        g.p("K", v.disc(0.6, -0.44, 0.035) | v.disc(0.77, -0.34, 0.035) | v.disc(0.92, 0.1, 0.04) | v.disc(-0.98, 0.2, 0.04), 0)


@mark("CLE")
def wolves(g):
    # A wolf with his head back, singing to the moon.
    moon = g.disc(0, -0.02, 0.86)
    g.p("B", moon)
    if g.mid:
        g.p("B+", g.disc(-0.44, -0.44, 0.15) | g.disc(-0.62, -0.02, 0.08) | g.disc(-0.1, -0.68, 0.07), 0)
    v = g.at(-0.1, 0.0, 0.84, -50)
    jaw = v.poly([(0.1, 0.08), (0.3, 0.1), (0.72, 0.34), (0.66, 0.42), (0.24, 0.32), (0.0, 0.36)])
    head = (v.disc(0, 0, 0.34) | v.poly([(0.0, -0.34), (0.32, -0.2), (0.9, -0.14), (0.98, -0.04), (0.9, 0.05), (0.3, 0.1), (0.1, 0.3)]) | jaw
            | v.poly([(0.0, -0.33), (-0.36, -0.52), (-0.32, -0.12)]))
    chest = [(0.14, 0.16), (0.24, 0.4), (0.16, 0.44), (0.32, 0.66), (0.22, 0.7), (0.34, 0.95)]
    wolf = head | g.poly([(-0.1, 0.0)] + chest + [(-0.72, 0.95), (-0.76, 0.84), (-0.54, 0.68), (-0.62, 0.6), (-0.4, 0.44), (-0.48, 0.38), (-0.3, 0.22)]) & moon
    g.p("A", wolf)
    if g.mid:
        g.p("A+", jaw | g.poly([(0.08, 0.1)] + chest + [(0.04, 0.95), (0.02, 0.5), (-0.02, 0.26)]), 0, clip=wolf)
        g.p("A-", v.poly([(-0.08, -0.32), (-0.3, -0.44), (-0.28, -0.18)]), 0)
        g.p("sun", v.poly([(0.08, -0.17), (0.28, -0.13), (0.1, -0.07)]), 0.5)
    g.p("K", v.disc(0.93, -0.04, 0.075), 0)
    if g.big:
        g.p("W", v.poly([(0.72, 0.06), (0.8, 0.05), (0.77, 0.16)]) | v.poly([(0.58, 0.27), (0.66, 0.31), (0.65, 0.19)]), 0)


@mark("DEN")
def cougars(g):
    # A mountain lion, looking straight at you.
    g.p("A", g.disc(0, 0, 0.9))
    if g.mid:
        g.p("A-", g.ring(0, 0, 0.82, 0.06), 0)
    face = g.blob([(0, -0.6), (0.38, -0.56), (0.62, -0.28), (0.64, 0.08), (0.46, 0.42), (0.24, 0.64), (0, 0.72), (-0.24, 0.64), (-0.46, 0.42),
                   (-0.64, 0.08), (-0.62, -0.28), (-0.38, -0.56)])
    g.p("B", g.both(lambda v: v.disc(-0.46, -0.5, 0.21)) | face)
    g.p("A-", g.both(lambda v: v.disc(-0.47, -0.5, 0.11)), 0, clip=~face)
    if g.mid:
        g.p("B-", g.poly([(-0.07, -0.62), (0.07, -0.62), (0, -0.3)]) | g.both(lambda v: v.poly([(-0.27, -0.6), (-0.16, -0.6), (-0.17, -0.36)])), 0, clip=face)
    g.p("K", g.both(lambda v: v.curve([(-0.17, 0.0), (-0.28, 0.14), (-0.36, 0.32)], 0.08, 0.04)), 0)
    g.p("W", g.both(lambda v: v.oval(-0.15, 0.36, 0.21, 0.17)) | g.oval(0, 0.54, 0.16, 0.13), 0.7)
    g.p("wine", g.poly([(-0.14, 0.14), (0.14, 0.14), (0, 0.3)]), 0.7)
    if g.mid:
        g.p("K", g.seg((0, 0.3), (0, 0.42), 0.04) | g.both(lambda v: v.curve([(0, 0.42), (-0.1, 0.48), (-0.2, 0.44)], 0.04)), 0)
    g.p("W", g.both(lambda v: v.poly([(-0.44, -0.2), (-0.14, -0.1), (-0.16, 0.02), (-0.42, -0.06)])), 0.7)
    if g.mid:
        g.p("K", g.both(lambda v: v.disc(-0.27, -0.09, 0.055)), 0)
        g.p("K", g.both(lambda v: v.seg((-0.5, -0.26), (-0.1, -0.12), 0.08)), 0)


@mark("NSH")
def mockingbirds(g):
    # A mockingbird on a branch, singing every song it knows.
    def note(x, y, s):
        v = g.at(x, y, s)
        return v.oval(0, 0, 0.1, 0.075, -20) | v.box(0.06, -0.36, 0.1, 0.0) | v.poly([(0.1, -0.36), (0.28, -0.26), (0.28, -0.14), (0.1, -0.24)])

    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    if g.mid:
        g.p("A+", g.ring(0, 0, 0.82, 0.05), 0)
    g.p("bark", g.curve([(-0.9, 0.72), (-0.3, 0.64), (0.3, 0.66), (0.9, 0.54)], 0.13, 0.09), 0.8, clip=back)
    g.p("slate", g.poly([(-0.3, 0.08), (-0.86, 0.42), (-0.92, 0.6), (-0.72, 0.6), (-0.12, 0.34)]))
    g.p("B", g.seg((-0.06, 0.38), (-0.08, 0.62), 0.06) | g.seg((0.1, 0.36), (0.12, 0.6), 0.06), 0.6)
    g.p("B", g.poly([(0.42, -0.5), (0.82, -0.68), (0.5, -0.36)]) | g.poly([(0.46, -0.36), (0.76, -0.28), (0.4, -0.22)]), 0.7)
    bird = g.oval(-0.04, 0.08, 0.42, 0.3, -38) | g.disc(0.28, -0.36, 0.23)
    g.p("silver", bird)
    g.p("W", g.oval(0.1, 0.14, 0.3, 0.2, -38), 0, clip=bird)
    wing = g.blob([(-0.36, 0.2), (-0.2, -0.1), (0.06, -0.16), (0.08, 0.04), (-0.12, 0.26), (-0.42, 0.34)])
    g.p("slate", wing, 0.7)
    if g.mid:
        g.p("W", g.seg((-0.2, 0.0), (-0.02, 0.1), 0.05) | g.seg((-0.3, 0.12), (-0.14, 0.22), 0.05), 0, clip=wing)
        g.p("K", g.disc(0.34, -0.42, 0.05), 0)
        g.p("B", note(-0.6, -0.2, 1.0) | note(0.56, 0.22, 0.8), 0.6)


@mark("MEM")
def catfish(g):
    # A channel cat down on the river bed, whiskers out.
    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    if g.mid:
        g.p("A-", g.ring(0, 0, 0.82, 0.06), 0)
        g.p("W", g.ring(-0.5, -0.56, 0.07, 0.035) | g.ring(-0.3, -0.7, 0.05, 0.03) | g.ring(-0.5, 0.56, 0.05, 0.03), 0)
    g.p("B+", g.poly([(-0.58, -0.22), (-0.97, -0.54), (-0.82, -0.16), (-0.95, 0.18)]) | g.blob([(-0.14, -0.14), (-0.04, -0.44), (0.1, -0.46), (0.2, -0.16)])
        | g.poly([(-0.56, -0.02), (-0.44, 0.3), (-0.12, 0.24)]) | g.poly([(0.1, 0.3), (-0.04, 0.64), (0.3, 0.38)]))
    body = g.curve([(-0.64, -0.22), (-0.3, -0.04), (0.1, 0.06), (0.3, 0.08)], 0.16, 0.58) | g.oval(0.38, 0.08, 0.43, 0.33)
    g.p("B", body)
    g.p("silver", g.blob([(-0.5, -0.02), (0.0, 0.14), (0.44, 0.2), (0.82, 0.12), (0.7, 0.6), (0.0, 0.6)]), 0, clip=body)
    g.p("K", g.curve([(0.46, 0.2), (0.66, 0.2), (0.81, 0.1)], 0.05), 0)
    g.p("W", g.disc(0.52, -0.02, 0.085), 0)
    if g.mid:
        g.p("K", g.disc(0.54, -0.02, 0.045), 0)
    g.p("C", g.curve([(0.72, -0.02), (0.86, -0.36), (0.62, -0.64)], 0.07, 0.03) | g.curve([(0.76, 0.14), (0.99, 0.3), (0.92, 0.68)], 0.07, 0.03)
        | g.curve([(0.62, 0.32), (0.68, 0.58), (0.56, 0.8)], 0.06, 0.03) | g.curve([(0.46, 0.36), (0.44, 0.58), (0.3, 0.74)], 0.06, 0.03), 0.7)


@mark("OWLS")
def owls(g):
    # A horned owl on its branch, wide awake.
    g.p("bark", g.rbox(-0.92, 0.74, 0.92, 0.9, 0.07))
    body = g.blob([(0, -0.74), (0.44, -0.66), (0.66, -0.3), (0.64, 0.3), (0.4, 0.72), (0, 0.84), (-0.4, 0.72), (-0.64, 0.3), (-0.66, -0.3),
                   (-0.44, -0.66)])
    g.p("A", g.both(lambda v: v.poly([(-0.6, -0.44), (-0.74, -0.98), (-0.18, -0.66)])) | body)
    g.p("A-", g.both(lambda v: v.blob([(-0.56, -0.04), (-0.74, 0.3), (-0.62, 0.72), (-0.42, 0.56), (-0.4, 0.1)])), 0.7)
    belly = g.oval(0, 0.36, 0.36, 0.44)
    g.p("B", belly, 0.7)
    if g.mid:
        marks = g.none()
        for x, y in ((-0.14, 0.2), (0.14, 0.2), (0, 0.36), (-0.14, 0.52), (0.14, 0.52)):
            marks |= g.seg((x - 0.08, y), (x, y + 0.07), 0.05) | g.seg((x, y + 0.07), (x + 0.08, y), 0.05)
        g.p("A", marks, 0, clip=belly)
    g.p("B", g.both(lambda v: v.disc(-0.28, -0.3, 0.31)), 0.7)
    g.p("sun", g.both(lambda v: v.disc(-0.28, -0.3, 0.2)), 0.7)
    g.p("K", g.both(lambda v: v.disc(-0.26, -0.3, 0.11)), 0)
    if g.big:
        g.p("W", g.both(lambda v: v.disc(-0.3, -0.34, 0.04)), 0)
    g.p("A-", g.both(lambda v: v.poly([(-0.72, -0.9), (0.0, -0.5), (0.0, -0.32), (-0.56, -0.58)])), 0.7)
    g.p("coral", g.poly([(-0.1, -0.26), (0.1, -0.26), (0, 0.02)]), 0.7)
    g.p("gold", g.both(lambda v: v.oval(-0.2, 0.8, 0.07, 0.1) | v.oval(-0.34, 0.8, 0.07, 0.1)), 0.6)


@mark("HORNETS")
def hornets(g):
    # A hornet on the comb, in no mood.
    hexa = [(0, -0.97), (0.84, -0.485), (0.84, 0.485), (0, 0.97), (-0.84, 0.485), (-0.84, -0.485)]
    g.p("B", g.poly(hexa))
    g.p("A", g.at(0, 0, 0.84 if g.mid else 0.94).poly(hexa), 0.8)
    v = g.at(0.02, 0.04, 0.86, 32)
    if g.mid:
        g.p("B", v.both(lambda u: u.seg((-0.14, -0.36), (-0.36, -0.5), 0.05) | u.seg((-0.36, -0.5), (-0.4, -0.68), 0.05)), 0.6)
    wings = v.both(lambda u: u.blob([(-0.08, -0.34), (-0.46, -0.3), (-0.84, 0.06), (-0.86, 0.36), (-0.56, 0.3), (-0.1, -0.1)]))
    g.p("W", wings, 0.8)
    if g.mid:
        g.p("ice", v.both(lambda u: u.seg((-0.14, -0.24), (-0.78, 0.26), 0.05) | u.seg((-0.4, -0.06), (-0.56, 0.26), 0.04)), 0, clip=wings)
    g.p("B", v.both(lambda u: u.curve([(-0.08, -0.7), (-0.2, -0.92), (-0.42, -0.98)], 0.06)), 0.6)
    tail = v.blob([(0, 0.0), (0.24, 0.1), (0.3, 0.36), (0.18, 0.64), (0, 0.92), (-0.18, 0.64), (-0.3, 0.36), (-0.24, 0.1)])
    g.p("A+", tail)
    bands = v.box(-1, 0.18, 1, 0.28) | v.box(-1, 0.4, 1, 0.5) | v.box(-1, 0.62, 1, 0.7) | v.box(-1, 0.82, 1, 1)
    g.p("K", bands if g.mid else v.box(-1, 0.26, 1, 0.44) | v.box(-1, 0.66, 1, 1), 0, clip=tail)
    g.p("B", v.oval(0, -0.24, 0.2, 0.22))
    g.p("A+", v.oval(0, -0.56, 0.21, 0.16))
    g.p("K", v.both(lambda u: u.oval(-0.14, -0.58, 0.07, 0.11, -20)), 0)
    if g.mid:
        g.p("steel", v.arc(0, -0.24, 0.15, 0.05, 200, 300), 0)


@mark("SHARKS")
def sharks(g):
    # A shark coming up out of the deep with its mouth open.
    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    if g.mid:
        g.p("A-", g.ring(0, 0, 0.82, 0.06), 0)
        g.p("W", g.ring(0.56, -0.5, 0.07, 0.035) | g.ring(0.7, -0.3, 0.05, 0.03) | g.ring(0.4, -0.66, 0.045, 0.03), 0)
    v = g.at(0.04, 0.04, 0.94, 18, flip=True)
    g.p("B-", v.poly([(0.16, -0.28), (-0.16, -0.8), (-0.32, -0.24)]) | v.poly([(-0.66, -0.08), (-0.98, -0.6), (-0.84, -0.04), (-0.96, 0.3), (-0.68, 0.04)])
        | v.poly([(0.26, 0.16), (0.0, 0.62), (-0.1, 0.18)]) | v.poly([(-0.36, 0.16), (-0.5, 0.36), (-0.54, 0.1)]))
    body = v.blob([(0.94, -0.08), (0.5, -0.3), (0.0, -0.34), (-0.46, -0.2), (-0.74, -0.08), (-0.74, 0.04), (-0.3, 0.2), (0.2, 0.27),
                   (0.56, 0.18), (0.72, 0.06)])
    g.p("B", body)
    g.p("W", v.blob([(0.78, 0.04), (0.3, 0.04), (-0.3, 0.02), (-0.74, -0.02), (-0.3, 0.24), (0.2, 0.3), (0.56, 0.22)]), 0, clip=body)
    g.p("wine", v.poly([(0.38, 0.04), (0.74, 0.0), (0.56, 0.24)]), 0.7)
    if g.big:
        teeth = g.none()
        for k in range(4):
            x = 0.46 + k * 0.075
            teeth |= v.poly([(x - 0.03, 0.035 - k * 0.008), (x + 0.03, 0.03 - k * 0.008), (x, 0.1)])
        g.p("W", teeth, 0)
    if g.mid:
        g.p("K", v.disc(0.6, -0.1, 0.045), 0)
        gills = g.none()
        for x in (0.2, 0.28, 0.36):
            gills |= v.seg((x, -0.12), (x - 0.03, 0.04), 0.035)
        g.p("B-", gills, 0, clip=body)


@mark("ELK")
def elk(g):
    # A bull elk, six points a side.
    def rack(v):
        return (v.curve([(-0.16, -0.36), (-0.44, -0.44), (-0.72, -0.62), (-0.8, -0.96)], 0.15, 0.06)
                | v.curve([(-0.26, -0.4), (-0.2, -0.6), (-0.1, -0.78)], 0.1, 0.05) | v.curve([(-0.46, -0.46), (-0.44, -0.7), (-0.5, -0.94)], 0.1, 0.05)
                | v.curve([(-0.68, -0.58), (-0.86, -0.56), (-0.98, -0.66)], 0.1, 0.05))

    g.p("B", g.both(rack))
    g.p("A-", g.poly([(-0.34, 0.0), (-0.56, 0.4), (-0.52, 0.94), (-0.3, 0.8), (-0.1, 0.98), (0.1, 0.98), (0.3, 0.8), (0.52, 0.94), (0.56, 0.4), (0.34, 0.0)]))
    g.p("A", g.both(lambda v: v.blob([(-0.3, -0.2), (-0.6, -0.26), (-0.9, -0.1), (-0.62, 0.0), (-0.32, -0.04)])))
    head = g.blob([(0, -0.44), (0.26, -0.4), (0.36, -0.12), (0.26, 0.26), (0.24, 0.6), (0.14, 0.8), (0, 0.84), (-0.14, 0.8), (-0.24, 0.6),
                   (-0.26, 0.26), (-0.36, -0.12), (-0.26, -0.4)])
    g.p("A", head)
    if g.mid:
        g.p("A-", g.both(lambda v: v.blob([(-0.4, -0.16), (-0.6, -0.18), (-0.76, -0.1), (-0.6, -0.06)])), 0)
    g.p("A+", g.oval(0, 0.56, 0.25, 0.26), 0, clip=head)
    g.p("K", g.oval(0, 0.74, 0.2, 0.13), 0, clip=head)
    g.p("W", g.both(lambda v: v.poly([(-0.32, -0.16), (-0.12, -0.08), (-0.14, 0.04), (-0.3, -0.02)])), 0.7)
    if g.mid:
        g.p("K", g.both(lambda v: v.disc(-0.21, -0.06, 0.05)), 0)
        g.p("K", g.both(lambda v: v.seg((-0.36, -0.22), (-0.08, -0.1), 0.07)), 0)


@mark("COBRAS")
def cobras(g):
    # A cobra up on its coils with the hood open.
    g.p("A", g.disc(0, 0, 0.9))
    if g.mid:
        g.p("A+", g.ring(0, 0, 0.82, 0.05), 0)
    g.p("B", g.curve([(0.36, 0.68), (0.7, 0.66), (0.86, 0.48), (0.78, 0.28)], 0.14, 0.04))
    g.p("B", g.oval(0, 0.64, 0.6, 0.19))
    g.p("B", g.oval(0, 0.46, 0.44, 0.16))
    hood = g.blob([(0, -0.84), (0.26, -0.76), (0.56, -0.44), (0.58, -0.1), (0.36, 0.16), (0.18, 0.34), (0, 0.4), (-0.18, 0.34), (-0.36, 0.16),
                   (-0.58, -0.1), (-0.56, -0.44), (-0.26, -0.76)])
    g.p("B", hood)
    belly = g.blob([(0, -0.5), (0.2, -0.3), (0.22, 0.0), (0.14, 0.28), (0, 0.4), (-0.14, 0.28), (-0.22, 0.0), (-0.2, -0.3)])
    g.p("C", belly, 0.7, clip=hood)
    if g.mid:
        g.p("K", g.box(-1, -0.14, 1, -0.1) | g.box(-1, 0.0, 1, 0.04) | g.box(-1, 0.14, 1, 0.18) | g.box(-1, 0.27, 1, 0.31), 0, clip=belly & hood)
        g.p("B-", g.both(lambda v: v.oval(-0.39, -0.2, 0.07, 0.17, 12)), 0)
    g.p("red", g.seg((0, -0.44), (0, -0.26), 0.05) | g.both(lambda v: v.seg((0, -0.26), (-0.08, -0.16), 0.045)), 0.6)
    g.p("B", g.blob([(0, -0.92), (0.2, -0.84), (0.25, -0.62), (0.12, -0.44), (0, -0.4), (-0.12, -0.44), (-0.25, -0.62), (-0.2, -0.84)]))
    g.p("sun", g.both(lambda v: v.oval(-0.12, -0.68, 0.07, 0.05, 25)), 0)
    if g.mid:
        g.p("K", g.both(lambda v: v.oval(-0.12, -0.68, 0.02, 0.05)), 0)


@mark("FOXES")
def foxes(g):
    # A fox, all ears and nerve.
    g.p("A", g.both(lambda v: v.poly([(-0.14, -0.36), (-0.6, -0.98), (-0.84, -0.2)])))
    g.p("night", g.both(lambda v: v.poly([(-0.36, -0.42), (-0.59, -0.78), (-0.7, -0.36)])), 0.7)
    head = g.both(lambda v: v.poly([(0.01, -0.46), (0.01, 0.92), (-0.14, 0.84), (-0.36, 0.5), (-0.7, 0.38), (-0.66, 0.22), (-0.98, 0.1), (-0.74, -0.2),
                                    (-0.5, -0.5)]))
    g.p("A", head)
    g.p("B", g.both(lambda v: v.poly([(-0.98, 0.1), (-0.56, 0.0), (-0.26, 0.22), (-0.1, 0.6), (-0.07, 0.9), (-0.14, 0.84), (-0.36, 0.5), (-0.7, 0.38),
                                     (-0.66, 0.22)])), 0.7, clip=head)
    g.p("K", g.oval(0, 0.8, 0.13, 0.1), 0)
    g.p("sun", g.both(lambda v: v.poly([(-0.5, -0.16), (-0.2, -0.04), (-0.22, 0.1), (-0.46, 0.0)])), 0.7)
    if g.mid:
        g.p("K", g.both(lambda v: v.oval(-0.32, -0.03, 0.04, 0.07)), 0)
        g.p("K", g.both(lambda v: v.seg((-0.56, -0.22), (-0.16, -0.08), 0.07)), 0)
    if g.big:
        g.p("A-", g.poly([(-0.08, -0.46), (0.08, -0.46), (0, -0.2)]), 0)


@mark("MUSTANGS")
def mustangs(g):
    # A wild horse with the wind in its mane.
    back = g.disc(0, 0, 0.9)
    g.p("A", back)
    if g.mid:
        g.p("A-", g.ring(0, 0, 0.82, 0.06), 0)
    g.p("W", g.poly([(0.1, -0.74), (0.52, -0.88), (0.4, -0.6), (0.82, -0.58), (0.58, -0.3), (0.97, -0.14), (0.68, 0.0), (0.98, 0.3), (0.72, 0.3),
                     (0.88, 0.62), (0.5, 0.5), (0.3, 0.0), (0.1, -0.4)]))
    horse = (g.blob([(0.08, -0.7), (-0.2, -0.5), (-0.5, -0.06), (-0.68, 0.2), (-0.74, 0.38), (-0.62, 0.52), (-0.44, 0.46), (-0.24, 0.26),
                     (-0.04, 0.22), (0.0, 0.4), (-0.1, 0.7), (-0.16, 1.0), (0.8, 1.0), (0.64, 0.4), (0.46, -0.2), (0.26, -0.6)]) & (back | (g.Y < 0.3))
             | g.poly([(-0.06, -0.6), (0.08, -0.97), (0.24, -0.6)]))
    g.p("B", horse)
    g.p("W", g.poly([(0.0, -0.68), (-0.32, -0.5), (-0.16, -0.46), (-0.3, -0.28), (-0.04, -0.42)]), 0.7)
    if g.mid:
        g.p("B-", g.arc(-0.14, 0.02, 0.24, 0.06, 20, 130), 0, clip=horse)
        g.p("K", g.seg((-0.72, 0.44), (-0.56, 0.4), 0.035), 0)
    g.p("K", g.oval(-0.2, -0.26, 0.06, 0.045) | g.oval(-0.64, 0.32, 0.04, 0.055), 0)

@mark("LEAGUE")
def league(g):
    # The league: the ball under three stars.
    g.p("B", g.disc(0, 0, 0.94))
    g.p("A", g.disc(0, 0, 0.8), 0.8)
    if g.mid:
        g.p("A-", g.box(-1, 0.3, 1, 1), 0, clip=g.disc(0, 0, 0.8))
        g.p("B", g.box(-1, 0.26, 1, 0.31), 0, clip=g.disc(0, 0, 0.8))
    g.p("W", g.star(0, -0.54, 0.17, 0.07) | g.star(-0.42, -0.4, 0.13, 0.055) | g.star(0.42, -0.4, 0.13, 0.055), 0.6)
    v = g.at(0, 0.18, 1, -24)
    ball = v.poly([(-0.62, 0), (-0.4, -0.2), (0, -0.3), (0.4, -0.2), (0.62, 0), (0.4, 0.2), (0, 0.3), (-0.4, 0.2)]) | v.oval(0, 0, 0.5, 0.3)
    g.p("brown", ball)
    g.p("W", v.box(-0.44, -0.4, -0.37, 0.4) | v.box(0.37, -0.4, 0.44, 0.4), 0, clip=ball)
    g.p("W", v.box(-0.2, -0.035, 0.2, 0.035), 0)
    if g.mid:
        lace = g.none()
        for x in (-0.14, -0.05, 0.05, 0.14):
            lace |= v.box(x - 0.018, -0.1, x + 0.018, 0.1)
        g.p("W", lace, 0)


@mark("PACIFIC")
def pacific(g):
    # The Pacific conference: the sun going down into the sea.
    back = g.disc(0, 0, 0.92)
    g.p("A", back)
    g.p("coral", g.spokes(0, 0.18, 0.5, 0.86, 9, 0.5, 10) & (g.Y < 0.18), 0, clip=back)
    g.p("B", g.disc(0, 0.18, 0.46) & (g.Y < 0.2), 0.8)
    g.p("navy", g.box(-1, 0.2, 1, 1), 0.7, clip=back)
    if g.mid:
        g.p("B", g.box(-0.34, 0.3, 0.34, 0.35) | g.box(-0.24, 0.44, 0.24, 0.49) | g.box(-0.14, 0.58, 0.14, 0.63), 0, clip=back)
    g.p("W", g.curve([(-0.9, 0.2), (-0.6, 0.14), (-0.3, 0.22)], 0.07) | g.curve([(0.3, 0.22), (0.6, 0.14), (0.9, 0.2)], 0.07), 0, clip=back)


@mark("ATLANTIC")
def atlantic(g):
    # The Atlantic conference: a light on the point.
    back = g.disc(0, 0, 0.92)
    g.p("A", back)
    g.p("sun", g.poly([(0, -0.5), (-0.98, -0.8), (-0.98, -0.34)]) | g.poly([(0, -0.5), (0.98, -0.8), (0.98, -0.34)]), 0, clip=back)
    g.p("navy", g.box(-1, 0.52, 1, 1), 0.7, clip=back)
    g.p("slate", g.blob([(-0.6, 0.56), (-0.3, 0.36), (0.3, 0.36), (0.62, 0.56), (0, 0.66)]), 0.7, clip=back)
    tower = g.poly([(-0.14, -0.34), (0.14, -0.34), (0.24, 0.42), (-0.24, 0.42)])
    g.p("B", tower)
    g.p("red", g.box(-1, -0.2, 1, -0.02) | g.box(-1, 0.16, 1, 0.34), 0, clip=tower)
    g.p("night", g.box(-0.2, -0.4, 0.2, -0.33) | g.poly([(-0.15, -0.62), (0.15, -0.62), (0, -0.8)]))
    g.p("sun", g.box(-0.12, -0.62, 0.12, -0.4), 0.7)
    if g.mid:
        g.p("W", g.curve([(-0.8, 0.72), (-0.4, 0.66), (0, 0.74), (0.4, 0.66), (0.8, 0.74)], 0.05), 0, clip=back)


# ------------------------------------------------------------------------------------------------------ output
# Order matches gridiron/teams.lua, then the league and the two conferences: an emblem's place here is its id, so
# nothing in this list moves.
TEAMS = [
    ("PDX", "wine", "sun"), ("SEA", "teal", "silver"), ("SDG", "sky", "cream"), ("LAX", "purple", "gold"),
    ("DEN", "brown", "gold"), ("SLC", "red", "white"), ("BOI", "blue", "coral"), ("LVG", "black", "red"),
    ("ARI", "coral", "night"), ("DAL", "navy", "silver"), ("HOU", "steel", "coral"), ("ABQ", "gold", "teal"),
    ("KCP", "red", "gold"), ("OKL", "slate", "sun"), ("OMA", "green", "cream"), ("MIN", "plum", "white"),
    ("DET", "navy", "silver"), ("CHI", "night", "coral"), ("CLE", "bark", "coral"), ("MKE", "green", "gold"),
    ("NYS", "blue", "white"), ("BOS", "wine", "cream"), ("PHI", "teal", "white"), ("PIT", "black", "gold"),
    ("CAR", "brown", "sun"), ("ATL", "red", "night"), ("MIA", "sky", "coral"), ("NSH", "plum", "sun"),
    ("IND", "blue", "gold"), ("STL", "navy", "red"), ("MEM", "sky", "night"), ("NOL", "purple", "green"),
    ("LEAGUE", "navy", "gold"), ("PACIFIC", "teal", "sun"), ("ATLANTIC", "wine", "cream"),
]
# The spares follow, each in the two colours it is offered with: shirt, then helmet. New ones go on the end.
SPARES = [
    ("SWELLS", "sky", "cream"), ("MARQUEE", "purple", "gold"), ("PROSPECTORS", "brown", "gold"), ("DUSTERS", "gold", "teal"),
    ("FORGE", "bark", "coral"), ("HEATWAVE", "red", "night"), ("TIDES", "sky", "coral"), ("STRINGS", "plum", "sun"),
    ("BLUESMEN", "sky", "night"), ("OWLS", "steel", "cream"), ("HORNETS", "gold", "black"), ("SHARKS", "blue", "silver"),
    ("ELK", "bark", "sun"), ("COBRAS", "night", "lime"), ("FOXES", "coral", "white"), ("MUSTANGS", "wine", "silver"),
]
EMBLEMS = TEAMS + SPARES


def render(n, team):
    key, a, b = team
    g = G(n, (a, b))
    MARKS[key](g)
    return g.finish()


def main():
    only = [a.upper() for a in sys.argv[1:]]
    teams = [t for t in EMBLEMS if t[0] in MARKS and (not only or t[0] in only)]
    if only or len(teams) < len(EMBLEMS):
        # A working sheet: the chosen emblems at every size, on the dark of a panel and the green of the field.
        k, cell = 3, 96 * 3 + 16
        cols = min(4, len(teams))
        rows = (len(teams) + cols - 1) // cols
        prev = Image.new("RGBA", (cols * cell, rows * (cell + 60)), (26, 28, 44, 255))
        for i, t in enumerate(teams):
            x, y = (i % cols) * cell, (i // cols) * (cell + 60)
            Image.Image.paste(prev, Image.new("RGBA", (cell, 60), (56, 140, 80, 255)), (x, y + cell))
            prev.alpha_composite(Image.fromarray(render(96, t), "RGBA").resize((96 * k, 96 * k), Image.NEAREST), (x + 8, y + 8))
            ox = x + 4
            for n in (48, 32, 16):
                im = Image.fromarray(render(n, t), "RGBA")
                prev.alpha_composite(im, (ox, y + cell + 4))
                prev.alpha_composite(im.resize((n * 2, n * 2), Image.NEAREST) if n < 48 else im, (ox + n + 4, y + cell + 4))
                ox += n * 3 + 12 if n < 48 else n * 2 + 12
        prev.save(HERE / "logos_work.png")
        return

    n = len(EMBLEMS)
    rows = (n + COLS - 1) // COLS
    sheet = np.zeros((sum(SIZES) * rows, COLS * SIZES[0], 4), np.uint8)
    tops, y = [], 0
    for size in SIZES:
        tops.append(y)
        for i, team in enumerate(EMBLEMS):
            cx, cy = (i % COLS) * size, y + (i // COLS) * size
            sheet[cy:cy + size, cx:cx + size] = render(size, team)
        y += size * rows
    ASSETS.mkdir(parents=True, exist_ok=True)
    Image.fromarray(sheet, "RGBA").save(ASSETS / "gridiron_logos.png")
    sizes = ", ".join(f"[{s}] = {t}" for s, t in zip(SIZES, tops))
    spare = "".join(f'    {{ name = "{key}", jersey = "{a}", helmet = "{b}" }},\n' for key, a, b in SPARES)
    (ASSETS / "gridiron_logos.lua").write_text(
        "-- Generated by pixel-art/gridiron/logos.py\n"
        f"return {{ n = {n}, cols = {COLS}, top = {{ {sizes} }}, league = 33, conf = {{ 34, 35 }},\n"
        f"  spare = {{ first = {len(TEAMS) + 1}, list = {{\n{spare}  }} }} }}\n", encoding="utf-8", newline="\n")

    cols, k = 8, 2
    big = SIZES[0]
    rows = (n + cols - 1) // cols
    cell = big * k + 8
    prev = Image.new("RGBA", (cols * cell, rows * cell + ((n + 17) // 18) * 56), (26, 28, 44, 255))
    out = Image.fromarray(sheet, "RGBA")

    def crop(i, size, top):
        x, y = (i % COLS) * size, top + (i // COLS) * size
        return out.crop((x, y, x + size, y + size))

    for i in range(n):
        prev.alpha_composite(crop(i, big, tops[0]).resize((big * k, big * k), Image.NEAREST), ((i % cols) * cell + 4, (i // cols) * cell + 4))
        prev.alpha_composite(crop(i, 32, tops[2]), ((i % 18) * 40 + 4, rows * cell + (i // 18) * 56 + 2))
        prev.alpha_composite(crop(i, 16, tops[3]), ((i % 18) * 40 + 12, rows * cell + (i // 18) * 56 + 36))
    prev.save(HERE / "logos_preview.png")


main()
