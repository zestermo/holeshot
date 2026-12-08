import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, "C:/Users/ZachStermon/.claude/skills/pixel-art-studio/scripts")
from PIL import Image
from pixelstudio import Sprite, ramp, hex2rgba
from kit import ASSETS, write_lua
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "monkey"))
from monkey import monkey

HERE = Path(__file__).resolve().parent
CW, CH = 38, 52

OUT_INK = "#1a1c2c"
PAPER, PAPER_LO, PAPER_HI, PAPER_FLECK = "#f7f0dc", "#e2d3ae", "#fffaf0", "#efe4c6"
RED, RED_HI, RED_LO = "#d6303c", "#f28a86", "#9c1f34"
BLK, BLK_HI, BLK_LO = "#22263c", "#56617f", "#10121c"

GLYPHS = {
    "A": [".##.", "#..#", "#..#", "####", "#..#", "#..#", "#..#"],
    "2": [".##.", "#..#", "...#", "..#.", ".#..", "#...", "####"],
    "3": ["###.", "...#", "...#", ".##.", "...#", "...#", "###."],
    "4": ["#..#", "#..#", "#..#", "####", "...#", "...#", "...#"],
    "5": ["####", "#...", "###.", "...#", "...#", "#..#", ".##."],
    "6": [".##.", "#...", "#...", "###.", "#..#", "#..#", ".##."],
    "7": ["####", "...#", "..#.", "..#.", ".#..", ".#..", ".#.."],
    "8": [".##.", "#..#", "#..#", ".##.", "#..#", "#..#", ".##."],
    "9": [".##.", "#..#", "#..#", ".###", "...#", "...#", ".##."],
    "10": [".#..##.", "##.#..#", ".#.#..#", ".#.#..#", ".#.#..#", ".#.#..#", ".#..##."],
    "J": ["..##", "...#", "...#", "...#", "...#", "#..#", ".##."],
    "Q": [".##.", "#..#", "#..#", "#..#", "#..#", "#.#.", ".#.#"],
    "K": ["#..#", "#.#.", "##..", "#...", "##..", "#.#.", "#..#"],
}
RANKS = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]

PIP7 = {
    1: [".##.##.", "#######", "#######", "#######", ".#####.", "..###..", "...#..."],
    2: ["...#...", "..###..", ".#####.", "#######", ".#####.", "..###..", "...#..."],
    3: ["..###..", "..###..", "###.###", "#######", "###.###", "...#...", "..###.."],
    4: ["...#...", "..###..", ".#####.", "#######", "#######", "##.#.##", "..###.."],
}
PIP5 = {
    1: [".#.#.", "#####", "#####", ".###.", "..#.."],
    2: ["..#..", ".###.", "#####", ".###.", "..#.."],
    3: [".###.", ".###.", "#####", "#####", "..#..", ".###."],
    4: ["..#..", ".###.", "#####", "#####", "..#..", ".###."],
}
HI7 = {1: [(1, 1), (2, 1), (1, 2)], 2: [(2, 2), (3, 1)], 3: [(3, 0), (2, 1)], 4: [(3, 1), (2, 2)]}

COLS = {"L": 12, "C": 19, "R": 26}
LAYOUT = {
    1: [],
    2: [("C", 0), ("C", 1)],
    3: [("C", 0), ("C", 0.5), ("C", 1)],
    4: [("L", 0), ("R", 0), ("L", 1), ("R", 1)],
    5: [("L", 0), ("R", 0), ("C", 0.5), ("L", 1), ("R", 1)],
    6: [("L", 0), ("R", 0), ("L", 0.5), ("R", 0.5), ("L", 1), ("R", 1)],
    7: [("L", 0), ("R", 0), ("C", 0.25), ("L", 0.5), ("R", 0.5), ("L", 1), ("R", 1)],
    8: [("L", 0), ("R", 0), ("C", 0.25), ("L", 0.5), ("R", 0.5), ("C", 0.75), ("L", 1), ("R", 1)],
    9: [("L", 0), ("R", 0), ("L", 1 / 3), ("R", 1 / 3), ("C", 0.5), ("L", 2 / 3), ("R", 2 / 3), ("L", 1), ("R", 1)],
    10: [("L", 0), ("R", 0), ("C", 1 / 6), ("L", 1 / 3), ("R", 1 / 3), ("L", 2 / 3), ("R", 2 / 3), ("C", 5 / 6), ("L", 1), ("R", 1)],
}

