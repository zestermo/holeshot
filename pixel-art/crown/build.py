import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import numpy as np
from PIL import Image, ImageDraw
from pixelstudio import ramp, hex2rgba
from kit import ASSETS, write_lua, hash2

HERE = Path(__file__).resolve().parent
INK = "#1a1c2c"
TW = 32   # base tile is TW x TW/2; the overview tile is half that

GRASS = ["#3a9a55", "#47ad5e", "#63c26c"]
FLOOR = ["#2a744a", "#318250", "#3a9a55"]
SAND = ["#d9c184", "#e8d49c", "#f4e6bc"]
WATER = ["#2f6fc0", "#3a80cf", "#69b0ee"]
STONE = ["#6f6d70", "#8a8785", "#a8a49c"]
SOIL = ["#5f3e2b", "#77503a", "#8d6344"]
DIRT = ["#b08d5a", "#c7a36c", "#dbbb84"]
DIRT_EDGE = "#8a6a42"
CROP = [None, ["#3a9a55", "#63c26c"], ["#318250", "#47ad5e"], ["#c98a12", "#ffcd75"]]

THATCH = ramp("#d9a441", 5, 14, 0.5, 0.6)
REED = ramp("#a8793a", 5, 12, 0.5, 0.55)
SHINGLE = ramp("#a8483a", 5, 14, 0.5, 0.5)
MUD = ramp("#c9a074", 5, 12, 0.45, 0.55)
PLASTER = ramp("#e6d8b8", 5, 10, 0.4, 0.6)
WOOD = ramp("#8a5a3b", 5, 12, 0.5, 0.5)
ROCK = ramp("#8a8785", 5, 10, 0.5, 0.6)
LEAF = ramp("#2f8f4e", 5, 18, 0.5, 0.6)
PINE = ramp("#1f6f4a", 5, 18, 0.5, 0.55)
SLATE = ramp("#566c86", 5, 12, 0.5, 0.55)
COPPER = ramp("#3f9a7a", 5, 14, 0.5, 0.55)
BRICK = ramp("#b5553c", 5, 12, 0.5, 0.5)
GILT = ramp("#e6b422", 5, 14, 0.5, 0.6)


def C(c):
    return np.array(hex2rgba(c), np.uint8)


def blank(w, h):
    return np.zeros((h, w, 4), np.uint8)


def grid(shape):
    return np.mgrid[0:shape[0], 0:shape[1]]


# ---------------------------------------------------------------- ground tiles

