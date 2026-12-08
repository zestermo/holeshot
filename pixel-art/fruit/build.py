import sys, math
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import numpy as np
from PIL import Image
from kit import *

HERE = Path(__file__).resolve().parent
FRAMES = 16
RADII = [6, 8, 10, 13, 16, 19, 23, 27, 32, 37, 43]
ICON_R = 7

STEM = R("#6e4a2c", 10)
STEM_G = R("#6f8a2e", 12)
LEAF = R("#3f9e44", 18)
GLINT = "#fff8e8"


def dented(rx, ry, dtop, dbot, w=0.3):
    def f(lx, ly):
        h = ry * np.sqrt(np.clip(1 - (lx / (rx + 0.4)) ** 2, 0, 1)) + 0.4
        g = np.exp(-(lx / (w * rx)) ** 2)
        return (np.abs(lx) <= rx + 0.4) & (ly >= -h + dtop * g) & (ly <= h - dbot * g)
    return f


def add_leaf(cv, bx, by, ang, length, width, ramp=LEAF):
    cv.paint(leaf(bx, by, ang, length, width), ramp, length * 0.9,
             pivot=(bx + math.cos(ang) * length / 2, by + math.sin(ang) * length / 2), edge=True,
             mat=lambda lx, ly, b: (0, np.where(np.abs(leaf_axis(bx, by, ang)(lx, ly)) < 0.5, -1, 0)))


def glint(cv, r, body_id=0):
    if r >= 8:
        cv.spx(cv.cx + int(round(-0.42 * r)), cv.cy + int(round(-0.5 * r)), GLINT)


def blueberry(cv, r, icon):
    cv.paint(circle(r), R("#4b5ccc", 20), r)
    t = -r + 1.8
    for x, y in ((-1, t), (1, t), (0, t - 1), (0, t + 1)):
        cv.dot(x, y, R("#4b5ccc", 20)[0])
    cv.dot(0, t, "#2a2f6e")


def cherry(cv, r, icon):
    body = R("#c42638", 16)
    cv.paint(ellipse(r, r * 0.94, cy=0.4), body, r,
             mat=lambda lx, ly, b: (0, np.where(lx ** 2 + (ly + r * 0.82) ** 2 < 2.2, -1, 0)))
    s = 0.7 if icon else 1.0
    cv.paint(capsule([(0, -r + 1), (0.4, -r - 2 * s), (1.8, -r - 5 * s), (3.4, -r - 7 * s)], 1.6), STEM_G, 3)
    if not icon:
        add_leaf(cv, 3.4, -r - 7, -0.15, 5.5, 3.2)
    glint(cv, r)


def strawberry(cv, r, icon):
    def body(lx, ly):
        top = (lx / (1.06 * r + 0.4)) ** 2 + (ly / (0.9 * r + 0.4)) ** 2 <= 1
        t = np.clip(ly / (1.1 * r), 0, 1)
        bot = np.abs(lx) <= (1.06 * r + 0.4) * (1 - t ** 1.7)
        return np.where(ly <= 0, top, bot & (ly <= 1.1 * r))
    red = R("#e3363d", 14)
    cv.paint(body, red, r)
    sp = 3.0 if not icon else 2.6
    for j in range(-5, 6):
        for i in range(-5, 6):
            sx, sy = (i + (0.5 if j % 2 else 0)) * sp, j * sp * 0.95
            if sy < -0.3 * r or not body(np.array(sx), np.array(sy)) or not body(np.array(sx * 1.25), np.array(sy + 1.6)):
                continue
            cv.dot(sx, sy, red[0], 1, 1)
            cv.dot(sx, sy, "#ffe58a")
    base = -0.74 * r
    for ang, ln in ((190, 0.55), (145, 0.5), (95, 0.36), (45, 0.5), (-10, 0.55)):
        a = math.radians(ang)
        cv.paint(leaf(0, base, a, ln * r, 0.34 * r), LEAF, ln * r, pivot=(math.cos(a) * ln * r / 2, base + math.sin(a) * ln * r / 2), edge=True)
    cv.paint(capsule([(0, base), (0.6, -r - 2)], 1.8), STEM_G, 3)