ROBES = {1: "#c8323c", 2: "#e07a2f", 3: "#2f8a4a", 4: "#3552a8"}


def stamp(img, rows, x, y, color, flip=False):
    rows = rows[::-1] if flip else rows
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            if ch == "#":
                img.putpixel((x + i, y + j), hex2rgba(color))


def ink(s):
    return (RED, RED_HI, RED_LO) if s <= 2 else (BLK, BLK_HI, BLK_LO)


def pip7(img, s, cx, cy, flip=False):
    base, hi, _ = ink(s)
    stamp(img, PIP7[s], cx - 3, cy - 3, base, flip)
    if not flip:
        for x, y in HI7[s]:
            img.putpixel((cx - 3 + x, cy - 3 + y), hex2rgba(hi))


def card_base(fill, edge=OUT_INK):
    img = Image.new("RGBA", (CW, CH), (0, 0, 0, 0))
    for y in range(CH):
        for x in range(CW):
            corner = (x in (0, CW - 1)) and (y in (0, CH - 1))
            if corner:
                continue
            border = x in (0, CW - 1) or y in (0, CH - 1) or (x in (1, CW - 2) and y in (1, CH - 2))
            img.putpixel((x, y), hex2rgba(edge if border else fill))
    return img


def paper():
    img = card_base(PAPER)
    for x in range(2, CW - 2):
        img.putpixel((x, 1), hex2rgba(PAPER_HI))
        img.putpixel((x, CH - 2), hex2rgba(PAPER_LO))
    for y in range(2, CH - 2):
        img.putpixel((1, y), hex2rgba(PAPER_HI))
        img.putpixel((CW - 2, y), hex2rgba(PAPER_LO))
    import random
    rng = random.Random(4)
    for _ in range(26):
        x, y = rng.randint(3, CW - 4), rng.randint(3, CH - 4)
        img.putpixel((x, y), hex2rgba(PAPER_FLECK))
    return img


def index(img, r, s):
    base, _, _ = ink(s)
    g = GLYPHS[RANKS[r - 1]]
    stamp(img, g, 2, 3, base)
    stamp(img, PIP5[s], 2, 11, base)
    tmp = Image.new("RGBA", (CW, CH), (0, 0, 0, 0))
    stamp(tmp, g, 2, 3, base)
    stamp(tmp, PIP5[s], 2, 11, base)
    tmp = tmp.transpose(Image.ROTATE_180)
    img.alpha_composite(tmp)


