import sys, math
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import numpy as np
from kit import Canvas, R, rgba, circle, ellipse, capsule, union, poly, INK

FUR = R("#3f6fd8", 18, dark=0.5, light=0.6)
MASK = R("#f0cfa0", 12, dark=0.3, light=0.5)
PETAL = R("#ffb81c", 16, dark=0.3, light=0.6)
SEED = R("#6b3f1f", 10, dark=0.5, light=0.35)
CAP = R("#4b5e3a", 14, dark=0.45, light=0.5)
GOLD = R("#e6b422", 18, dark=0.45, light=0.7)
RED = R("#d8323c", 14, dark=0.45, light=0.5)
YEL = R("#ffcd3a", 14, dark=0.4, light=0.5)


def sunflower(cx, cy, pr):
    def f(lx, ly):
        dx, dy = lx - cx, ly - cy
        th = np.arctan2(dy, dx)
        return np.hypot(dx, dy) <= pr * (0.8 + 0.2 * np.cos(8 * th)) + 0.4
    return f


def monkey(size, cap=False, jester=False):
    """Front-on blue monkey head; the viewer's right eye is a sunflower."""
    cv = Canvas(size)
    u = size / 2 - 1.5
    ey = -0.05 * u
    ears = union(circle(0.27 * u, -0.76 * u, 0.06 * u), circle(0.27 * u, 0.76 * u, 0.06 * u))
    cv.paint(ears, FUR, 0.27 * u, hi=0.5)
    inner = union(circle(0.14 * u, -0.78 * u, 0.08 * u), circle(0.14 * u, 0.78 * u, 0.08 * u))
    cv.paint(inner, MASK, 0.14 * u, light=0.4)
    if not cap and not jester:
        cv.paint(capsule([(-0.05 * u, -0.6 * u), (0.02 * u, -0.84 * u), (0.2 * u, -0.9 * u)], max(1.6, 0.13 * u)), FUR, 0.3 * u)
    cv.paint(circle(0.7 * u, 0, 0.08 * u), FUR, 0.7 * u, hi=0.48, spec=0.16)
    mask = union(circle(0.3 * u, -0.27 * u, ey), circle(0.3 * u, 0.27 * u, ey), ellipse(0.46 * u, 0.3 * u, 0, 0.36 * u))
    cv.paint(mask, MASK, 0.55 * u, light=0.6, hi=0.45)
    lx, sx = -0.27 * u, 0.29 * u
    cv.paint(ellipse(max(1, 0.09 * u), max(1.2, 0.13 * u), lx, ey), [[rgba(INK)] * 5], 1)
    cv.spx(cv.cx + int(round(lx - 0.04 * u)), cv.cy + int(round(ey - 0.06 * u)), "#f4f4f4")
    fy = ey - 0.02 * u
    cv.paint(sunflower(sx, fy, 0.38 * u + 1), [[rgba("#6a3a1c")] * 5], 1)
    cv.paint(sunflower(sx, fy, 0.38 * u), PETAL, 0.38 * u, pivot=(sx, ey), light=0.6, hi=0.7)
    cv.paint(circle(max(1, 0.12 * u), sx, ey - 0.02 * u), SEED, 0.12 * u, pivot=(sx, ey))
    for d in (-0.08 * u, 0.08 * u):
        cv.dot(d, 0.22 * u, MASK[0])
    n = max(3, int(round(0.2 * u)))
    for k in range(-n, n + 1):
        t = k / n
        cv.dot(t * 0.2 * u, 0.42 * u + (1 - t * t) * 0.09 * u, "#7a3a3a")
    if cap:
        cv.paint(ellipse(0.66 * u, 0.32 * u, 0, -0.62 * u), CAP, 0.6 * u, pivot=(0, -0.62 * u), hi=0.5)
        cv.paint(ellipse(0.72 * u, 0.1 * u, 0, -0.36 * u), [[rgba("#2a2f24")] * 5], 1)
        cv.paint(circle(max(1, 0.1 * u), 0, -0.6 * u), GOLD, 2, pivot=(0, -0.6 * u))
    if jester:
        horn = [(-0.62 * u, -0.34 * u), (-0.05 * u, -0.4 * u), (-0.3 * u, -0.8 * u), (-0.7 * u, -0.98 * u),
                (-0.98 * u, -0.86 * u), (-0.82 * u, -0.7 * u), (-0.7 * u, -0.5 * u)]
        cv.paint(poly(horn), RED, 0.5 * u, pivot=(-0.5 * u, -0.6 * u), edge=True)
        cv.paint(poly([(-x, y) for x, y in horn]), YEL, 0.5 * u, pivot=(0.5 * u, -0.6 * u), edge=True)
        cv.paint(ellipse(0.68 * u, 0.1 * u, 0, -0.34 * u), GOLD, 0.6 * u, pivot=(0, -0.34 * u))
        cv.paint(union(circle(0.1 * u, -0.96 * u, -0.78 * u), circle(0.1 * u, 0.96 * u, -0.78 * u)), GOLD, 2)
    cv.outline()
    return cv
