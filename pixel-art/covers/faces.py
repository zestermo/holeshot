import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "monkey"))
import numpy as np
from kit import Canvas, R, rgba, circle, ellipse, capsule, union, poly, INK
from monkey import monkey

GOLD = R("#e6b422", 18, dark=0.45, light=0.7)


def flat(c):
    return [[rgba(c)] * 5]


def mirror(pts):
    return [(-x, y) for x, y in pts]


def ring(r, w, cx, cy):
    return lambda lx, ly: circle(r, cx, cy)(lx, ly) & ~circle(r - w, cx, cy)(lx, ly)


def glint(cv, x, y, u):
    cv.paint(circle(max(0.6, 0.035 * u), x, y), flat("#ffffff"), 1)


def fox(size, hat="cap"):
    cv = Canvas(size)
    u = size / 2 - 1.5
    fur = R("#e8762f", 16, dark=0.45, light=0.55)
    cream = R("#f6efe0", 10, dark=0.25, light=0.3)
    ear = [(-0.82 * u, -0.92 * u), (-0.18 * u, -0.42 * u), (-0.8 * u, -0.2 * u)]
    cv.paint(union(poly(ear), poly(mirror(ear))), fur, 0.4 * u)
    inner = [(-0.72 * u, -0.74 * u), (-0.4 * u, -0.46 * u), (-0.7 * u, -0.34 * u)]
    cv.paint(union(poly(inner), poly(mirror(inner))), flat("#3a1f1a"), 1)
    head = union(ellipse(0.8 * u, 0.5 * u, 0, -0.05 * u), poly([(-0.78 * u, 0), (0.78 * u, 0), (0.1 * u, 0.9 * u), (-0.1 * u, 0.9 * u)]))
    hm = cv.paint(head, fur, 0.8 * u, hi=0.5)
    cheek = [(-0.8 * u, 0.02 * u), (-0.3 * u, 0.02 * u), (-0.06 * u, 0.3 * u), (0, 0.92 * u), (-0.12 * u, 0.9 * u)]
    cv.paint(union(poly(cheek), poly(mirror(cheek))), cream, 0.6 * u, only=hm, light=0.7)
    cv.paint(ellipse(0.13 * u, 0.1 * u, 0, 0.8 * u), flat(INK), 1)
    glint(cv, -0.04 * u, 0.76 * u, u)
    for s in (-1, 1):
        cv.paint(capsule([(s * 0.5 * u, -0.08 * u), (s * 0.22 * u, 0.06 * u)], 0.13 * u), flat(INK), 1)
        cv.paint(capsule([(s * 0.42 * u, -0.05 * u), (s * 0.3 * u, 0.01 * u)], 0.05 * u), flat("#ffd23f"), 1)
        cv.paint(capsule([(s * 0.58 * u, -0.26 * u), (s * 0.2 * u, -0.14 * u)], 0.07 * u), flat("#8a3d12"), 1)
    n = max(4, int(round(0.2 * u)))
    for k in range(-n, n + 1):
        t = k / n
        cv.dot(t * 0.2 * u, 0.5 * u + (1 - t * t) * 0.05 * u - 0.03 * u * t, "#7a2a1a")
    for s in (-1, 1):
        for a in (0.34, 0.44):
            cv.paint(capsule([(s * 0.3 * u, a * u), (s * 0.62 * u, (a + 0.05) * u)], 0.02 * u), flat("#c9c2b4"), 1)
    if hat == "cap":
        navy = R("#2a2f55", 10, dark=0.5, light=0.5)
        cv.paint(ellipse(0.62 * u, 0.3 * u, 0, -0.62 * u), navy, 0.6 * u, pivot=(0, -0.62 * u))
        cv.paint(ellipse(0.7 * u, 0.09 * u, 0, -0.36 * u), flat("#14162a"), 1)
        cv.paint(capsule([(-0.56 * u, -0.46 * u), (0.56 * u, -0.46 * u)], 0.06 * u), GOLD, 2)
        cv.paint(circle(0.1 * u, 0, -0.66 * u), R("#e43b44", 10), 0.1 * u, pivot=(0, -0.66 * u))
    else:
        black = R("#2b2230", 8, dark=0.5, light=0.45)
        cv.paint(poly([(-0.46 * u, -0.4 * u), (-0.4 * u, -0.96 * u), (0.4 * u, -0.96 * u), (0.46 * u, -0.4 * u)]), black, 0.5 * u, pivot=(0, -0.7 * u))
        cv.paint(capsule([(-0.45 * u, -0.5 * u), (0.45 * u, -0.5 * u)], 0.1 * u), R("#c0392b", 10), 2)
        cv.paint(ellipse(0.98 * u, 0.12 * u, 0, -0.38 * u), black, 0.4 * u, pivot=(0, -0.38 * u))
        cv.paint(circle(0.06 * u, 0.2 * u, -0.5 * u), GOLD, 2)
    cv.outline()
    return cv.image()