def lime(cv, r, icon):
    g = R("#74c23c", 18)
    shape = union(ellipse(r, r * 0.93), capsule([(0, -0.8 * r), (0, -r - 1.1)], 3.2), capsule([(0, 0.8 * r), (0, r + 0.6)], 2.2))
    pores = lambda lx, ly, b: (0, np.where((hash2(np.round(lx), np.round(ly), 3) < 0.07) & (b >= 1) & (b <= 3), -1, 0))
    cv.paint(shape, g, r, mat=pores)
    cv.dot(0, -r - 1, g[0])
    glint(cv, r)


def plum(cv, r, icon):
    p = R("#7b3f9e", 18)
    def mat(lx, ly, b):
        xs = 0.05 * r + 0.2 * r * (1 - (ly / r) ** 2)
        d = lx - xs
        inband = (ly > -0.85 * r) & (ly < 0.8 * r)
        db = np.where(inband & (np.abs(d) < 0.7), -1, 0)
        db = np.where(inband & (d < -0.7) & (d > -2.0), 1, db)
        db = np.where((hash2(np.round(lx), np.round(ly), 5) < 0.05) & (b == 2), 1, db)
        return 0, db
    cv.paint(dented(r * 0.96, r, 0.14 * r, 0.04 * r), p, r, mat=mat)
    cv.paint(capsule([(0.4, -r + 2), (-0.4, -r - 2.6)], 2.0), STEM, 3)
    glint(cv, r)


def apple(cv, r, icon):
    red, gold = R("#d93a3a", 16), R("#f0b23e", 14)
    def mat(lx, ly, b):
        v = ((lx + 0.35 * r) / (0.6 * r)) ** 2 + ((ly - 0.45 * r) / (0.5 * r)) ** 2
        v = v + 0.35 * (hash2(np.floor(lx / 2), np.floor(ly / 2), 9) - 0.5)
        m = np.where(v < 1.0, 1, 0)
        db = np.where((hash2(np.round(lx), np.round(ly), 7) < 0.035) & (b >= 2) & (b <= 3), 1, 0)
        return m, db
    cv.paint(dented(r * 1.02, r * 0.96, 0.2 * r, 0.08 * r), [red, gold], r, mat=mat)
    cv.paint(capsule([(0, -0.74 * r), (0.6, -r - 1), (1.8, -r - 4)], 2.4 if not icon else 1.6), STEM, 3)
    if not icon:
        add_leaf(cv, 1.8, -r - 3, math.radians(-25), 0.55 * r, 0.3 * r)
    else:
        add_leaf(cv, 1, -r - 1, math.radians(-25), 4, 2.6)
    glint(cv, r)


def lemon(cv, r, icon):
    y = R("#f6cd3a", 16, light=0.6)
    tilt = -0.35
    c, s = math.cos(tilt), math.sin(tilt)
    ax = lambda k: (k * c, k * s)
    shape = union(ellipse(0.98 * r, 0.85 * r, tilt=tilt),
                  capsule([ax(0.85 * r), ax(r + 1.6)], 0.22 * r),
                  capsule([ax(-0.85 * r), ax(-r - 1.2)], 0.17 * r))
    pores = lambda lx, ly, b: (0, np.where((hash2(np.round(lx), np.round(ly), 11) < 0.08) & (b >= 1) & (b <= 3), -1, 0))
    cv.paint(shape, y, r, mat=pores)
    bx, by = ax(0.9 * r)
    if not icon:
        add_leaf(cv, bx - 1, by - 1, math.radians(-110), 0.5 * r, 0.24 * r)
    glint(cv, r)


def peach(cv, r, icon):
    pe, bl = R("#f7a465", 14), R("#e2525e", 14)
    def mat(lx, ly, b):
        v = ((lx - 0.5 * r) / (0.62 * r)) ** 2 + ((ly + 0.25 * r) / (0.6 * r)) ** 2
        v = v + 0.35 * (hash2(np.floor(lx / 2), np.floor(ly / 2), 13) - 0.5)
        m = np.where(v < 1.0, 1, 0)
        xs = -0.2 * r * (1 - ((ly + 0.1 * r) / r) ** 2)
        d = lx - xs
        inband = (ly > -0.85 * r) & (ly < 0.9 * r)
        db = np.where(inband & (np.abs(d) < 0.8), -1, 0)
        db = np.where(inband & (d > 0.8) & (d < 2.2), 1, db)
        return m, db
    cv.paint(dented(r, r * 0.97, 0.12 * r, 0.0), [pe, bl], r, mat=mat)
    k = 1.0 if not icon else 0.5
    cv.paint(capsule([(0, -0.86 * r), (0.4, -r - 2 * k)], 3 * k + 0.6), STEM, 3)
    if not icon:
        add_leaf(cv, 1, -r - 1, math.radians(-18), 0.45 * r, 0.22 * r)
        add_leaf(cv, -1, -r - 1, math.radians(198), 0.34 * r, 0.18 * r)
    glint(cv, r)


