import sys, math
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import numpy as np
from PIL import Image
from kit import ASSETS, write_lua

# The kit room's display pieces for Gridiron Dynasty: a helmet, a jersey and a pair of trousers, each drawn once
# at the size it is shown, as a grey layer the game tints with a club's colour and a fixed layer of outline and
# fittings to put over it. The helmet also has a grey layer for each marking (the same four the players wear,
# see build.py), tinted with the trim colour.
# Run: python pixel-art/gridiron/kitshop.py   (writes assets/gridiron_kit.png and .lua, and a preview here)
HERE = Path(__file__).resolve().parent
CW, CH = 56, 48
INK = (14, 15, 23, 255)
NIGHT = (26, 28, 44, 255)
STEEL = (51, 60, 87, 255)
MASK = [(86, 108, 134, 255), (148, 176, 194, 255), (244, 244, 244, 255)]
GREYS = [104, 150, 196, 232, 255]
DESIGNS = ("stripe", "spot", "flash", "half")


def blank():
    return np.zeros((CH, CW, 4), np.uint8)


def grey(level):
    g = GREYS[max(0, min(len(GREYS) - 1, level))]
    return (g, g, g, 255)


def outline(solid):
    wide = np.pad(solid, 1)
    return (wide[:-2, 1:-1] | wide[2:, 1:-1] | wide[1:-1, :-2] | wide[1:-1, 2:]) & ~solid


# The helmet, facing right: a round shell open at the face, with a jaw flap below the ear.
HX, HY, RX, RY = 23.5, 21.5, 19.5, 18.5


def in_shell(x, y):
    u, v = (x - HX) / RX, (y - HY) / RY
    if u * u + v * v > 1:
        return False
    if x >= 30 and y >= 22:
        return False            # the face opening
    if y >= 34 and x < 14:
        return False            # the nape is cut up towards the ear
    return True


def shell_level(x, y):
    u, v = (x - HX) / RX, (y - HY) / RY
    k = u * 0.6 + v * 0.8
    if (x - 14) ** 2 + (y - 10) ** 2 <= 9:
        return 4                # the shine
    return 3 if k < -0.45 else (2 if k < 0.15 else (1 if k < 0.6 else 0))


def helmet_mark(design, x, y):
    u, v = (x - HX) / RX, (y - HY) / RY
    if design == "stripe":
        return u * u + v * v >= 0.74 and y <= 26 and not (x >= 30 and y >= 16)
    if design == "spot":
        return (x - 17) ** 2 + (y - 19) ** 2 <= 36
    if design == "flash":
        return abs((x - HX) + (y - HY) + 2) <= 4
    return x <= 20


def helmet():
    shell, fixed = blank(), blank()
    solid = np.zeros((CH, CW), bool)
    for y in range(CH):
        for x in range(CW):
            if in_shell(x, y):
                shell[y, x] = grey(shell_level(x, y))
                solid[y, x] = True
    marks = []
    for d in DESIGNS:
        img = blank()
        for y in range(CH):
            for x in range(CW):
                if solid[y, x] and helmet_mark(d, x, y):
                    img[y, x] = grey(shell_level(x, y))
        marks.append(img)
    # Inside the face opening it is dark; the mask is three bars and an upright in front of it.
    face = np.zeros((CH, CW), bool)
    for y in range(22, 37):
        for x in range(30, 40):
            u, v = (x - HX) / RX, (y - HY) / RY
            if u * u + v * v <= 0.92:
                face[y, x] = True
                fixed[y, x] = NIGHT if x > 31 else STEEL
    bars = np.zeros((CH, CW), bool)
    def bar(x0, y0, x1, y1, w):
        n = int(max(abs(x1 - x0), abs(y1 - y0))) * 2 + 1
        for i in range(n + 1):
            t = i / n
            cx, cy = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            for dy in range(w):
                for dx in range(w):
                    px, py = int(round(cx)) + dx, int(round(cy)) + dy
                    if 0 <= px < CW and 0 <= py < CH:
                        bars[py, px] = True
                        fixed[py, px] = MASK[2 if dy == 0 and dx == 0 else (1 if dy == 0 or dx == 0 else 0)]
    bar(29, 25, 46, 26, 2)
    bar(29, 31, 46, 31, 2)
    bar(26, 37, 44, 36, 2)
    bar(45, 25, 45, 35, 2)
    # The ear hole and the vents.
    for y in range(CH):
        for x in range(CW):
            if (x - 21) ** 2 + (y - 27) ** 2 <= 5:
                fixed[y, x] = NIGHT
    for vx in (20, 25):
        fixed[9:12, vx] = STEEL
    edge = outline(solid | face | bars)
    fixed[edge] = INK
    # The rim of the face opening, drawn on the shell's edge.
    for y in range(CH):
        for x in range(CW):
            if solid[y, x] and ((x == 29 and y >= 22) or (y == 21 and x >= 30)):
                fixed[y, x] = INK
    return shell, marks, fixed


