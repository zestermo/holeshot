import sys, math
from pathlib import Path
sys.path.insert(0, "C:/Users/ZachStermon/.claude/skills/pixel-art-studio/scripts")
import numpy as np
from PIL import Image
from pixelstudio import ramp, hex2rgba

ASSETS = Path(__file__).resolve().parents[1] / "holeshotgames" / "app" / "assets"
INK = "#0e0f17"


def rgba(c):
    return np.array(hex2rgba(c), dtype=np.uint8)


def R(base, shift=16, dark=0.45, light=0.75):
    return [rgba(c) for c in ramp(base, 5, hue_shift=shift, dark=dark, light=light)]


def hash2(x, y, seed=0):
    h = (np.asarray(x, np.int64) * 374761393 + np.asarray(y, np.int64) * 668265263 + seed * 2147483647) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return (h & 0xFFFF) / 65535.0


class Canvas:
    """Square RGBA canvas whose content is drawn in local coords rotated by `angle` about the centre.
    Lighting is always screen-space top-left, so shading never spins with the object."""

    def __init__(self, size, angle=0.0, center=None):
        self.n = size
        self.cx, self.cy = center if center else (size // 2, size // 2)
        ys, xs = np.mgrid[0:size, 0:size]
        self.X = (xs - self.cx).astype(float)
        self.Y = (ys - self.cy).astype(float)
        self.a = angle
        self.ca, self.sa = math.cos(angle), math.sin(angle)
        self.img = np.zeros((size, size, 4), np.uint8)
        self.owner = np.full((size, size), -1, np.int16)
        self.band = np.full((size, size), -1, np.int8)
        self.parts = 0

    def to_screen(self, lx, ly):
        return lx * self.ca - ly * self.sa, lx * self.sa + ly * self.ca

    def local(self, ox=0.0, oy=0.0, k=1.0, pivot=(0.0, 0.0)):
        px, py = self.to_screen(*pivot)
        qx = px + (self.X - ox - px) / k
        qy = py + (self.Y - oy - py) / k
        return qx * self.ca + qy * self.sa, -qx * self.sa + qy * self.ca

    def paint(self, shape, ramps, size, mat=None, pivot=(0.0, 0.0), edge=False, light=1.0, only=None, hi=0.52, spec=0.2):
        """shape(lx, ly)->bool. mat(lx, ly, band)->(ramp index, band delta). Cel bands 0..4 from shifted copies."""
        lx, ly = self.local()
        inside = shape(lx, ly)
        if only is not None:
            inside &= only
        b = np.full(inside.shape, 1, np.int8)
        steps = [(0.14, 0.16, 0.86, 2), (0.34, 0.36, hi, 3), (0.42, 0.45, spec, 4)]
        for ox, oy, k, val in steps:
            s = size * light
            m = shape(*self.local(-ox * s, -oy * s, k, pivot))
            b[m] = val
        d0 = max(1.0, 0.07 * size)
        m0 = shape(*self.local(-d0, -d0, 1.0, pivot))
        b[~m0] = 0
        mi = np.zeros(inside.shape, np.int8)
        if mat is not None:
            mi, db = mat(lx, ly, b)
            mi = np.broadcast_to(np.asarray(mi, np.int8), inside.shape)
            b = np.clip(b + np.broadcast_to(np.asarray(db, np.int8), inside.shape), 0, 4).astype(np.int8)
        pid = self.parts
        self.parts += 1
        ramps = ramps if isinstance(ramps[0], list) else [ramps]
        for r_i, rp in enumerate(ramps):
            for k in range(5):
                sel = inside & (mi == r_i) & (b == k)
                self.img[sel] = rp[k]
        self.owner[inside] = pid
        self.band[inside] = b[inside]
        if edge:
            nb = self._neighbour_other(inside, pid)
            self.img[inside & nb] = ramps[0][0]
        return inside

    def _neighbour_other(self, mask, pid):
        o = self.owner
        res = np.zeros(mask.shape, bool)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            sh = np.roll(np.roll(o, dy, 0), dx, 1)
            res |= (sh >= 0) & (sh != pid)
        return res

    def dot(self, lx, ly, color, sx=0, sy=0, only_owner=None):
        x, y = self.to_screen(lx, ly)
        ix, iy = int(round(self.cx + x)) + sx, int(round(self.cy + y)) + sy
        if 0 <= ix < self.n and 0 <= iy < self.n:
            if only_owner is not None and self.owner[iy, ix] != only_owner:
                return
            self.img[iy, ix] = rgba(color) if isinstance(color, str) else color

    def spx(self, x, y, color):
        if 0 <= x < self.n and 0 <= y < self.n:
            self.img[y, x] = rgba(color) if isinstance(color, str) else color

    def outline(self, color=INK):
        a = self.img[:, :, 3] > 0
        nb = np.zeros(a.shape, bool)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nb |= np.roll(np.roll(a, dy, 0), dx, 1)
        self.img[~a & nb] = rgba(color)

    def image(self):
        return Image.fromarray(self.img, "RGBA")


def circle(r, cx=0.0, cy=0.0):
    return lambda lx, ly: (lx - cx) ** 2 + (ly - cy) ** 2 <= (r + 0.4) ** 2


def ellipse(rx, ry, cx=0.0, cy=0.0, tilt=0.0):
    c, s = math.cos(tilt), math.sin(tilt)
    def f(lx, ly):
        u = (lx - cx) * c + (ly - cy) * s
        v = -(lx - cx) * s + (ly - cy) * c
        return (u / (rx + 0.4)) ** 2 + (v / (ry + 0.4)) ** 2 <= 1.0
    return f


def leaf(bx, by, angle, length, width):
    """Pointed lens leaf from base (bx, by) along `angle`."""
    c, s = math.cos(angle), math.sin(angle)
    def f(lx, ly):
        u = (lx - bx) * c + (ly - by) * s
        v = -(lx - bx) * s + (ly - by) * c
        t = np.clip(u / length, 0, 1)
        return (u >= 0) & (u <= length) & (np.abs(v) <= width / 2 * np.sin(np.pi * t) ** 0.8 + 0.35)
    return f


def leaf_axis(bx, by, angle):
    c, s = math.cos(angle), math.sin(angle)
    return lambda lx, ly: (-(lx - bx) * s + (ly - by) * c)


def capsule(points, w):
    pts = [np.array(p, float) for p in points]
    def f(lx, ly):
        best = np.full(np.shape(lx), 1e9)
        for a, b in zip(pts, pts[1:]):
            d = b - a
            t = np.clip(((lx - a[0]) * d[0] + (ly - a[1]) * d[1]) / max(1e-9, d @ d), 0, 1)
            ex, ey = lx - (a[0] + t * d[0]), ly - (a[1] + t * d[1])
            best = np.minimum(best, ex * ex + ey * ey)
        return best <= (w / 2 + 0.25) ** 2
    return f


def poly(points):
    pts = [(float(x), float(y)) for x, y in points]
    def f(lx, ly):
        inside = np.zeros(np.shape(lx), bool)
        j = len(pts) - 1
        for i in range(len(pts)):
            xi, yi = pts[i]
            xj, yj = pts[j]
            cross = ((yi > ly) != (yj > ly)) & (lx < (xj - xi) * (ly - yi) / ((yj - yi) or 1e-9) + xi)
            inside ^= cross
            j = i
        return inside
    return f


def union(*fs):
    def f(lx, ly):
        m = fs[0](lx, ly)
        for g in fs[1:]:
            m = m | g(lx, ly)
        return m
    return f


def write_lua(path, text):
    Path(path).write_text(text, encoding="utf-8", newline="\n")