def portrait(kind, s):
    """20x30 court figure, robe in the suit's colour."""
    sp = Sprite(22, 32)
    robe = ramp(ROBES[s], 4, hue_shift=14, dark=0.5, light=0.6)
    gold = ramp("#e6b422", 4, hue_shift=18, dark=0.45, light=0.7)
    skin = ramp("#f1b98a", 3, hue_shift=12, dark=0.25, light=0.5)
    hair = {"K": ramp("#cfd3dc", 3, 8, 0.3, 0.6), "Q": ramp("#8a4b2a", 3, 14, 0.4, 0.5), "J": ramp("#d08a3a", 3, 14, 0.4, 0.5)}[kind]
    sp.polygon([(2, 31), (20, 31), (18, 21), (4, 21)], robe[1])
    sp.polygon([(2, 31), (11, 31), (11, 21), (4, 21)], robe[2], only="opaque")
    sp.line(3, 24, 6, 31, robe[3], only="opaque")
    sp.rect(10, 22, 11, 31, gold[2], only="opaque")
    sp.px(10, 24, gold[3]); sp.px(10, 28, gold[3])
    if kind == "Q":
        sp.ellipse(4, 6, 17, 26, hair[1])
        sp.ellipse(4, 6, 12, 24, hair[2], only=hair[1])
    # head
    sp.ellipse(6, 8, 15, 19, skin[1])
    sp.ellipse(6, 8, 13, 17, skin[2], only=skin[1])
    sp.px(8, 12, OUT_INK); sp.px(12, 12, OUT_INK)
    sp.px(8, 11, hair[0]); sp.px(12, 11, hair[0])
    sp.px(13, 14, skin[0]); sp.px(7, 15, skin[2])
    if kind == "K":
        sp.polygon([(6, 14), (15, 14), (14, 21), (11, 23), (10, 23), (7, 21)], hair[1])
        sp.polygon([(6, 14), (10, 14), (10, 22), (7, 21)], hair[2], only=hair[1])
        sp.line(8, 15, 13, 15, hair[0])
        sp.px(10, 16, "#a8363c"); sp.px(11, 16, "#a8363c")
        sp.rect(3, 20, 18, 21, "#f4f4f4", only="opaque")
        for x in (4, 8, 13, 17):
            sp.px(x, 21, OUT_INK)
    else:
        sp.px(10, 16, "#c0404a"); sp.px(11, 16, "#c0404a" if kind == "Q" else skin[0])
        sp.rect(8, 19, 13, 21, skin[1])
        if kind == "Q":
            sp.rect(4, 20, 17, 21, "#f4f4f4", only="opaque")
            for x in range(5, 17, 2):
                sp.px(x, 21, gold[1])
    # headwear
    if kind == "K":
        sp.rect(6, 5, 15, 8, gold[1])
        sp.rect(6, 5, 15, 6, gold[2])
        for x in (6, 10, 11, 15):
            sp.rect(x, 2, x, 5, gold[2])
        sp.px(6, 1, gold[3]); sp.px(10, 1, gold[3]); sp.px(11, 1, gold[3]); sp.px(15, 1, gold[3])
        sp.px(8, 7, "#3b5dc9"); sp.px(10, 7, "#e43b44"); sp.px(11, 7, "#e43b44"); sp.px(13, 7, "#3b5dc9")
        sp.line(19, 9, 19, 31, gold[1])
        sp.circle(19, 7, 1, gold[2], fill=True)
        sp.px(18, 6, gold[3])
    elif kind == "Q":
        sp.rect(7, 6, 14, 7, gold[2])
        for x in (7, 9, 12, 14):
            sp.px(x, 5, gold[2])
        sp.px(10, 4, gold[3]); sp.px(11, 4, gold[3]); sp.px(10, 5, "#e43b44"); sp.px(11, 5, "#e43b44")
        sp.line(3, 24, 3, 30, "#38b764")
        sp.circle(3, 23, 1, "#e43b44", fill=True)
        sp.px(2, 22, "#f5a0b4")
        sp.px(4, 27, "#38b764")
    else:
        sp.ellipse(5, 4, 16, 10, robe[1])
        sp.ellipse(5, 4, 13, 8, robe[2], only=robe[1])
        sp.rect(5, 9, 16, 10, gold[1])
        sp.line(15, 7, 19, 1, "#f4f4f4")
        sp.line(16, 7, 20, 2, "#c8d0dc")
        sp.px(7, 11, hair[1]); sp.px(14, 11, hair[1]); sp.px(6, 12, hair[1]); sp.px(15, 12, hair[1])
        sp.line(2, 3, 2, 31, "#8a5a3b")
        sp.polygon([(1, 2), (3, 2), (2, 0)], "#c2c3c7")
        sp.px(1, 5, "#c2c3c7"); sp.px(3, 5, "#c2c3c7"); sp.px(2, 4, "#c2c3c7")
    sp.outline(OUT_INK, where="outside")
    return sp.composite(1).crop((1, 1, 21, 31))


def face_card(r, s):
    img = paper()
    fx0, fy0, fx1, fy1 = 8, 10, 29, 41
    for y in range(fy0, fy1 + 1):
        for x in range(fx0, fx1 + 1):
            edge = x in (fx0, fx1) or y in (fy0, fy1)
            img.putpixel((x, y), hex2rgba("#b0832a" if edge else "#f3e2a8"))
    for x in range(fx0 + 1, fx1):
        img.putpixel((x, fy0 + 1), hex2rgba("#fff1c4"))
    img.alpha_composite(portrait(RANKS[r - 1], s), (fx0 + 1, fy0 + 1))
    index(img, r, s)
    return img


def number_card(r, s):
    img = paper()
    if r == 1:
        ace(img, s)
    for col, f in LAYOUT[r]:
        cy = round(9 + f * 34)
        pip7(img, s, COLS[col], cy, flip=f > 0.5)
    index(img, r, s)
    return img