def diamond(tw):
    """A 2:1 diamond whose copies tile exactly at (tw/2, tw/4) offsets, with no overlap and no gaps."""
    th = tw // 2
    m = np.zeros((th, tw), bool)
    for r in range(th):
        k = r if r < th // 2 else th - 1 - r
        half = 2 * k + 1
        m[r, tw // 2 - half: tw // 2 + half] = True
    return m


def local(tw):
    """Tile-space coordinates a, b in 0..1 for every pixel: a runs toward x+1, b toward y+1."""
    th = tw // 2
    ys, xs = grid((th, tw))
    u = (xs + 0.5 - tw / 2) / (tw / 2)
    v = (ys + 0.5) / (th / 2)
    return (u + v) / 2, (v - u) / 2, xs, ys


def speckle(tw, cols, seed, lo=0.16, hi=0.9):
    th = tw // 2
    small = tw < TW
    img = blank(tw, th)
    m = diamond(tw)
    ys, xs = grid((th, tw))
    n = hash2(xs // (1 if small else 2), ys, seed)
    n2 = hash2(xs, ys, seed + 7)
    img[m] = C(cols[1])
    img[m & (n < (lo * 0.6 if small else lo))] = C(cols[0])
    img[m & (n2 > (1 - (1 - hi) * 0.6 if small else hi))] = C(cols[2])
    return img


def water(tw, seed):
    th = tw // 2
    img = blank(tw, th)
    m = diamond(tw)
    ys, xs = grid((th, tw))
    img[m] = C(WATER[1])
    step = 3 if tw == TW else 2
    n = hash2((xs + ys * 2) // step, ys, seed)
    img[m & ((ys + seed) % 3 == 0) & (n < 0.3)] = C(WATER[2])
    img[m & ((ys + seed) % 3 == 1) & (n > 0.86)] = C(WATER[0])
    return img


def edge_of(m):
    inner = np.ones_like(m)
    for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        inner &= np.roll(np.roll(m, dy, 0), dx, 1)
    return m & ~inner


def plot(tw, color, seed):
    img = speckle(tw, GRASS, seed)
    ys, xs = grid((tw // 2, tw))
    e = edge_of(diamond(tw))
    img[e & ((xs // (2 if tw == TW else 1)) % 2 == 0)] = C(color)
    return img


def crop(tw, stage, seed):
    img = speckle(tw, SOIL, seed, 0.2, 0.92)
    a, b, xs, ys = local(tw)
    m = diamond(tw)
    rows = 4 if tw == TW else 2
    ridge = (np.floor(b * rows * 2).astype(int) % 2 == 0) & m
    if stage == 0:
        img[ridge & (hash2(xs, ys, seed + 3) < 0.55)] = C(SOIL[0])
        return img
    dark, light = CROP[stage]
    n = hash2(xs, ys, seed + 5)
    if stage == 1:
        img[ridge & (n < 0.4)] = C(light)
    else:
        img[ridge] = C(dark)
        img[ridge & (n < 0.45)] = C(light)
        if stage == 3:
            img[~ridge & m & (n > 0.7)] = C(dark)
    return img


def road(tw, bits, seed):
    """bits: 1 = joins y-1, 2 = joins x+1, 4 = joins y+1, 8 = joins x-1."""
    img = speckle(tw, GRASS, seed)
    a, b, xs, ys = local(tw)
    m = diamond(tw)
    w = 0.27
    ca, cb = np.abs(a - 0.5) < w, np.abs(b - 0.5) < w
    r = ca & cb
    if bits == 0:
        r = (np.abs(a - 0.5) < 0.34) & (np.abs(b - 0.5) < 0.34)
    if bits & 1:
        r |= ca & (b < 0.5)
    if bits & 2:
        r |= cb & (a > 0.5)
    if bits & 4:
        r |= ca & (b > 0.5)
    if bits & 8:
        r |= cb & (a < 0.5)
    r &= m
    n = hash2(xs // 2, ys, seed + 3)
    n2 = hash2(xs, ys, seed + 9)
    img[r] = C(DIRT[1])
    img[r & (n < 0.16)] = C(DIRT[0])
    img[r & (n2 > 0.9)] = C(DIRT[2])
    if tw == TW:
        border = np.zeros_like(r)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            border |= np.roll(np.roll(m, dy, 0), dx, 1) & ~np.roll(np.roll(r, dy, 0), dx, 1)
        img[r & border] = C(DIRT_EDGE)
    return img


def bridge(tw, bits, seed):
    """A plank deck over water, joined like a road. bits: 1 = joins y-1, 2 = joins x+1, 4 = joins y+1, 8 = joins x-1."""
    img = water(tw, seed % 2 + 1)
    a, b, xs, ys = local(tw)
    m = diamond(tw)
    w = 0.25
    ca, cb = np.abs(a - 0.5) < w, np.abs(b - 0.5) < w
    r = ca & cb
    if bits == 0:
        r = (np.abs(a - 0.5) < 0.32) & (np.abs(b - 0.5) < 0.32)
    if bits & 1:
        r |= ca & (b < 0.5)
    if bits & 2:
        r |= cb & (a > 0.5)
    if bits & 4:
        r |= ca & (b > 0.5)
    if bits & 8:
        r |= cb & (a < 0.5)
    r &= m
    # Its shadow on the water, a pixel below the deck.
    img[np.roll(r, 1, 0) & m & ~r] = C(WATER[0])
    planks = np.floor((a + b) * (8 if tw == TW else 4)).astype(int) % 2 == 0
    img[r] = C(WOOD[3])
    img[r & planks] = C(WOOD[2])
    img[r & (hash2(xs, ys, seed + 9) > 0.92)] = C(WOOD[4])
    border = np.zeros_like(r)
    for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        border |= np.roll(np.roll(m, dy, 0), dx, 1) & ~np.roll(np.roll(r, dy, 0), dx, 1)
    img[r & border] = C(WOOD[0])
    return img


def corner(tw, which, seed):
    """Dirt for one corner of a road tile, laid over it where the three tiles around that corner are roads too,
    so wide roads and squares have no grass left in the middle. which: 0 top, 1 right, 2 bottom, 3 left."""
    img = blank(tw, tw // 2)
    a, b, xs, ys = local(tw)
    k = 0.3
    r = [(a < k) & (b < k), (a > 1 - k) & (b < k), (a > 1 - k) & (b > 1 - k), (a < k) & (b > 1 - k)][which] & diamond(tw)
    n = hash2(xs // 2, ys, seed + 3)
    n2 = hash2(xs, ys, seed + 9)
    img[r] = C(DIRT[1])
    img[r & (n < 0.16)] = C(DIRT[0])
    img[r & (n2 > 0.9)] = C(DIRT[2])
    return img


def flat(tw, ring):
    img = blank(tw, tw // 2)
    m = diamond(tw)
    img[edge_of(m) if ring else m] = (255, 255, 255, 255)
    return img


# ---------------------------------------------------------------- objects
# Every object sits on a canvas whose bottom row is kept for the outline: the footprint's bottom
# vertex is at column cx (between cx-1 and cx) and row yb = height - 1.

def P(cx, yb, al, be, z=0.0):
    """Footprint coordinates (al toward x+1, be toward y+1, in pixels of screen x) at height z."""
    return (cx + al - be, yb - (al + be) / 2 - z)


def pmask(shape, pts):
    im = Image.new("L", (shape[1], shape[0]), 0)
    ImageDraw.Draw(im).polygon([(float(x), float(y)) for x, y in pts], fill=255)
    return np.array(im) > 0


def tex(img, mask, cols, seed, lo=0.2, hi=0.88, dash=2):
    ys, xs = grid(mask.shape)
    n = hash2(xs // dash, ys, seed)
    n2 = hash2(xs, ys, seed + 11)
    img[mask] = C(cols[1])
    img[mask & (n < lo)] = C(cols[0])
    img[mask & (n2 > hi)] = C(cols[2])


def cuboid(img, cx, yb, ra, rb, h, rp, seed=0, top=None):
    """Walls from a 5-step ramp: the left wall faces the light. top: three colours for a flat roof."""
    ys, xs = grid(img.shape[:2])
    p = xs + 0.5 - cx
    q = yb - (ys + 0.5)
    left = (p < 0) & (p >= -rb) & (q + p / 2 >= 0) & (q + p / 2 < h)
    right = (p >= 0) & (p < ra) & (q - p / 2 >= 0) & (q - p / 2 < h)
    tex(img, left, [rp[2], rp[3], rp[4]], seed, 0.12, 0.93)
    tex(img, right, [rp[0], rp[1], rp[2]], seed + 1, 0.12, 0.93)
    if top is not None:
        al, be = (q - h) + p / 2, (q - h) - p / 2
        t = (al >= 0) & (al < ra) & (be >= 0) & (be < rb)
        tex(img, t, top, seed + 2, 0.12, 0.92)
    return left, right


def wall_rect(img, cx, yb, side, d0, d1, z0, z1, color):
    """Paints wall columns d0..d1-1 out from the front corner, between heights z0 and z1."""
    H, W = img.shape[:2]
    for d in range(d0, d1):
        x = cx - 1 - d if side == "left" else cx + d
        if not 0 <= x < W:
            continue
        fl = int(np.floor(yb - 0.5 - (d + 0.5) / 2))
        y0, y1 = max(0, fl - z1 + 1), fl - z0 + 1
        if y1 > y0:
            img[y0:y1, x] = C(color)


def pyramid(img, cx, yb, ra, rb, z0, rh, over, rp, seed=0):
    o = over
    B, R = P(cx, yb, -o, -o, z0), P(cx, yb, ra + o, -o, z0)
    T, L = P(cx, yb, ra + o, rb + o, z0), P(cx, yb, -o, rb + o, z0)
    A = P(cx, yb, ra / 2, rb / 2, z0 + rh)
    shape = img.shape[:2]
    tex(img, pmask(shape, [L, T, A]), [rp[2], rp[3], rp[3]], seed + 3)
    tex(img, pmask(shape, [T, R, A]), [rp[0], rp[1], rp[1]], seed + 4)
    tex(img, pmask(shape, [B, R, A]), [rp[0], rp[1], rp[2]], seed + 5)
    tex(img, pmask(shape, [L, B, A]), [rp[2], rp[3], rp[4]], seed + 6)
    return A


def ball(img, cx, cy, rx, ry, rp):
    ys, xs = grid(img.shape[:2])
    nx, ny = (xs + 0.5 - cx) / rx, (ys + 0.5 - cy) / ry
    inside = nx * nx + ny * ny <= 1.0
    nz = np.sqrt(np.clip(1 - nx * nx - ny * ny, 0, 1))
    lit = -0.55 * nx - 0.75 * ny + 0.45 * nz
    idx = np.zeros(lit.shape, int)
    for band in (-0.45, -0.05, 0.4, 0.78):
        idx += lit > band
    for k in range(5):
        img[inside & (idx == k)] = C(rp[k])


def shadow(img, cx, cy, rx, ry):
    ys, xs = grid(img.shape[:2])
    inside = ((xs + 0.5 - cx) / rx) ** 2 + ((ys + 0.5 - cy) / ry) ** 2 <= 1.0
    img[inside & (img[:, :, 3] == 0)] = (14, 15, 23, 70)


def put(img, x, y, color):
    if 0 <= y < img.shape[0] and 0 <= x < img.shape[1]:
        img[int(y), int(x)] = C(color)


def vline(img, x, y0, y1, color):
    for y in range(int(y0), int(y1) + 1):
        put(img, int(x), y, color)


def hline(img, x0, x1, y, color):
    for x in range(int(x0), int(x1) + 1):
        put(img, x, int(y), color)


def finish(img, outline=True):
    """Outlines the solid pixels, then trims the top and equal amounts off both sides so the anchor holds."""
    if outline:
        solid = img[:, :, 3] == 255
        nb = np.zeros_like(solid)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            nb |= np.roll(np.roll(solid, dy, 0), dx, 1)
        img[~solid & nb] = C(INK)
    a = img[:, :, 3] > 0
    rows, cols = np.where(a.any(1))[0], np.where(a.any(0))[0]
    side = min(cols[0], img.shape[1] - 1 - cols[-1])
    return img[rows[0]:, side:img.shape[1] - side]


def canvas(w, h):
    return blank(w, h), w // 2, h - 1


def home(hw, h, rh, over, walls, roof, seed, door=True, windows=0, timber=False, size=(34, 40)):
    img, cx, yb = canvas(*size)
    shadow(img, cx + hw * 0.5, yb - hw * 0.45, hw * 1.1, hw * 0.5)
    cuboid(img, cx, yb, hw, hw, h, walls, seed)
    if timber:
        for side in ("left", "right"):
            wall_rect(img, cx, yb, side, 0, 1, 0, h, WOOD[1])
            wall_rect(img, cx, yb, side, hw - 1, hw, 0, h, WOOD[0])
            wall_rect(img, cx, yb, side, 0, hw, h - 1, h, WOOD[1])
    if door:
        d0 = hw // 2 - 1
        wall_rect(img, cx, yb, "left", d0, d0 + 3, 0, min(h - 1, 6), WOOD[0])
        wall_rect(img, cx, yb, "left", d0 + 1, d0 + 2, 0, min(h - 2, 5), INK)
    for i in range(windows):
        d0 = 2 + i * (hw // 2)
        wall_rect(img, cx, yb, "right", d0, d0 + 2, h - 5, h - 2, "#29366f")
        wall_rect(img, cx, yb, "right", d0, d0 + 1, h - 3, h - 2, "#ffcd75")
    pyramid(img, cx, yb, hw, hw, h, rh, over, roof, seed)
    return finish(img)


def townhouse():
    """Townhouse: two storeys of brick under a slate roof, with a chimney."""
    img, cx, yb = canvas(34, 50)
    hw, h = 12, 16
    shadow(img, cx + hw * 0.5, yb - hw * 0.45, hw * 1.1, hw * 0.5)
    cuboid(img, cx, yb, hw, hw, h, BRICK, 4)
    for side in ("left", "right"):
        wall_rect(img, cx, yb, side, 0, hw, 8, 9, PLASTER[2 if side == "left" else 1])
        wall_rect(img, cx, yb, side, 0, 1, 0, h, PLASTER[3 if side == "left" else 1])
    wall_rect(img, cx, yb, "left", 5, 8, 0, 6, WOOD[0])
    wall_rect(img, cx, yb, "left", 6, 7, 0, 5, INK)
    for z in (3, 11):
        for d in (2, 7):
            wall_rect(img, cx, yb, "right", d, d + 2, z, z + 3, "#29366f")
            wall_rect(img, cx, yb, "right", d, d + 1, z + 2, z + 3, "#ffcd75")
    for d in (2, 8):
        wall_rect(img, cx, yb, "left", d, d + 2, 11, 14, "#29366f")
    ax, ay = pyramid(img, cx, yb, hw, hw, h, 8, 2, SLATE, 4)
    vx, vy = P(cx, yb, 9, 4, h + 4)
    vx, vy = int(round(vx)), int(round(vy))
    for dx in (0, 1):
        vline(img, vx + dx, vy - 5, vy, BRICK[1 if dx else 3])
    hline(img, vx, vx + 1, vy - 6, ROCK[3])
    return finish(img)


TILE = ramp("#c8703a", 5, 12, 0.5, 0.5)
STEEL = ramp("#7f8fa3", 5, 10, 0.5, 0.55)
SOOT = ramp("#8f4a3c", 5, 10, 0.5, 0.5)
CONCRETE = ramp("#bdb8ab", 5, 8, 0.4, 0.55)
GLASS, LAMP = "#29366f", "#ffcd75"


def stack(img, cx, yb, al, be, z, tall, rp=BRICK, smoke=False):
    """A chimney two pixels wide standing on the footprint point (al, be) from height z."""
    vx, vy = P(cx, yb, al, be, z)
    vx, vy = int(round(vx)), int(round(vy))
    for dx in (0, 1):
        vline(img, vx + dx, vy - tall, vy, rp[1 if dx else 3])
    hline(img, vx, vx + 1, vy - tall - 1, ROCK[3])
    if smoke:
        for x, y in ((vx, vy - tall - 3), (vx + 1, vy - tall - 5), (vx, vy - tall - 7), (vx + 2, vy - tall - 8)):
            put(img, x, y, "#c9c2b0")
            put(img, x + 1, y, "#f4f4f4")


def home_age(hw, h, rh, walls, roof, seed, windows=1, band=None, tall=4):
    """A home of a later age: masonry or brick walls, a chimney, and trim at the corner and under the eaves."""
    img, cx, yb = canvas(34, 48)
    shadow(img, cx + hw * 0.5, yb - hw * 0.45, hw * 1.1, hw * 0.5)
    cuboid(img, cx, yb, hw, hw, h, walls, seed)
    if band is not None:
        for side in ("left", "right"):
            wall_rect(img, cx, yb, side, 0, hw, h - 1, h, band[3 if side == "left" else 1])
            wall_rect(img, cx, yb, side, 0, 1, 0, h, band[3 if side == "left" else 1])
    d0 = hw // 2 - 1
    wall_rect(img, cx, yb, "left", d0, d0 + 3, 0, min(h - 1, 6), WOOD[0])
    wall_rect(img, cx, yb, "left", d0 + 1, d0 + 2, 0, min(h - 2, 5), INK)
    for i in range(windows):
        d0 = 2 + i * (hw // 2)
        wall_rect(img, cx, yb, "right", d0, d0 + 2, h - 5, h - 2, GLASS)
        wall_rect(img, cx, yb, "right", d0, d0 + 1, h - 3, h - 2, LAMP)
    pyramid(img, cx, yb, hw, hw, h, rh, 2 if rh > 6 else 1, roof, seed)
    stack(img, cx, yb, hw * 0.75, hw * 0.33, h + rh * 0.4, tall)
    return finish(img)


def tall_home(walls, band, roof, seed):
    """A two-storey home with a band between the floors, for the townhouse of the middle ages."""
    img, cx, yb = canvas(34, 52)
    hw, h = 12, 16
    shadow(img, cx + hw * 0.5, yb - hw * 0.45, hw * 1.1, hw * 0.5)
    cuboid(img, cx, yb, hw, hw, h, walls, seed)
    for side in ("left", "right"):
        tone = band[3 if side == "left" else 1]
        wall_rect(img, cx, yb, side, 0, hw, 8, 9, tone)
        wall_rect(img, cx, yb, side, 0, hw, h - 1, h, tone)
        for d in (0, hw // 2, hw - 1):
            wall_rect(img, cx, yb, side, d, d + 1, 0, h, tone)
    wall_rect(img, cx, yb, "left", 3, 6, 0, 6, WOOD[0])
    wall_rect(img, cx, yb, "left", 4, 5, 0, 5, INK)
    for z in (3, 11):
        for d in (2, 8):
            wall_rect(img, cx, yb, "right", d, d + 2, z, z + 3, GLASS)
            wall_rect(img, cx, yb, "right", d, d + 1, z + 2, z + 3, LAMP)
    for d in (2, 8):
        wall_rect(img, cx, yb, "left", d, d + 2, 11, 14, GLASS)
    pyramid(img, cx, yb, hw, hw, h, 10, 2, roof, seed)
    stack(img, cx, yb, 9, 4, h + 5, 6)
    return finish(img)


def block(hw, h, walls, seed, floors):
    """A flat-roofed block of the last ages: rows of lit windows under a pale parapet."""
    img, cx, yb = canvas(34, 58)
    shadow(img, cx + hw * 0.5, yb - hw * 0.45, hw * 1.1, hw * 0.5)
    cuboid(img, cx, yb, hw, hw, h, walls, seed, top=STONE)
    for side in ("left", "right"):
        wall_rect(img, cx, yb, side, 0, hw, h - 1, h, CONCRETE[4 if side == "left" else 2])
    for f in range(floors):
        z = 3 + f * 5
        for d in (1, 5, 9):
            wall_rect(img, cx, yb, "right", d, d + 2, z, z + 3, GLASS)
            wall_rect(img, cx, yb, "right", d, d + 1, z + 2, z + 3, LAMP)
            if f > 0 or d != 5:
                wall_rect(img, cx, yb, "left", d, d + 2, z, z + 3, GLASS)
                if (d + f) % 2 == 0:
                    wall_rect(img, cx, yb, "left", d + 1, d + 2, z + 2, z + 3, LAMP)
    wall_rect(img, cx, yb, "left", 5, 7, 0, 6, WOOD[0])
    wall_rect(img, cx, yb, "left", 5, 6, 0, 5, INK)
    # A water tank on the roof.
    tx, ty = P(cx, yb, hw * 0.6, hw * 0.4, h)
    tx, ty = int(round(tx)), int(round(ty))
    for dx in (0, 1, 2):
        vline(img, tx + dx, ty - 3, ty, STEEL[3 if dx == 0 else 1])
    return finish(img)


def hall_age(walls, posts, roof, rh, seed, battlements=False, clock=False):
    """The town hall of a later age: a stone keep with battlements, or a brick hall with a clock under a copper roof."""
    img, cx, yb = canvas(72, 86)
    shadow(img, cx + 12, yb - 13, 31, 14)
    cuboid(img, cx, yb, 30, 30, 3, ROCK, 11, top=STONE)
    wy = yb - 7
    h = 15
    cuboid(img, cx, wy, 23, 23, h, walls, seed, top=STONE if battlements else None)
    for side in ("left", "right"):
        for d in range(1, 23, 5):
            wall_rect(img, cx, wy, side, d, d + 2, 0, h - 1, posts[4] if side == "left" else posts[2])
        for d in range(4, 22, 5):
            wall_rect(img, cx, wy, side, d, d + 2, 5, 10, GLASS)
            wall_rect(img, cx, wy, side, d, d + 1, 8, 10, LAMP)
    if battlements:
        for side in ("left", "right"):
            for d in range(0, 23, 4):
                wall_rect(img, cx, wy, side, d, d + 2, h, h + 2, walls[4] if side == "left" else walls[2])
    wall_rect(img, cx, wy, "left", 9, 14, 0, 9, WOOD[1])
    wall_rect(img, cx, wy, "left", 10, 13, 0, 8, INK)
    if clock:
        wall_rect(img, cx, wy, "left", 10, 13, 10, 13, "#f4f4f4")
        wall_rect(img, cx, wy, "left", 11, 12, 11, 12, INK)
    ax, ay = pyramid(img, cx, wy, 23, 23, h, rh, -4 if battlements else 3, roof, seed + 1)
    ax, ay = int(round(ax)), int(round(ay))
    vline(img, ax, ay - 11, ay, WOOD[1])
    for i, w in enumerate((6, 6, 5, 3)):
        hline(img, ax + 1, ax + w, ay - 11 + i, "#e43b44" if i < 3 else "#b13e53")
    put(img, ax + 2, ay - 10, LAMP)
    put(img, ax, ay - 12, LAMP)
    return finish(img)


def shop_age(walls, roof, stripe, pale, seed):
    """The shop of a later age: the same counter and awning in other walls, roof and colours."""
    img, cx, yb = canvas(34, 42)
    shadow(img, cx + 5, yb - 5, 12, 5)
    cuboid(img, cx, yb, 10, 10, 9, walls, seed)
    wall_rect(img, cx, yb, "left", 2, 9, 2, 5, GLASS)
    wall_rect(img, cx, yb, "left", 2, 9, 1, 2, WOOD[2])
    wall_rect(img, cx, yb, "left", 4, 5, 3, 5, LAMP)
    for d in range(1, 10):
        wall_rect(img, cx, yb, "left", d, d + 1, 5, 7, stripe if d % 2 else pale)
    wall_rect(img, cx, yb, "right", 3, 6, 0, 6, WOOD[0])
    wall_rect(img, cx, yb, "right", 4, 5, 0, 5, INK)
    wall_rect(img, cx, yb, "right", 7, 9, 3, 6, GLASS)
    pyramid(img, cx, yb, 10, 10, 9, 5, 2, roof, seed + 1)
    return finish(img)


def works_age(walls, roof, pipe, tall, seed, smoke=False):
    """The workshop of a later age: a longer shed, a lit door and a chimney that grows with the age."""
    img, cx, yb = canvas(34, 56)
    shadow(img, cx + 6, yb - 6, 14, 6)
    cuboid(img, cx, yb, 12, 12, 9, walls, seed)
    wall_rect(img, cx, yb, "left", 4, 9, 0, 6, WOOD[0])
    wall_rect(img, cx, yb, "left", 5, 8, 0, 5, "#ef7d57")
    wall_rect(img, cx, yb, "left", 6, 7, 0, 3, LAMP)
    for d in (2, 5, 8):
        wall_rect(img, cx, yb, "right", d, d + 2, 4, 7, GLASS)
    pyramid(img, cx, yb, 12, 12, 9, 5, 1, roof, seed + 1)
    stack(img, cx, yb, 9, 3, 9 + 2, tall, pipe, smoke)
    stack(img, cx, yb, 9, 3, 9 + 2, tall, pipe)
    return finish(img)


def mini_block(hw, h, walls, seed):
    img, cx, yb = canvas(20, 26)
    cuboid(img, cx, yb, hw, hw, h, walls, seed, top=STONE)
    return finish(img)


def site(hw, post, size=(34, 30)):
    img, cx, yb = canvas(*size)
    cuboid(img, cx, yb, hw, hw, 2, ROCK, 3, top=SOIL)
    tops = []
    for al, be in ((0, hw), (0, 0), (hw, 0), (hw, hw)):
        x, y = P(cx, yb, al, be, 2)
        x = int(round(x)) - (1 if al == 0 and be == 0 else 0)
        vline(img, x, y - post, y - 1, WOOD[2])
        vline(img, x - 1 if x > cx else x + 1, y - post, y - 1, WOOD[0])
        tops.append((x, int(y - post)))
    im = Image.fromarray(img)
    d = ImageDraw.Draw(im)
    for (x0, y0), (x1, y1) in zip(tops, tops[1:]):
        d.line((x0, y0, x1, y1), fill=tuple(int(v) for v in C(WOOD[3])))
    d.line((tops[0][0], tops[0][1] + post // 2, tops[1][0], tops[1][1] + post // 2), fill=tuple(int(v) for v in C(WOOD[1])))
    img = np.array(im)
    x, y = P(cx, yb, hw * 0.6, hw * 0.5, 2)
    hline(img, x - 2, x + 2, y, THATCH[3])
    hline(img, x - 1, x + 3, y - 1, THATCH[2])
    return finish(img)


def tree(kind):
    img, cx, yb = canvas(20, 28)
    shadow(img, cx + 3, yb - 2, 6, 2.5)
    vline(img, cx - 1, yb - 6, yb - 1, WOOD[1])
    vline(img, cx, yb - 6, yb - 1, WOOD[0])
    if kind == 1:
        ball(img, cx + 3, yb - 9, 4.5, 4.0, LEAF)
        ball(img, cx - 1, yb - 14, 6.5, 6.5, LEAF)
        put(img, cx - 3, yb - 17, LEAF[4])
    else:
        ball(img, cx, yb - 8, 5.0, 4.5, PINE)
        ball(img, cx, yb - 13, 4.0, 5.0, PINE)
        ball(img, cx, yb - 19, 2.6, 4.5, PINE)
    return finish(img)


def boulder():
    img, cx, yb = canvas(24, 16)
    shadow(img, cx + 3, yb - 1, 8, 2.5)
    ball(img, cx + 4, yb - 3, 4.5, 3.5, ROCK)
    ball(img, cx - 2, yb - 5, 6.5, 5.0, ROCK)
    put(img, cx - 5, yb - 2, LEAF[2])
    put(img, cx - 6, yb - 2, LEAF[3])
    return finish(img)


def well():
    img, cx, yb = canvas(22, 26)
    shadow(img, cx + 3, yb - 3, 7, 3)
    cuboid(img, cx, yb, 6, 6, 4, ROCK, 5, top=["#29366f", "#29366f", "#3a80cf"])
    ys, xs = grid(img.shape[:2])
    p, q = xs + 0.5 - cx, yb - (ys + 0.5)
    al, be = (q - 4) + p / 2, (q - 4) - p / 2
    rim = (al >= 0) & (al < 6) & (be >= 0) & (be < 6) & ~((al >= 1.2) & (al < 4.8) & (be >= 1.2) & (be < 4.8))
    img[rim] = C(ROCK[4])
    for x in (cx - 6, cx + 5):
        vline(img, x, yb - 17, yb - 7, WOOD[2 if x < cx else 0])
    hline(img, cx - 7, cx + 6, yb - 18, WOOD[3])
    hline(img, cx - 6, cx + 5, yb - 17, WOOD[1])
    vline(img, cx - 1, yb - 16, yb - 11, "#f6e7c1")
    hline(img, cx - 2, cx, yb - 10, WOOD[3])
    hline(img, cx - 2, cx, yb - 9, WOOD[1])
    return finish(img)


def granary():
    img, cx, yb = canvas(70, 62)
    shadow(img, cx + 12, yb - 12, 30, 13)
    cuboid(img, cx, yb, 28, 28, 3, ROCK, 7, top=STONE)
    wy = yb - 5
    cuboid(img, cx, wy, 23, 23, 9, WOOD, 8)
    for d in range(3, 23, 4):
        wall_rect(img, cx, wy, "left", d, d + 1, 0, 9, WOOD[1])
        wall_rect(img, cx, wy, "right", d, d + 1, 0, 9, WOOD[0])
    wall_rect(img, cx, wy, "left", 9, 15, 0, 7, WOOD[0])
    wall_rect(img, cx, wy, "left", 10, 14, 0, 6, INK)
    pyramid(img, cx, wy, 23, 23, 9, 15, 2, THATCH, 9)
    for al, be in ((-2.5, 5), (-2.5, 9), (-3.5, 7)):
        x, y = P(cx, yb, al + 2, be, 3)
        ball(img, x, y - 2, 2.6, 2.4, PLASTER)
    return finish(img)


def hall():
    img, cx, yb = canvas(72, 76)
    shadow(img, cx + 12, yb - 13, 31, 14)
    cuboid(img, cx, yb, 30, 30, 3, ROCK, 11, top=STONE)
    wy = yb - 7
    cuboid(img, cx, wy, 23, 23, 13, PLASTER, 12)
    for side, dark in (("left", "#6b5a4a"), ("right", "#4a3d3a")):
        wall_rect(img, cx, wy, side, 1, 22, 1, 11, dark)
        for d in range(1, 23, 5):
            wall_rect(img, cx, wy, side, d, d + 2, 0, 12, PLASTER[4] if side == "left" else PLASTER[2])
    wall_rect(img, cx, wy, "left", 9, 14, 0, 9, WOOD[1])
    wall_rect(img, cx, wy, "left", 10, 13, 0, 8, INK)
    ax, ay = pyramid(img, cx, wy, 23, 23, 13, 14, 3, SHINGLE, 13)
    ax, ay = int(round(ax)), int(round(ay))
    vline(img, ax, ay - 11, ay, WOOD[1])
    for i, w in enumerate((6, 6, 5, 3)):
        hline(img, ax + 1, ax + w, ay - 11 + i, "#e43b44" if i < 3 else "#b13e53")
    put(img, ax + 2, ay - 10, "#ffcd75")
    put(img, ax, ay - 12, "#ffcd75")
    return finish(img)


def camp():
    """Lumber camp: an open-sided shed and a stack of logs."""
    img, cx, yb = canvas(34, 40)
    shadow(img, cx + 5, yb - 5, 13, 5)
    wy = yb - 4
    cuboid(img, cx + 2, wy, 8, 8, 5, WOOD, 21)
    wall_rect(img, cx + 2, wy, "left", 2, 6, 0, 4, INK)
    pyramid(img, cx + 2, wy, 8, 8, 5, 7, 2, REED, 22)
    # Logs lying toward the viewer, their cut ends pale.
    for row, (n, lift) in enumerate(((3, 0), (2, 3))):
        for k in range(n):
            x = cx - 12 + k * 4 + row * 2
            y = yb - 2 - lift - k
            hline(img, x, x + 5, y - 1, WOOD[3])
            hline(img, x, x + 5, y, WOOD[1])
            put(img, x, y - 1, "#e6d8b8")
            put(img, x, y, "#c9a074")
    return finish(img)


def quarry():
    """Quarry: a cut stone face with squared blocks and a hoist."""
    img, cx, yb = canvas(34, 40)
    shadow(img, cx + 5, yb - 5, 13, 5)
    cuboid(img, cx, yb, 12, 12, 3, ROCK, 23, top=STONE)
    cuboid(img, cx + 1, yb - 7, 7, 7, 6, ROCK, 24, top=STONE)
    cuboid(img, cx - 5, yb - 3, 4, 4, 3, PLASTER, 25, top=["#c9c2b0", "#e6d8b8", "#f6e7c1"])
    # The hoist: a post, an arm and a rope with a block on it.
    px = cx + 8
    vline(img, px, yb - 24, yb - 9, WOOD[1])
    vline(img, px + 1, yb - 24, yb - 9, WOOD[0])
    hline(img, px - 7, px, yb - 25, WOOD[3])
    hline(img, px - 7, px, yb - 24, WOOD[1])
    vline(img, px - 7, yb - 23, yb - 18, "#f6e7c1")
    hline(img, px - 8, px - 6, yb - 17, STONE[2])
    hline(img, px - 8, px - 6, yb - 16, STONE[0])
    return finish(img)


def mine():
    """Mine: a rock mound with a timbered mouth and a cart of ore."""
    img, cx, yb = canvas(34, 40)
    shadow(img, cx + 5, yb - 5, 13, 5)
    ball(img, cx + 3, yb - 9, 11, 8.5, ROCK)
    ball(img, cx - 5, yb - 7, 7, 6, ROCK)
    # The mouth.
    for x in range(cx - 4, cx + 3):
        vline(img, x, yb - 11, yb - 4, INK)
    vline(img, cx - 5, yb - 12, yb - 4, WOOD[3])
    vline(img, cx + 3, yb - 12, yb - 4, WOOD[1])
    hline(img, cx - 6, cx + 4, yb - 13, WOOD[3])
    hline(img, cx - 6, cx + 4, yb - 12, WOOD[1])
    # The cart.
    hline(img, cx - 13, cx - 8, yb - 5, "#c98a12")
    hline(img, cx - 12, cx - 9, yb - 6, "#ffcd75")
    hline(img, cx - 13, cx - 8, yb - 4, WOOD[2])
    hline(img, cx - 13, cx - 8, yb - 3, WOOD[0])
    put(img, cx - 12, yb - 2, INK)
    put(img, cx - 9, yb - 2, INK)
    return finish(img)


def workshop():
    """Workshop: a plastered hall with a tall brick chimney and a lit forge door."""
    img, cx, yb = canvas(34, 44)
    shadow(img, cx + 6, yb - 6, 14, 6)
    cuboid(img, cx, yb, 12, 12, 8, MUD, 26)
    wall_rect(img, cx, yb, "left", 4, 9, 0, 6, WOOD[0])
    wall_rect(img, cx, yb, "left", 5, 8, 0, 5, "#ef7d57")
    wall_rect(img, cx, yb, "left", 6, 7, 0, 3, "#ffcd75")
    wall_rect(img, cx, yb, "right", 3, 5, 3, 6, "#29366f")
    wall_rect(img, cx, yb, "right", 8, 10, 3, 6, "#29366f")
    ax, ay = pyramid(img, cx, yb, 12, 12, 8, 7, 2, SHINGLE, 27)
    # The chimney stands behind the ridge.
    kx = int(round(ax)) + 5
    for x, col in ((kx, SHINGLE[3]), (kx + 1, SHINGLE[2]), (kx + 2, SHINGLE[0])):
        vline(img, x, ay - 9, ay + 3, col)
    hline(img, kx - 1, kx + 3, ay - 10, ROCK[3])
    for x, y in ((kx + 1, ay - 12), (kx + 2, ay - 14), (kx + 1, ay - 16), (kx + 3, ay - 17)):
        put(img, x, y, "#c9c2b0")
        put(img, x + 1, y, "#f4f4f4")
    return finish(img)


def shop():
    """Shop: a small house with a striped awning over its counter."""
    img, cx, yb = canvas(34, 40)
    shadow(img, cx + 5, yb - 5, 12, 5)
    cuboid(img, cx, yb, 10, 10, 8, PLASTER, 28)
    wall_rect(img, cx, yb, "left", 2, 9, 2, 5, "#29366f")
    wall_rect(img, cx, yb, "left", 2, 9, 1, 2, WOOD[2])
    for d in range(1, 10):
        wall_rect(img, cx, yb, "left", d, d + 1, 5, 7, "#e43b44" if d % 2 else "#f6e7c1")
        # The awning's front edge hangs a pixel out from the wall.
        x = cx - 2 - d
        fl = int(yb - 0.5 - (d + 0.5) / 2) - 4
        put(img, x, fl, "#b13e53" if d % 2 else "#c9c2b0")
    wall_rect(img, cx, yb, "right", 3, 6, 0, 6, WOOD[0])
    wall_rect(img, cx, yb, "right", 4, 5, 0, 5, INK)
    pyramid(img, cx, yb, 10, 10, 8, 6, 2, REED, 29)
    return finish(img)


def storehouse():
    """Storehouse: a long stone-footed barn with wide doors and crates outside."""
    img, cx, yb = canvas(70, 62)
    shadow(img, cx + 12, yb - 12, 30, 13)
    cuboid(img, cx, yb, 28, 28, 3, ROCK, 31, top=STONE)
    wy = yb - 5
    cuboid(img, cx, wy, 23, 23, 11, ROCK, 32)
    for side in ("left", "right"):
        wall_rect(img, cx, wy, side, 0, 23, 9, 11, WOOD[2 if side == "left" else 0])
    wall_rect(img, cx, wy, "left", 7, 17, 0, 8, WOOD[1])
    wall_rect(img, cx, wy, "left", 8, 16, 0, 7, WOOD[0])
    wall_rect(img, cx, wy, "left", 12, 13, 0, 7, INK)
    wall_rect(img, cx, wy, "right", 5, 8, 5, 8, "#29366f")
    wall_rect(img, cx, wy, "right", 14, 17, 5, 8, "#29366f")
    pyramid(img, cx, wy, 23, 23, 11, 12, 2, SHINGLE, 33)
    for al, be, col in ((-1.5, 4, WOOD), (-1.5, 9, WOOD), (-2.5, 6.5, MUD)):
        x, y = P(cx, yb, al + 2, be, 3)
        cuboid(img, int(round(x)), int(round(y)), 3, 3, 3, col, 34, top=[col[2], col[3], col[4]])
    return finish(img)


def big(walls, roof, seed, wh=11, rh=12, foot=STONE):
    """The shared body of a 2x2 building: a stone footing, walls and a hipped roof. Returns what the details need."""
    img, cx, yb = canvas(70, 70)
    shadow(img, cx + 12, yb - 12, 30, 13)
    cuboid(img, cx, yb, 28, 28, 3, ROCK, seed, top=foot)
    wy = yb - 5
    cuboid(img, cx, wy, 23, 23, wh, walls, seed + 1)
    apex = pyramid(img, cx, wy, 23, 23, wh, rh, 2, roof, seed + 2) if roof is not None else None
    return img, cx, yb, wy, apex


def school():
    """School: pale walls under a slate roof, a row of tall windows and a bell on the ridge."""
    img, cx, yb, wy, (ax, ay) = big(PLASTER, SLATE, 41, wh=12, rh=11)
    for d in (3, 9, 15):
        wall_rect(img, cx, wy, "right", d, d + 3, 3, 10, "#29366f")
        wall_rect(img, cx, wy, "right", d, d + 1, 3, 10, "#ffcd75")
    wall_rect(img, cx, wy, "left", 9, 15, 0, 9, WOOD[1])
    wall_rect(img, cx, wy, "left", 10, 14, 0, 8, INK)
    for d in (2, 18):
        wall_rect(img, cx, wy, "left", d, d + 3, 4, 9, "#29366f")
    ax, ay = int(round(ax)), int(round(ay))
    # The bell cote.
    for x in (ax - 3, ax + 2):
        vline(img, x, ay - 7, ay, WOOD[2])
    hline(img, ax - 4, ax + 3, ay - 8, SLATE[3])
    hline(img, ax - 3, ax + 2, ay - 9, SLATE[4])
    hline(img, ax - 1, ax, ay - 5, GILT[3])
    hline(img, ax - 2, ax + 1, ay - 4, GILT[2])
    hline(img, ax - 2, ax + 1, ay - 3, GILT[1])
    return finish(img)


def barracks():
    """Barracks: a square stone keep with a walk along the top, teeth at the edge and a red banner."""
    img, cx, yb, wy, _ = big(ROCK, None, 44, wh=15)
    ys, xs = grid(img.shape[:2])
    p_, q_ = xs + 0.5 - cx, wy - (ys + 0.5)
    al, be = (q_ - 15) + p_ / 2, (q_ - 15) - p_ / 2
    top = (al >= 0) & (al < 23) & (be >= 0) & (be < 23)
    tex(img, top, STONE, 45, 0.12, 0.92)
    # Teeth along the two edges that face the viewer.
    for d in range(0, 23, 4):
        wall_rect(img, cx, wy, "left", d, d + 2, 15, 18, ROCK[4])
        wall_rect(img, cx, wy, "right", d, d + 2, 15, 18, ROCK[2])
    wall_rect(img, cx, wy, "left", 8, 15, 0, 10, WOOD[1])
    wall_rect(img, cx, wy, "left", 9, 14, 0, 9, WOOD[0])
    wall_rect(img, cx, wy, "left", 11, 12, 0, 9, INK)
    for d in (4, 11, 18):
        wall_rect(img, cx, wy, "right", d, d + 1, 6, 11, INK)
    fx_, fy_ = P(cx, wy, 11, 11, 15)
    fx_, fy_ = int(round(fx_)), int(round(fy_))
    vline(img, fx_, fy_ - 16, fy_, WOOD[1])
    for i, w in enumerate((7, 7, 6, 4)):
        hline(img, fx_ + 1, fx_ + w, fy_ - 16 + i, "#e43b44" if i < 3 else "#b13e53")
    put(img, fx_ + 3, fy_ - 15, "#ffcd75")
    return finish(img)


def exchange():
    """Trade hall: an open arcade under a green copper roof, with bales and striped cloth out front."""
    img, cx, yb, wy, _ = big(MUD, COPPER, 47, wh=11, rh=10)
    for side in ("left", "right"):
        for d in (2, 9, 16):
            wall_rect(img, cx, wy, side, d, d + 5, 0, 8, INK)
            wall_rect(img, cx, wy, side, d, d + 5, 8, 9, WOOD[2 if side == "left" else 0])
        for d in (0, 7, 14, 21):
            wall_rect(img, cx, wy, side, d, d + 2, 0, 10, PLASTER[4 if side == "left" else 2])
    for d in range(2, 21):
        wall_rect(img, cx, wy, "left", d, d + 1, 9, 11, "#e43b44" if (d // 2) % 2 else "#f6e7c1")
    for al, be, col in ((-1.5, 5, GILT), (-1.5, 10, BRICK), (-2.5, 15, WOOD)):
        x, y = P(cx, yb, al + 2, be, 3)
        cuboid(img, int(round(x)), int(round(y)), 3, 3, 3, col, 48, top=[col[2], col[3], col[4]])
    return finish(img)


def port():
    """Port: a boathouse of dark timber, a mast with a furled sail, and barrels on the quay."""
    img, cx, yb, wy, _ = big(WOOD, REED, 51, wh=9, rh=11, foot=["#8a6a42", "#b08d5a", "#c7a36c"])
    for d in range(2, 23, 3):
        wall_rect(img, cx, wy, "right", d, d + 1, 0, 9, WOOD[0])
    wall_rect(img, cx, wy, "left", 5, 18, 0, 7, INK)
    wall_rect(img, cx, wy, "left", 5, 18, 7, 8, WOOD[3])
    # A boat's prow in the dark of the door.
    wall_rect(img, cx, wy, "left", 9, 14, 0, 3, BRICK[2])
    wall_rect(img, cx, wy, "left", 10, 13, 3, 4, BRICK[3])
    mx, my = P(cx, yb, 26, 3, 3)
    mx, my = int(round(mx)), int(round(my))
    vline(img, mx, my - 30, my, WOOD[2])
    vline(img, mx + 1, my - 30, my, WOOD[0])
    hline(img, mx - 6, mx + 7, my - 26, WOOD[3])
    for i in range(4):
        hline(img, mx - 5 + i, mx + 6 - i, my - 25 + i, "#f6e7c1" if i < 3 else "#c9c2b0")
    put(img, mx, my - 31, "#e43b44")
    put(img, mx + 1, my - 31, "#e43b44")
    put(img, mx + 2, my - 31, "#e43b44")
    for al, be in ((3, 26), (8, 26)):
        x, y = P(cx, yb, al, be, 3)
        ball(img, x, y - 3, 2.6, 3.2, WOOD)
        hline(img, x - 2, x + 1, y - 3, ROCK[1])
    return finish(img)


def healer():
    """Healer's house: white walls, a green roof and bunches of herbs drying by the door."""
    img, cx, yb = canvas(34, 40)
    shadow(img, cx + 5, yb - 5, 12, 5)
    cuboid(img, cx, yb, 11, 11, 8, PLASTER, 54)
    wall_rect(img, cx, yb, "left", 4, 8, 0, 6, WOOD[1])
    wall_rect(img, cx, yb, "left", 5, 7, 0, 5, INK)
    for d in (1, 9):
        wall_rect(img, cx, yb, "left", d, d + 1, 3, 7, LEAF[3])
        wall_rect(img, cx, yb, "left", d, d + 1, 2, 3, LEAF[1])
    wall_rect(img, cx, yb, "right", 3, 5, 3, 6, "#29366f")
    wall_rect(img, cx, yb, "right", 7, 9, 3, 6, "#29366f")
    ax, ay = pyramid(img, cx, yb, 11, 11, 8, 8, 2, COPPER, 55)
    # A herb garden in a box at the corner.
    hline(img, cx + 7, cx + 12, yb - 3, LEAF[4])
    hline(img, cx + 7, cx + 12, yb - 2, LEAF[2])
    hline(img, cx + 7, cx + 12, yb - 1, WOOD[1])
    return finish(img)


def watch():
    """Watch post: a stone tower with a timber lookout under a slate cap, and a red pennant."""
    img, cx, yb = canvas(34, 54)
    shadow(img, cx + 5, yb - 4, 11, 5)
    by = yb - 2
    cuboid(img, cx, by, 7, 7, 17, ROCK, 61)
    wall_rect(img, cx, by, "left", 2, 5, 0, 6, WOOD[1])
    wall_rect(img, cx, by, "left", 3, 4, 0, 5, INK)
    wall_rect(img, cx, by, "right", 3, 4, 9, 13, "#29366f")
    ly = by - 16
    cuboid(img, cx, ly, 9, 9, 5, WOOD, 62)
    wall_rect(img, cx, ly, "left", 2, 7, 2, 4, INK)
    wall_rect(img, cx, ly, "right", 2, 7, 2, 4, INK)
    ax, ay = pyramid(img, cx, ly, 9, 9, 5, 6, 1, SLATE, 63)
    ax, ay = int(round(ax)), int(round(ay))
    vline(img, ax, ay - 8, ay, WOOD[1])
    for i, w in enumerate((5, 4, 2)):
        hline(img, ax + 1, ax + w, ay - 8 + i, "#e43b44" if i < 2 else "#b13e53")
    return finish(img)


def mini_watch():
    img, cx, yb = canvas(20, 30)
    cuboid(img, cx, yb - 1, 3, 3, 9, ROCK, 61)
    cuboid(img, cx, yb - 9, 4, 4, 2, WOOD, 62)
    pyramid(img, cx, yb - 9, 4, 4, 2, 3, 0, SLATE, 63)
    return finish(img)


def monument():
    """Monument: a pale stone needle on a stepped base, tipped with gold."""
    img, cx, yb = canvas(34, 56)
    shadow(img, cx + 5, yb - 4, 12, 5)
    cuboid(img, cx, yb, 11, 11, 3, ROCK, 57, top=STONE)
    cuboid(img, cx, yb - 4, 7, 7, 3, ROCK, 58, top=STONE)
    cuboid(img, cx, yb - 9, 3, 3, 26, PLASTER, 59)
    pyramid(img, cx, yb - 9, 3, 3, 26, 5, 0, GILT, 60)
    return finish(img)


def mini_flat(walls, seed, flag=True):
    """A small flat-topped keep for the overview."""
    img, cx, yb = canvas(36, 36)
    cuboid(img, cx, yb, 14, 14, 1, ROCK, seed, top=STONE)
    wy = yb - 3
    cuboid(img, cx, wy, 11, 11, 8, walls, seed + 1, top=STONE)
    if flag:
        fx_, fy_ = P(cx, wy, 5, 5, 8)
        fx_, fy_ = int(round(fx_)), int(round(fy_))
        vline(img, fx_, fy_ - 6, fy_, WOOD[1])
        hline(img, fx_ + 1, fx_ + 3, fy_ - 6, "#e43b44")
        hline(img, fx_ + 1, fx_ + 3, fy_ - 5, "#e43b44")
    return finish(img)


def mini_port():
    img, cx, yb = canvas(36, 40)
    cuboid(img, cx, yb, 14, 14, 1, ROCK, 51, top=["#8a6a42", "#b08d5a", "#c7a36c"])
    wy = yb - 3
    cuboid(img, cx, wy, 11, 11, 4, WOOD, 52)
    pyramid(img, cx, wy, 11, 11, 4, 6, 1, REED, 53)
    mx, my = P(cx, yb, 13, 1, 1)
    mx, my = int(round(mx)), int(round(my))
    vline(img, mx, my - 15, my, WOOD[2])
    hline(img, mx - 3, mx + 3, my - 13, "#f6e7c1")
    hline(img, mx - 2, mx + 2, my - 12, "#f6e7c1")
    return finish(img)


def mini_monument():
    img, cx, yb = canvas(20, 30)
    cuboid(img, cx, yb, 5, 5, 2, ROCK, 57, top=STONE)
    cuboid(img, cx, yb - 3, 2, 2, 13, PLASTER, 59)
    put(img, cx - 1, yb - 18, GILT[3])
    put(img, cx, yb - 18, GILT[2])
    return finish(img)


def mini_camp():
    img, cx, yb = canvas(20, 20)
    cuboid(img, cx + 1, yb - 1, 4, 4, 2, WOOD, 21)
    pyramid(img, cx + 1, yb - 1, 4, 4, 2, 4, 1, REED, 22)
    hline(img, cx - 6, cx - 3, yb - 1, WOOD[1])
    hline(img, cx - 5, cx - 2, yb - 2, WOOD[3])
    return finish(img)


def mini_quarry():
    img, cx, yb = canvas(20, 20)
    cuboid(img, cx, yb, 6, 6, 1, ROCK, 23, top=STONE)
    cuboid(img, cx + 1, yb - 3, 3, 3, 3, ROCK, 24, top=STONE)
    vline(img, cx + 4, yb - 11, yb - 5, WOOD[1])
    hline(img, cx + 1, cx + 4, yb - 12, WOOD[3])
    return finish(img)


def mini_mine():
    img, cx, yb = canvas(20, 20)
    ball(img, cx + 1, yb - 4, 5.5, 4.2, ROCK)
    for x in (cx - 2, cx - 1, cx):
        vline(img, x, yb - 5, yb - 2, INK)
    hline(img, cx - 3, cx + 1, yb - 6, WOOD[3])
    return finish(img)


def mini_works():
    img, cx, yb = canvas(20, 22)
    cuboid(img, cx, yb, 6, 6, 4, MUD, 26)
    ax, ay = pyramid(img, cx, yb, 6, 6, 4, 4, 1, SHINGLE, 27)
    kx = int(round(ax)) + 2
    vline(img, kx, ay - 5, ay + 1, SHINGLE[3])
    vline(img, kx + 1, ay - 5, ay + 1, SHINGLE[0])
    put(img, kx + 1, ay - 7, "#f4f4f4")
    return finish(img)


def mini_shop():
    img, cx, yb = canvas(20, 20)
    cuboid(img, cx, yb, 5, 5, 4, PLASTER, 28)
    for d in range(0, 5):
        wall_rect(img, cx, yb, "left", d, d + 1, 2, 4, "#e43b44" if d % 2 else "#f6e7c1")
    pyramid(img, cx, yb, 5, 5, 4, 4, 1, REED, 29)
    return finish(img)


def mini_home(hw, h, rh, walls, roof, seed):
    img, cx, yb = canvas(20, 20)
    cuboid(img, cx, yb, hw, hw, h, walls, seed)
    pyramid(img, cx, yb, hw, hw, h, rh, 1, roof, seed)
    return finish(img)


def mini_site():
    img, cx, yb = canvas(16, 12)
    cuboid(img, cx, yb, 5, 5, 1, ROCK, 3, top=SOIL)
    for x in (cx - 5, cx - 1, cx + 4):
        vline(img, x, yb - 7, yb - 3, WOOD[2])
    return finish(img)


def mini_tree(kind):
    img, cx, yb = canvas(12, 14)
    vline(img, cx - 1, yb - 3, yb - 1, WOOD[0])
    if kind == 1:
        ball(img, cx - 0.5, yb - 6, 3.6, 3.4, LEAF)
    else:
        ball(img, cx - 0.5, yb - 7, 2.6, 4.6, PINE)
    return finish(img)


def mini_boulder():
    img, cx, yb = canvas(12, 8)
    ball(img, cx, yb - 2.5, 3.6, 2.6, ROCK)
    return finish(img)


def mini_well():
    img, cx, yb = canvas(12, 12)
    cuboid(img, cx, yb, 3, 3, 2, ROCK, 5, top=["#29366f", "#3a80cf", "#3a80cf"])
    hline(img, cx - 3, cx + 2, yb - 8, WOOD[3])
    vline(img, cx - 3, yb - 7, yb - 4, WOOD[2])
    vline(img, cx + 2, yb - 7, yb - 4, WOOD[0])
    return finish(img)


def mini_big(walls, roof, flag, seed):
    img, cx, yb = canvas(36, 36)
    cuboid(img, cx, yb, 14, 14, 1, ROCK, seed, top=STONE)
    wy = yb - 3
    cuboid(img, cx, wy, 11, 11, 5, walls, seed + 1)
    ax, ay = pyramid(img, cx, wy, 11, 11, 5, 7, 1, roof, seed + 2)
    if flag:
        ax, ay = int(round(ax)), int(round(ay))
        vline(img, ax, ay - 6, ay, WOOD[1])
        hline(img, ax + 1, ax + 3, ay - 6, "#e43b44")
        hline(img, ax + 1, ax + 3, ay - 5, "#e43b44")
    return finish(img)


# ---------------------------------------------------------------- icons

ICON_COLORS = {
    "O": INK, "Y": "#e6b422", "W": "#ffcd75", "D": "#b9801f", "S": "#f5c9a0", "B": "#41a6f6", "N": "#29366f",
    "G": "#38b764", "R": "#e43b44", "K": "#b13e53", "C": "#f6e7c1", "T": "#c9a074", "L": "#a7f070",
    "X": "#6b4a30", "H": "#f4f4f4", "A": "#b8c4cc",
}
ICONS = {
    "i_gold": ["..OOOOO..", ".OYYYYYO.", "OYYWWYYDO", "OYWYYYYDO", "OYWYYYYDO", "OYYYYYYDO", "OYYYYDDDO", ".OYDDDDO.", "..OOOOO.."],
    "i_pop": ["...OOO...", "..OSSSO..", "..OSSSO..", "...OOO...", "..OBBBO..", ".OBBBBBO.", ".OBBBBNO.", ".OBBBNNO.", "..OOOOO.."],
    "i_food": ["....O.O..", "...OYOYO.", "..OYOWOYO", "...OYOYO.", "..OYOWOYO", "...OYOYO.", "....OGO..", "...OGGO..", "....OO..."],
    "i_happy": ["..OOOOO..", ".OWWWWYO.", "OWWYYYYYO", "OWOYYYOYO", "OYYYYYYYO", "OYOYYYODO", "OYYOOODDO", ".OYYDDDO.", "..OOOOO.."],
    "i_time": ["OOOOOOOOO", ".OCCCCCO.", ".OTTTTTO.", "..OTTTO..", "...OTO...", "..OCTCO..", ".OCCTCCO.", ".OTTTTTO.", "OOOOOOOOO"],
    "i_clear": [".........", ".RR...RR.", ".RRR.RRR.", "..RRRRR..", "...RKR...", "..RRRRR..", ".RRK.KRR.", ".KK...KK.", "........."],
    "i_ledger": [".OOOOOOO.", "OCCCCCCCO", ".OCDDDCO.", ".OCCCCCO.", ".OCDDDCO.", ".OCCCCCO.", ".OCDDCCO.", "OCCCCCCTO", ".OOOOOOO."],
    "i_alert": ["..OOOOO..", ".ORRRRRO.", "ORRRWRRRO", "ORRRWRRRO", "ORRRWRRRO", "ORRRRRRRO", "ORRRWRRRO", ".ORRRRRO.", "..OOOOO.."],
    "i_point": ["O........", "OO.......", "OHO......", "OHHO.....", "OHHHO....", "OHHHHO...", "OHHHHHO..", "OHHOOOO..", "OOO......"],
    "i_gov": [".........", "Y...Y...Y", "YY.YYY.YY", "YYYYYYYYY", "DYYYYYYYD", "OOOOOOOOO", "YRYYBYYRY", "OOOOOOOOO", "........."],
    "i_timber": [".........", "..OOOOOO.", ".OTXXXXXO", "OCTOXXXXO", "OTCOOOOO.", ".OOTXXXXO", ".OCTOXXXO", ".OTCOOOO.", "..OO....."],
    "i_stone": [".........", "...OOOO..", "..OHHHAO.", ".OHHHAAAO", ".OHAAAAAO", "OHHAAOOAO", "OHAAAOAAO", "OAAAAAAAO", ".OOOOOOO."],
    "i_ore": [".........", "...OOOO..", "..OAAAXO.", ".OAWYAXXO", ".OAYDAXXO", "OAAAAWYXO", "OAXXAYDXO", "OXXXXXXXO", ".OOOOOOO."],
    "i_wares": [".........", ".OOOOOOO.", "OTTTDTTTO", "OTTTDTTTO", "ODDDDDDDO", "OXXXDXXXO", "OXXXDXXXO", "OXXXDXXXO", ".OOOOOOO."],
    "i_lore": [".........", "OOOO.OOOO", "OCCCOCCCO", "OCDCOCDCO", "OCCCOCCCO", "OCDCOCDCO", "OCCCOCCCO", "OOOOOOOOO", "........."],
}

# The tray's Town tab and the Clear tool: sixteen units square, in the icon colours.
BIG = {
    "t_ledger": ["................", "................", "..OOOOOO.OOOOOO.", ".OCCCCCCOCCCCCCO", ".OCXXXXCOCXXXXCO", ".OCCCCCCOCCCCCCO", ".OCXXXCCOCXXXXCO", ".OCCCCCCOCCCCCCO", ".OCXXXXCOCXXCCCO", ".OCCCCCCOCCCCCCO", ".OCXXCCCOCYYYYCO", ".OCCCCCCOCCCCCCO", ".OOOOOOOOOOOOOOO", ".OKKKKKKOKKKKKKO", "..OOOOOO.OOOOOO.", "................"],
    "t_alerts": ["................", ".......OO.......", "......OYYO......", ".....OYYYYO.....", "....OYWYYYDO....", "....OYWYYYDO....", "...OYWYYYYYDO...", "...OYWYYYYYDO...", "...OYWYYYYYDO...", "..OYWYYYYYYYDO..", "..OYYYYYYYYYDO..", ".OYYYYYYYYYYYDO.", ".OOOOOOOOOOOOOO.", "......ORRO......", ".......OO.......", "................"],
    "t_study": ["................", ".....OOOOOO.....", "......OHHO......", "......OHHO......", "......OHHO......", "......OHHO......", ".....OHHHHO.....", "....OHHHHHHO....", "....OBBBBBBO....", "...OBBHBBBBBO...", "...OBBBBBHBBO...", "..OBBBBBBBBBBO..", "..OBBHBBBBBBNO..", "..ONNNNNNNNNNO..", "...OOOOOOOOOO...", "................"],
    "t_govern": ["................", "................", "..O....OO....O..", ".OYO..OYYO..OYO.", ".OYO..OYYO..OYO.", ".OYYO.OYYO.OYYO.", ".OYYYOYYYYOYYYO.", ".OYWYYYWYYYYWDO.", ".OYWYYYWYYYYYDO.", ".OYYYYYYYYYYDDO.", ".OOOOOOOOOOOOOO.", ".ORYYBYYGYYRYDO.", ".OYYYYYYYYYYDDO.", ".OOOOOOOOOOOOOO.", "................", "................"],
    "t_lesson": ["................", "..OOOOOOOOOOOO..", ".OCCCCCCCCCCCTO.", ".OTOOOOOOOOOOTO.", "..OCCCCCCCCCCO..", "..OCXXXXXXXCCO..", "..OCCCCCCCCCCO..", "..OCXXXXXCCCCO..", "..OCCCCCCCCCCO..", "..OCXXXXXXXXCO..", "..OCCCCCCCCCCO..", "..OCXXXXCCRRCO..", ".OOOOOOOOOORRO..", ".OCCCCCCCCCCTO..", "..OOOOOOOOOOO...", "................"],
    "t_end": ["................", "..OOOOOOOOOOOO..", "..OXXXXXXXXXXO..", "...OHHHHHHHHO...", "...OHYYYYYYHO...", "....OHYYYYHO....", ".....OHYYHO.....", "......OYYO......", "......OHYO......", ".....OHHYHO.....", "....OHHYYHHO....", "...OHHYYYYHHO...", "...OHYYYYYYHO...", "..OXXXXXXXXXXO..", "..OOOOOOOOOOOO..", "................"],
    "t_clear": ["................", "................", "..OO........OO..", ".ORRO......ORRO.", ".ORRRO....ORRRO.", "..ORRRO..ORRRO..", "...ORRROORRRO...", "....ORRRRRRO....", ".....ORRRRO.....", "....ORRRRRRO....", "...ORRROORRRO...", "..ORRRO..ORRRO..", ".ORRRO....ORRRO.", ".ORRO......ORRO.", "..OO........OO..", "................"],
}


# World-map pieces. The shield and dice are white so the game can tint them; the w_ch charges sit on a shield.
WORLD = {
    "w_shield": ["OOOOOOOOOOO", "OHHHHHHHAAO", "OHHHHHHHAAO", "OHHHHHHHAAO", "OHHHHHHHAAO", "OHHHHHHHAAO", "OHHHHHHHAAO",
                 "OHHHHHHAAAO", ".OHHHHHAAO.", ".OHHHHAAAO.", "..OHHAAAO..", "...OAAAO...", "....OOO...."],
    "w_ch1": ["C.C.C.C", "C.C.C.C", "CCCCCCC", "CCCCCCC", ".CCCCC.", ".......", "......."],
    "w_ch2": [".CCCCC.", "C.....C", "C.CCC.C", "C.CCC.C", "C.....C", ".CCCCC.", "......."],
    "w_ch3": ["...C...", "...C...", "...C...", "...C...", ".CCCCC.", "...C...", "...C..."],
    "w_ch4": ["...C...", "..CCC..", "CCCCCCC", ".CCCCC.", ".CC.CC.", "CC...CC", "......."],
    "w_ch5": ["....CC.", "...CCCC", "..CCCC.", ".CCCC..", ".CCC...", "C......", "......."],
    "w_ch6": ["C.C.C..", "CCCCC..", "CCCCC..", ".CCC...", ".CCC...", "CCCCC..", "......."],
    "w_ch7": ["..CCC..", "...C...", "CCCCCCC", "...C...", "C..C..C", "C..C..C", ".CCCCC."],
    "w_ch8": ["..CCC..", ".CC....", "CC.....", "CC.....", "CC.....", ".CC....", "..CCC.."],
    "w_ch9": ["..CCC..", ".CCCCC.", "CCCCCCC", "CCCCCCC", "CCCCCCC", ".CCCCC.", "..CCC.."],
    "w_ch10": ["CCCCCCC", ".CCCCC.", "..CCC..", "...C...", "..CCC..", ".CCCCC.", "CCCCCCC"],
    "w_ch11": ["CC...CC", "CC...CC", ".......", "..CCC..", ".......", "CC...CC", "CC...CC"],
    "w_ch12": ["...C...", "..CCC..", ".CCCCC.", "CCCCCCC", ".CCCCC.", "..CCC..", "...C..."],
    "w_star": ["...O...", "..OWO..", "OOOYOOO", "OWYYYDO", ".OYYDO.", "OYDODDO", "OOO.OOO"],
    "w_town": ["...O...", "..ORO..", ".ORRRO.", "ORRRRRO", "OCCCCCO", "OCXCXCO", "OOOOOOO"],
    "w_tree": [".XXX.", "XXXXX", "XXXXX", ".XXX.", "..X..", "..X.."],
    "w_hill": ["..XXX..", ".X...X.", "X.....X"],
    "w_peak": ["....X....", "...X.X...", "..X.XXX..", ".X...X.X.", "X.......X"],
    "w_dune": ["..XX...", ".X..X..", "X....XX"],
}


def die(n):
    img = blank(16, 16)
    img[1:15, 1:15] = C("#f4f4f4")
    img[1, 2:14] = C("#ffffff")
    img[13:15, 1:15] = C("#b8c4cc")
    img[1:15, 13:15] = C("#b8c4cc")
    img[0, 2:14] = img[15, 2:14] = C(INK)
    img[2:14, 0] = img[2:14, 15] = C(INK)
    for y, x in ((1, 1), (1, 14), (14, 1), (14, 14)):
        img[y, x] = C(INK)
    # Pips are 2 px squares on a three-by-three grid.
    a, b, c = 3, 7, 10
    spots = {1: [(b, b)], 2: [(a, a), (c, c)], 3: [(a, a), (b, b), (c, c)], 4: [(a, a), (c, a), (a, c), (c, c)],
             5: [(a, a), (c, a), (b, b), (a, c), (c, c)], 6: [(a, a), (c, a), (a, b), (c, b), (a, c), (c, c)]}[n]
    for x, y in spots:
        img[y:y + 2, x:x + 2] = C(INK)
    return img


def icon(rows):
    img = blank(len(rows[0]), len(rows))
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch != ".":
                img[y, x] = C(ICON_COLORS[ch])
    return img


# ---------------------------------------------------------------- sheet

def build():
    s = {}
    for prefix, tw in (("", TW), ("o_", TW // 2)):
        for i in (1, 2, 3):
            s[f"{prefix}grass{i}"] = speckle(tw, GRASS, 10 + i)
        for i in (1, 2):
            s[f"{prefix}sand{i}"] = speckle(tw, SAND, 20 + i, 0.1, 0.9)
            s[f"{prefix}water{i}"] = water(tw, i)
        s[f"{prefix}rock1"] = speckle(tw, STONE, 31, 0.2, 0.85)
        s[f"{prefix}floor1"] = speckle(tw, FLOOR, 41, 0.2, 0.9)
        for stage in range(4):
            s[f"{prefix}crop{stage}"] = crop(tw, stage, 50 + stage)
        s[f"{prefix}plot_res"] = plot(tw, "#f6e7c1", 61)
        s[f"{prefix}plot_farm"] = plot(tw, "#77503a", 62)
        s[f"{prefix}plot_ind"] = plot(tw, "#ef7d57", 63)
        s[f"{prefix}plot_com"] = plot(tw, "#41a6f6", 64)
        for bits in range(16):
            s[f"{prefix}road{bits}"] = road(tw, bits, 70)
            s[f"{prefix}bridge{bits}"] = bridge(tw, bits, 80)
        for which in range(4):
            s[f"{prefix}fill{which}"] = corner(tw, which, 70)
        s[f"{prefix}tile"] = flat(tw, False)
        s[f"{prefix}ring"] = flat(tw, True)
    s["tree1"], s["tree2"], s["boulder"] = tree(1), tree(2), boulder()
    s["hut"] = home(8, 4, 11, 2, MUD, THATCH, 1)
    s["cottage"] = home(10, 7, 9, 2, MUD, REED, 2, windows=1)
    s["house"] = home(12, 10, 9, 2, PLASTER, SHINGLE, 3, windows=2, timber=True)
    s["townhouse"] = townhouse()
    s["o_townhouse"] = mini_home(6, 8, 4, BRICK, SLATE, 4)
    # The two later looks. The game picks one by the age a building was raised in (D.LOOK in crown/data.lua).
    s["hut2"] = home_age(8, 5, 9, ROCK, REED, 61, windows=0, tall=3)
    s["cottage2"] = home_age(10, 7, 10, ROCK, SHINGLE, 62)
    s["house2"] = home_age(12, 11, 10, BRICK, TILE, 63, windows=2, band=PLASTER)
    s["townhouse2"] = tall_home(PLASTER, WOOD, TILE, 64)
    s["hall2"] = hall_age(ROCK, ROCK, SLATE, 11, 65, battlements=True)
    s["shop2"] = shop_age(ROCK, SHINGLE, "#38b764", "#f6e7c1", 66)
    s["works2"] = works_age(ROCK, SLATE, BRICK, 10, 67)
    s["hut3"] = home_age(8, 6, 5, SOOT, SLATE, 71)
    s["cottage3"] = home_age(10, 9, 5, BRICK, SLATE, 72, windows=2, band=ROCK)
    s["house3"] = block(12, 13, CONCRETE, 73, 2)
    s["townhouse3"] = block(12, 23, SOOT, 74, 4)
    s["hall3"] = hall_age(BRICK, PLASTER, COPPER, 16, 75, clock=True)
    s["shop3"] = shop_age(BRICK, SLATE, "#41a6f6", "#f4f4f4", 76)
    s["works3"] = works_age(SOOT, STEEL, BRICK, 17, 77, smoke=True)
    s["o_hut2"], s["o_cottage2"] = mini_home(4, 2, 5, ROCK, REED, 61), mini_home(5, 3, 5, ROCK, SHINGLE, 62)
    s["o_house2"], s["o_townhouse2"] = mini_home(6, 5, 5, BRICK, TILE, 63), mini_home(6, 8, 5, PLASTER, TILE, 64)
    s["o_hall2"], s["o_hall3"] = mini_big(ROCK, SLATE, True, 65), mini_big(BRICK, COPPER, True, 75)
    s["o_shop2"], s["o_shop3"] = mini_home(5, 4, 3, ROCK, SHINGLE, 66), mini_home(5, 4, 3, BRICK, SLATE, 76)
    s["o_works2"], s["o_works3"] = mini_home(6, 4, 3, ROCK, SLATE, 67), mini_home(6, 5, 2, SOOT, STEEL, 77)
    s["o_hut3"], s["o_cottage3"] = mini_home(4, 3, 3, SOOT, SLATE, 71), mini_home(5, 4, 3, BRICK, SLATE, 72)
    s["o_house3"], s["o_townhouse3"] = mini_block(6, 6, CONCRETE, 73), mini_block(6, 11, SOOT, 74)
    s["site"] = site(10, 9)
    s["well"], s["granary"], s["hall"] = well(), granary(), hall()
    s["camp"], s["quarry"], s["mine"], s["works"], s["shop"], s["store"] = camp(), quarry(), mine(), workshop(), shop(), storehouse()
    s["o_camp"], s["o_quarry"], s["o_mine"], s["o_works"], s["o_shop"] = mini_camp(), mini_quarry(), mini_mine(), mini_works(), mini_shop()
    s["o_store"] = mini_big(ROCK, SHINGLE, False, 31)
    s["school"], s["barracks"], s["exchange"], s["port"] = school(), barracks(), exchange(), port()
    s["healer"], s["monument"] = healer(), monument()
    s["watch"], s["o_watch"] = watch(), mini_watch()
    s["o_school"] = mini_big(PLASTER, SLATE, False, 41)
    s["o_barracks"] = mini_flat(ROCK, 44)
    s["o_exchange"] = mini_big(MUD, COPPER, False, 47)
    s["o_port"] = mini_port()
    s["o_healer"] = mini_home(5, 4, 4, PLASTER, COPPER, 54)
    s["o_monument"] = mini_monument()
    s["o_tree1"], s["o_tree2"], s["o_boulder"] = mini_tree(1), mini_tree(2), mini_boulder()
    s["o_hut"] = mini_home(4, 2, 5, MUD, THATCH, 1)
    s["o_cottage"] = mini_home(5, 3, 5, MUD, REED, 2)
    s["o_house"] = mini_home(6, 5, 5, PLASTER, SHINGLE, 3)
    s["o_site"], s["o_well"] = mini_site(), mini_well()
    s["o_granary"] = mini_big(WOOD, THATCH, False, 8)
    s["o_hall"] = mini_big(PLASTER, SHINGLE, True, 12)
    for name, rows in list(ICONS.items()) + list(BIG.items()) + list(WORLD.items()):
        s[name] = icon(rows)
    for n in range(1, 7):
        s[f"w_die{n}"] = die(n)
    return s


def pack(sprites, width=512):
    order = sorted(sprites, key=lambda n: (-sprites[n].shape[0], n))
    x = y = row = 0
    where = {}
    for name in order:
        h, w = sprites[name].shape[:2]
        if x + w > width:
            x, y, row = 0, y + row + 1, 0
        where[name] = (x, y, w, h)
        x, row = x + w + 1, max(row, h)
    sheet = Image.new("RGBA", (width, y + row), (0, 0, 0, 0))
    for name, (px, py, w, h) in where.items():
        sheet.paste(Image.fromarray(sprites[name], "RGBA"), (px, py))
    return sheet, where


def scene(sprites, prefix, tw, n=12):
    """A small mock town for the preview image."""
    th = tw // 2
    img = Image.new("RGBA", (n * tw + 8, n * th + tw * 2 + 16), (26, 28, 44, 255))
    ox, oy = img.width // 2, tw * 2
    spr = lambda name: Image.fromarray(sprites[prefix + name], "RGBA")
    ground = {}
    for y in range(n):
        for x in range(n):
            ground[x, y] = f"grass{(x * 3 + y) % 3 + 1}"
    for x in range(n):
        ground[x, 4] = "road10"
    for y in range(n):
        ground[2, y] = "road5"
    ground[2, 4] = "road15"
    patches = {}
    for x, y, bits in ((3, 4, 14), (3, 5, 3), (4, 5, 9), (4, 4, 14)):
        ground[x, y] = f"road{bits}"
    patches[4, 4], patches[3, 5], patches[3, 4], patches[4, 5] = "fill3", "fill1", "fill2", "fill0"
    for p in ((0, 0), (1, 0), (0, 1), (1, 1), (0, 2)):
        ground[p] = "water1"
    ground[2, 0], ground[2, 1] = "bridge4", "bridge5"
    for p in ((0, 3), (1, 2), (1, 3)):
        ground[p] = "sand1"
    for i, p in enumerate(((3, 6), (4, 6), (5, 6), (6, 6), (3, 7), (4, 7), (5, 7), (6, 7))):
        ground[p] = f"crop{i % 4}"
    ground[7, 5], ground[8, 5], ground[7, 3] = "plot_res", "plot_ind", "plot_com"
    ground[8, 0], ground[8, 1] = "rock1", "rock1"
    things = {(3, 3): "hut", (4, 3): "cottage", (5, 3): "house", (6, 3): "site", (5, 5): "well", (1, 6): "tree1",
              (0, 7): "tree2", (1, 8): "tree1", (8, 1): "boulder", (7, 1): "granary", (5, 1): "hall", (0, 5): "tree2",
              (7, 8): "camp", (8, 8): "quarry", (8, 7): "mine", (8, 6): "works", (7, 6): "shop", (4, 1): "store",
              (10, 1): "school", (10, 4): "barracks", (10, 7): "exchange", (10, 10): "port", (6, 10): "healer", (4, 10): "monument",
              (2, 10): "tree1", (2, 5): "watch", (6, 4): "townhouse",
              (11, 2): "hut2", (11, 3): "cottage2", (11, 5): "house2", (11, 6): "townhouse2", (9, 2): "shop2", (9, 3): "works2",
              (11, 8): "hut3", (11, 9): "cottage3", (9, 9): "house3", (8, 10): "townhouse3", (9, 6): "shop3", (11, 11): "works3"}
    for d in range(2 * n - 1):
        for x in range(max(0, d - n + 1), min(d, n - 1) + 1):
            y = d - x
            img.alpha_composite(spr(ground[x, y]), (ox + (x - y) * tw // 2 - tw // 2, oy + (x + y) * th // 2))
            if (x, y) in patches:
                img.alpha_composite(spr(patches[x, y]), (ox + (x - y) * tw // 2 - tw // 2, oy + (x + y) * th // 2))
    for d in range(2 * n - 1):
        for x in range(max(0, d - n + 1), min(d, n - 1) + 1):
            y = d - x
            if (x, y) in things:
                o = spr(things[x, y])
                img.alpha_composite(o, (ox + (x - y) * tw // 2 - o.width // 2, oy + (x + y) * th // 2 + th + 1 - o.height))
    return img


def main():
    sprites = build()
    sheet, where = pack(sprites)
    ASSETS.mkdir(parents=True, exist_ok=True)
    sheet.save(ASSETS / "crown.png")
    lines = ["-- Generated by pixel-art/crown/build.py", f"return {{ tw = {TW}, th = {TW // 2}, sprites = {{"]
    for name in sorted(where):
        x, y, w, h = where[name]
        lines.append(f"  {name} = {{ {x}, {y}, {w}, {h} }},")
    lines.append("} }")
    write_lua(ASSETS / "crown.lua", "\n".join(lines) + "\n")
    big, small = scene(sprites, "", TW), scene(sprites, "o_", TW // 2)
    bg = Image.new("RGBA", sheet.size, (41, 54, 111, 255))
    bg.alpha_composite(sheet)
    prev = Image.new("RGBA", (max(big.width + small.width + 8, bg.width), big.height + bg.height + 8), (26, 28, 44, 255))
    prev.alpha_composite(big, (0, 0))
    prev.alpha_composite(small, (big.width + 8, 0))
    prev.alpha_composite(bg, (0, big.height + 8))
    prev.resize((prev.width * 3, prev.height * 3), Image.NEAREST).save(HERE / "preview.png")
    print(f"crown.png {sheet.size[0]}x{sheet.size[1]}, {len(where)} sprites")


main()