def bear(size):
    cv = Canvas(size)
    u = size / 2 - 1.5
    fur = R("#8a5a3b", 12, dark=0.45, light=0.5)
    tan = R("#e0bd92", 10, dark=0.3, light=0.4)
    cv.paint(union(circle(0.26 * u, -0.6 * u, -0.5 * u), circle(0.26 * u, 0.6 * u, -0.5 * u)), fur, 0.26 * u)
    cv.paint(union(circle(0.13 * u, -0.6 * u, -0.48 * u), circle(0.13 * u, 0.6 * u, -0.48 * u)), tan, 0.13 * u)
    hm = cv.paint(ellipse(0.78 * u, 0.74 * u, 0, 0.14 * u), fur, 0.78 * u, hi=0.5)
    cv.paint(ellipse(0.4 * u, 0.33 * u, 0, 0.46 * u), tan, 0.4 * u, pivot=(0, 0.46 * u), only=hm)
    cv.paint(ellipse(0.16 * u, 0.11 * u, 0, 0.3 * u), flat(INK), 1)
    glint(cv, -0.05 * u, 0.26 * u, u)
    cv.paint(capsule([(0, 0.4 * u), (0, 0.52 * u)], 0.04 * u), flat(INK), 1)
    for s in (-1, 1):
        cv.paint(capsule([(0, 0.52 * u), (s * 0.14 * u, 0.6 * u), (s * 0.24 * u, 0.56 * u)], 0.04 * u), flat(INK), 1)
        cv.paint(circle(0.09 * u, s * 0.34 * u, 0.02 * u), flat(INK), 1)
        glint(cv, s * 0.34 * u - 0.03 * u, -0.01 * u, u)
        cv.paint(capsule([(s * 0.5 * u, -0.2 * u), (s * 0.22 * u, -0.14 * u)], 0.07 * u), flat("#4a2d1c"), 1)
        cv.paint(circle(0.1 * u, s * 0.56 * u, 0.36 * u), R("#d98a7a", 6), 0.1 * u, only=hm)
    purple = R("#6a2f7a", 12, dark=0.45, light=0.5)
    cv.paint(ellipse(0.6 * u, 0.3 * u, 0, -0.62 * u), purple, 0.6 * u, pivot=(0, -0.62 * u))
    cv.paint(ellipse(0.68 * u, 0.09 * u, 0, -0.38 * u), flat("#2a1430"), 1)
    cv.paint(circle(0.1 * u, 0, -0.64 * u), GOLD, 0.1 * u, pivot=(0, -0.64 * u))
    cv.outline()
    return cv.image()


def owl(size):
    cv = Canvas(size)
    u = size / 2 - 1.5
    fe = R("#8fa9bd", 12, dark=0.5, light=0.5)
    pale = R("#f6e7c1", 10, dark=0.3, light=0.3)
    tuft = [(-0.8 * u, -0.9 * u), (-0.2 * u, -0.5 * u), (-0.74 * u, -0.2 * u)]
    cv.paint(union(poly(tuft), poly(mirror(tuft))), fe, 0.4 * u)
    hm = cv.paint(ellipse(0.8 * u, 0.78 * u, 0, 0.12 * u), fe, 0.8 * u, hi=0.5)
    cv.paint(ellipse(0.42 * u, 0.3 * u, 0, 0.7 * u), pale, 0.4 * u, pivot=(0, 0.7 * u), only=hm)
    for row in range(3):
        for k in range(-2 + row % 2, 3):
            x = (k - 0.5 * (row % 2)) * 0.17 * u
            y = (0.56 + row * 0.11) * u
            cv.paint(capsule([(x - 0.05 * u, y), (x, y + 0.05 * u), (x + 0.05 * u, y)], 0.025 * u), flat("#b89a6a"), 1, only=hm)
    for s in (-1, 1):
        ex = s * 0.36 * u
        cv.paint(circle(0.32 * u, ex, 0.0), pale, 0.32 * u, pivot=(ex, 0), only=hm)
        cv.paint(circle(0.2 * u, ex, 0.0), R("#ffb52e", 14), 0.2 * u, pivot=(ex, 0))
        cv.paint(circle(0.11 * u, ex, 0.0), flat(INK), 1)
        glint(cv, ex - 0.05 * u, -0.06 * u, u)
        cv.paint(capsule([(s * 0.7 * u, -0.42 * u), (s * 0.1 * u, -0.26 * u)], 0.08 * u), flat("#56708a"), 1)
    cv.paint(ring(0.36 * u, 0.05 * u, 0.36 * u, 0.0), GOLD, 2)
    cv.paint(capsule([(0.66 * u, 0.2 * u), (0.78 * u, 0.78 * u)], 0.03 * u), GOLD, 2)
    cv.paint(poly([(-0.12 * u, 0.2 * u), (0.12 * u, 0.2 * u), (0, 0.5 * u)]), R("#ef7d57", 10), 0.2 * u, pivot=(0, 0.3 * u))
    cv.outline()
    return cv.image()


def general(size):
    return monkey(size, cap=True).image()