def coconut(cv, r, icon):
    br, fib, face = R("#8b5a36", 12), R("#b4804e", 10), R("#a77650", 10)
    def mat(lx, ly, b):
        u = lx / np.sqrt(np.maximum(r * r - ly * ly, 4.0))
        lane = np.floor(u * (8 if icon else 30))
        strand = hash2(lane, np.floor((ly + 7 * hash2(lane, 1, 18)) / 6), 17)
        db = np.where(strand < 0.3, -1, 0)
        m = np.where(strand > 0.8, 1, 0)
        m = np.where(lx ** 2 + (ly + 0.55 * r) ** 2 < (0.34 * r) ** 2, 2, m)
        return m, db
    cv.paint(ellipse(0.94 * r, r), [br, fib, face], r, mat=mat, hi=0.42)
    if not icon:
        eyes = union(ellipse(0.09 * r, 0.11 * r, -0.2 * r, -0.62 * r), ellipse(0.09 * r, 0.11 * r, 0.2 * r, -0.62 * r),
                     ellipse(0.09 * r, 0.11 * r, 0, -0.4 * r))
        cv.paint(eyes, R("#3a2418", 8, dark=0.55), 0.09 * r * 3, light=0.0)
    else:
        for x, yy in ((-1.5, -4.3), (1.5, -4.3), (0, -2.8)):
            cv.dot(x, yy, "#2a1a12")
    glint(cv, r)


def cantaloupe(cv, r, icon):
    rind, net = R("#9fa45c", 14), R("#ead39a", 10, light=0.5)
    g = 6.5 if not icon else 2.4
    def mat(lx, ly, b):
        gx, gy = lx / g, ly / g
        cx0, cy0 = np.floor(gx), np.floor(gy)
        f1 = np.full(np.shape(lx), 1e9)
        f2 = np.full(np.shape(lx), 1e9)
        for oy in (-1, 0, 1):
            for ox in (-1, 0, 1):
                cx, cy = cx0 + ox, cy0 + oy
                px = cx + 0.15 + 0.7 * hash2(cx, cy, 21)
                py = cy + 0.15 + 0.7 * hash2(cx, cy, 22)
                d = np.hypot((gx - px) * g, (gy - py) * g)
                f2 = np.where(d < f1, f1, np.minimum(f2, d))
                f1 = np.minimum(f1, d)
        return np.where(f2 - f1 < (1.1 if not icon else 0.7), 1, 0), 0
    cv.paint(ellipse(r, r * 0.95), [rind, net], r, mat=mat, hi=0.42)
    if not icon:
        cv.paint(circle(0.09 * r, 0, -0.88 * r), STEM, 6)
        cv.paint(capsule([(0, -0.9 * r), (0.6, -r - 2)], 2.6), STEM, 3)
    glint(cv, r)