def jersey():
    tint, fixed = blank(), blank()
    solid = np.zeros((CH, CW), bool)
    for y in range(CH):
        for x in range(CW):
            body = 15 <= x <= 40 and 6 <= y <= 44
            # Sleeves slope down and out from the shoulders.
            ax = abs(x - 27.5)
            sleeve = 12.5 < ax <= 25.5 and y >= 6 + (ax - 12.5) * 0.45 and y <= 20 + (ax - 12.5) * 0.3
            neck = (x - 27.5) ** 2 / 36 + (y - 5) ** 2 / 16 <= 1
            if (body or sleeve) and not neck:
                solid[y, x] = True
                level = 2
                if sleeve and not body:
                    level = 3 if x < 27 else 1
                elif x <= 18:
                    level = 3
                elif x >= 37:
                    level = 1
                if y >= 41:
                    level -= 1
                tint[y, x] = grey(level)
    # The collar, the sleeve cuffs and the shoulder seams are the fixed part.
    for y in range(CH):
        for x in range(CW):
            if not solid[y, x]:
                continue
            ring = (x - 27.5) ** 2 / 64 + (y - 5) ** 2 / 36
            ax = abs(x - 27.5)
            if ring <= 1:
                fixed[y, x] = STEEL
            elif ax > 12.5 and y >= 18 + (ax - 12.5) * 0.3:
                fixed[y, x] = (244, 244, 244, 255)
    fixed[outline(solid)] = INK
    return tint, fixed


def pants():
    tint, fixed = blank(), blank()
    solid = np.zeros((CH, CW), bool)
    for y in range(4, 46):
        for x in range(CW):
            t = (y - 4) / 41
            half = 13 - t * 2.5            # how far each leg's outside edge is from the middle
            gap = 0 if y < 16 else min(3.0, (y - 16) * 0.3)
            ax = abs(x - 27.5)
            if gap <= ax <= half:
                solid[y, x] = True
                level = 3 if x < 20 else (1 if x > 35 else 2)
                if y >= 43:
                    level -= 1
                tint[y, x] = grey(level)
    for y in range(4, 8):
        for x in range(CW):
            if solid[y, x]:
                fixed[y, x] = STEEL if y < 7 else NIGHT
    fixed[outline(solid)] = INK
    return tint, fixed


def tinted(img, color):
    out = img.astype(float)
    out[..., :3] *= np.array(color) / 255.0
    return Image.fromarray(out.astype(np.uint8), "RGBA")


def main():
    shell, marks, hfix = helmet()
    jt, jf = jersey()
    pt, pf = pants()
    cells = [[shell] + marks + [hfix], [jt, jf, pt, pf]]
    sheet = np.zeros((CH * 2, CW * 6, 4), np.uint8)
    for r, row in enumerate(cells):
        for c, img in enumerate(row):
            sheet[r * CH:(r + 1) * CH, c * CW:(c + 1) * CW] = img
    ASSETS.mkdir(parents=True, exist_ok=True)
    Image.fromarray(sheet, "RGBA").save(ASSETS / "gridiron_kit.png")
    write_lua(ASSETS / "gridiron_kit.lua", "-- Generated by pixel-art/gridiron/kitshop.py\n"
              f"return {{ cw = {CW}, ch = {CH}, helmet = {{ shell = 0, fixed = 5, design = {{ stripe = 1, spot = 2, flash = 3, half = 4 }} }}, "
              "jersey = { tint = 6, fixed = 7 }, pants = { tint = 8, fixed = 9 } }\n")

    kits = [((177, 62, 83), (255, 205, 117), (244, 244, 244), None, None),
            ((244, 244, 244), (41, 54, 111), (41, 54, 111), "stripe", (228, 59, 68)),
            ((37, 113, 121), (244, 244, 244), (255, 205, 117), "spot", (41, 54, 111)),
            ((255, 205, 117), (228, 59, 68), (228, 59, 68), "flash", (244, 244, 244)),
            ((41, 54, 111), (255, 205, 117), (148, 176, 194), "half", (37, 113, 121))]
    prev = Image.new("RGBA", (CW * 3, CH * len(kits)), (26, 28, 44, 255))
    for j, (jc, hc, pc, d, tc) in enumerate(kits):
        prev.alpha_composite(tinted(shell, hc), (0, j * CH))
        if d:
            prev.alpha_composite(tinted(marks[DESIGNS.index(d)], tc), (0, j * CH))
        prev.alpha_composite(Image.fromarray(hfix, "RGBA"), (0, j * CH))
        prev.alpha_composite(tinted(jt, jc), (CW, j * CH))
        prev.alpha_composite(Image.fromarray(jf, "RGBA"), (CW, j * CH))
        prev.alpha_composite(tinted(pt, pc), (CW * 2, j * CH))
        prev.alpha_composite(Image.fromarray(pf, "RGBA"), (CW * 2, j * CH))
    prev.resize((prev.width * 4, prev.height * 4), Image.NEAREST).save(HERE / "kit_preview.png")


main()