def ace(img, s):
    sp = Sprite(19, 19)
    base, hi, lo = ink(s)
    if s == 1:
        sp.circle(5, 6, 4, base, fill=True); sp.circle(13, 6, 4, base, fill=True)
        sp.polygon([(1, 8), (17, 8), (9, 17)], base)
    elif s == 2:
        sp.polygon([(9, 0), (16, 9), (9, 18), (2, 9)], base)
    elif s == 3:
        sp.circle(9, 5, 4, base, fill=True); sp.circle(5, 11, 4, base, fill=True); sp.circle(13, 11, 4, base, fill=True)
        sp.polygon([(9, 9), (6, 18), (12, 18)], base)
    else:
        sp.polygon([(9, 0), (17, 9), (1, 9)], base)
        sp.circle(5, 10, 4, base, fill=True); sp.circle(13, 10, 4, base, fill=True)
        sp.polygon([(9, 10), (6, 18), (12, 18)], base)
    sp.polygon([(0, 0), (6, 0), (0, 6)], hi, only=base)
    sp.circle(5, 5, 1, hi, fill=True, only=base)
    sp.outline(lo, where="inside")
    im = sp.composite(1)
    img.alpha_composite(im, (CW // 2 - 9, CH // 2 - 9))


def back():
    img = card_base("#29366f")
    navy, lat, gold, gold_hi = "#29366f", "#3b5dc9", "#e6b422", "#ffcd75"
    for y in range(4, CH - 4):
        for x in range(4, CW - 4):
            if (x + y) % 6 == 0 or (x - y) % 6 == 0:
                img.putpixel((x, y), hex2rgba(lat))
    for x in range(3, CW - 3):
        img.putpixel((x, 3), hex2rgba(gold)); img.putpixel((x, CH - 4), hex2rgba(gold))
    for y in range(3, CH - 3):
        img.putpixel((3, y), hex2rgba(gold)); img.putpixel((CW - 4, y), hex2rgba(gold))
    sp = Sprite(CW, CH)
    sp.ellipse(5, 11, 32, 40, gold)
    sp.ellipse(6, 12, 31, 39, "#f6e7c1")
    sp.ellipse(6, 12, 26, 32, "#fff6dc", only="#f6e7c1")
    img.alpha_composite(sp.composite(1))
    img.alpha_composite(monkey(24).image(), (7, 14))
    for x, y in ((18, 6), (19, 5), (20, 6), (18, 45), (19, 46), (20, 45)):
        img.putpixel((x, y), hex2rgba(gold_hi))
    return img


SUN5 = [".#.#.", "#####", "##.##", "#####", ".#.#."]


def joker():
    img = paper()
    fx0, fy0, fx1, fy1 = 3, 9, 34, 42
    for y in range(fy0, fy1 + 1):
        for x in range(fx0, fx1 + 1):
            edge = x in (fx0, fx1) or y in (fy0, fy1)
            img.putpixel((x, y), hex2rgba("#5d275d" if edge else ("#8f4aa8" if (x // 4 + y // 4) % 2 else "#7a3d93")))
    img.alpha_composite(monkey(32, jester=True).image(), (3, 10))
    for x, y, flip in ((2, 2, False), (CW - 7, CH - 7, True)):
        stamp(img, SUN5, x, y, "#e6a01c")
        img.putpixel((x + 2, y + 2), hex2rgba("#6a3a1c"))
    return img


def main():
    sheet = Image.new("RGBA", (CW * 13, CH * 5), (0, 0, 0, 0))
    for s in range(1, 5):
        for r in range(1, 14):
            im = face_card(r, s) if r >= 11 else number_card(r, s)
            sheet.paste(im, ((r - 1) * CW, (s - 1) * CH))
    sheet.paste(back(), (0, 4 * CH))
    sheet.paste(joker(), (CW, 4 * CH))
    ASSETS.mkdir(parents=True, exist_ok=True)
    sheet.save(ASSETS / "cards.png")
    write_lua(ASSETS / "cards.lua", "-- Generated by pixel-art/cards/build.py\n"
              f"return {{ w = {CW}, h = {CH}, back = {{ x = 0, y = {4 * CH} }}, joker = {{ x = {CW}, y = {4 * CH} }} }}\n")
    bg = Image.new("RGBA", sheet.size, (40, 90, 60, 255))
    bg.alpha_composite(sheet)
    bg.resize((sheet.width * 3, sheet.height * 3), Image.NEAREST).save(HERE / "preview.png")


main()