def pumpkin(cv, r, icon):
    o = R("#ef8a2f", 18, light=0.5)
    ry = 0.9 * r
    phis = [-64, -38, -13, 13, 38, 64] if not icon else [-45, 0, 45]
    def mat(lx, ly, b):
        k = np.sqrt(np.clip(1 - (ly / ry) ** 2, 0.02, 1))
        d = np.full(np.shape(lx), 1e9)
        for p in phis:
            d = np.minimum(d, np.abs(lx - r * math.sin(math.radians(p)) * k))
        w = 0.9 if not icon else 0.5
        db = np.where(d < w, -1, np.where(d < w + 1.2 * k, 0, np.where(d > 0.2 * r * k, 0, 0)))
        lobe = np.where((d > 3.5 * k) & (b >= 2) & (hash2(np.round(lx), np.round(ly), 31) < 0.015), 1, 0)
        return 0, db + lobe
    cv.paint(dented(r, ry, 0.1 * r, 0.05 * r, w=0.22), o, r, mat=mat, hi=0.4, spec=0.14)
    stem = R("#6e7a36", 12)
    if not icon:
        cv.paint(capsule([(0, -0.74 * r), (0.5, -r - 1), (2.5, -r - 6)], 5.5), stem, 6,
                 mat=lambda lx, ly, b: (0, np.where(np.abs(lx - 1.0 - (ly + r) * -0.25) < 0.5, -1, 0)))
        cv.paint(capsule([(3.5, -0.83 * r), (7.5, -r + 0.5), (10.5, -r - 2.5), (9.5, -r - 5.5), (6.8, -r - 4.8)], 1.6), STEM_G, 3)
        add_leaf(cv, -3, -0.84 * r, math.radians(198), 0.42 * r, 0.26 * r)
    else:
        cv.paint(capsule([(0, -0.7 * r), (1, -r - 2)], 2.4), stem, 3)
    glint(cv, r)


BUILD = [blueberry, cherry, strawberry, lime, plum, apple, lemon, peach, coconut, cantaloupe, pumpkin]


def render(fn, r, angle, icon, size):
    cv = Canvas(size, angle)
    fn(cv, r, icon)
    cv.outline()
    return cv


def fit_size(fn, r, icon):
    probe = render(fn, r, 0.0, icon, 2 * (r + 24) + 1)
    a = probe.img[:, :, 3] > 0
    ys, xs = np.nonzero(a)
    reach = np.sqrt((xs - probe.cx) ** 2 + (ys - probe.cy) ** 2).max()
    return 2 * int(math.ceil(reach + 1.5)) + 1


def main():
    rows, sizes = [], []
    for fn, r in zip(BUILD, RADII):
        size = fit_size(fn, r, False)
        sizes.append(size)
        rows.append([render(fn, r, k * 2 * math.pi / FRAMES, False, size).image() for k in range(FRAMES)])
        print(fn.__name__, r, size)
    icon_size = max(fit_size(fn, ICON_R, True) for fn in BUILD)
    icons = [render(fn, ICON_R, 0.0, True, icon_size).image() for fn in BUILD]

    width = max(FRAMES * max(sizes), len(BUILD) * icon_size)
    height = sum(sizes) + icon_size
    sheet = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    y, meta = 0, []
    for frames, size in zip(rows, sizes):
        for k, im in enumerate(frames):
            sheet.paste(im, (k * size, y))
        meta.append((y, size))
        y += size
    icon_y = y
    for i, im in enumerate(icons):
        sheet.paste(im, (i * icon_size, icon_y))
    ASSETS.mkdir(parents=True, exist_ok=True)
    sheet.save(ASSETS / "fruit.png")
    lua = ["-- Generated by pixel-art/fruit/build.py", "return {", f"  frames = {FRAMES},", "  fruit = {"]
    lua += [f"    {{ y = {y0}, size = {s} }}," for y0, s in meta]
    lua += ["  },", f"  icons = {{ y = {icon_y}, size = {icon_size} }},", "}", ""]
    write_lua(ASSETS / "fruit.lua", "\n".join(lua))

    bg = (65, 166, 246, 255)
    pw = sum(sizes) + len(sizes) * 4 + 4
    ph = max(sizes) + icon_size + 12
    prev = Image.new("RGBA", (pw, ph), bg)
    x = 4
    for frames, size in zip(rows, sizes):
        prev.alpha_composite(frames[0], (x, max(sizes) - size + 4))
        x += size + 4
    for i, im in enumerate(icons):
        prev.alpha_composite(im, (4 + i * (icon_size + 2), max(sizes) + 8))
    prev.resize((pw * 3, ph * 3), Image.NEAREST).save(HERE / "preview.png")
    spin = Image.new("RGBA", (FRAMES * sizes[2] + (FRAMES) * 2, sizes[2] + sizes[10] + 8), bg)
    for k in range(FRAMES):
        spin.alpha_composite(rows[2][k], (k * (sizes[2] + 2), 2))
    for k in range(min(FRAMES, spin.width // sizes[10])):
        spin.alpha_composite(rows[10][k], (k * sizes[10], sizes[2] + 6))
    spin.resize((spin.width * 3, spin.height * 3), Image.NEAREST).save(HERE / "spin.png")


main()
