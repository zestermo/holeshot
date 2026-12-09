import sys, math
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import numpy as np
from PIL import Image
from kit import ASSETS, write_lua

# Players are drawn once, facing right, as layers: a body (two skin tones) plus a jersey and a helmet in greys
# that the game multiplies by each team's colours. The game mirrors them to face left.
HERE = Path(__file__).resolve().parent
CW, CH = 20, 22
OX, GROUND, LIFT = 10, 18, 1.5
BALL = 7
NONE, SKIN, JERSEY, PANTS, HELMET, SHOE, MASK = range(7)
INK = (14, 15, 23, 255)


def hexc(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (255,)


SKINS = [
    [hexc(c) for c in ("#8a4a32", "#b0694a", "#d08a62", "#eaae84")],
    [hexc(c) for c in ("#3a2118", "#55301f", "#704228", "#8a5634")],
]
FIXED = {
    PANTS: [hexc(c) for c in ("#7d8494", "#a9b0bd", "#d5d9e0", "#f4f4f4")],
    SHOE: [hexc(c) for c in ("#0e0f17", "#1a1c2c", "#1a1c2c", "#333c57")],
    MASK: [hexc(c) for c in ("#566c86", "#94b0c2", "#94b0c2", "#f4f4f4")],
}
GREYS = [118, 168, 214, 255]


def rnd(v):
    return int(math.floor(v + 0.5))


class Fig:
    def __init__(self):
        self.part = np.zeros((CH, CW), np.int8)
        self.shade = np.zeros((CH, CW), np.int8)

    def put(self, x, y, part, shade):
        if 0 <= x < CW and 0 <= y < CH:
            self.part[y, x] = part
            self.shade[y, x] = shade

    def seg(self, a, b, part, shade, w=2):
        n = int(max(abs(b[0] - a[0]), abs(b[1] - a[1])) * 2) + 1
        for i in range(n + 1):
            t = i / n
            x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            for dx in range(w):
                for dy in range(w):
                    self.put(rnd(x + dx - (w - 1) / 2), rnd(y + dy - (w - 1) / 2), part, shade)

    def disc(self, cx, cy, r, part, shade):
        for y in range(CH):
            for x in range(CW):
                if (x - cx) ** 2 + (y - cy) ** 2 <= r * r:
                    self.put(x, y, part, shade)

    def helmet(self, cx, cy):
        cx, cy = rnd(cx), rnd(cy)
        for dy in range(-2, 3):
            for dx in range(-2, 3):
                if abs(dx) == 2 and abs(dy) == 2:
                    continue
                shade = 3 if dx + dy <= -2 else (1 if dx + dy >= 2 else 2)
                self.put(cx + dx, cy + dy, HELMET, shade)
        self.put(cx + 2, cy, SKIN, 2)
        self.put(cx + 2, cy + 1, SKIN, 1)
        self.put(cx + 3, cy + 1, MASK, 2)
        self.put(cx + 2, cy + 2, MASK, 1)

    def light(self):
        """Top edges of near parts catch the light; undersides of the torso fall into shade."""
        p, s = self.part, self.shade.copy()
        for y in range(1, CH - 1):
            for x in range(CW):
                if p[y, x] in (JERSEY, PANTS) and self.shade[y, x] == 2:
                    if p[y - 1, x] != p[y, x] and p[y - 1, x] != HELMET:
                        s[y, x] = 3
                    elif p[y + 1, x] == NONE:
                        s[y, x] = 1
        self.shade = s


def limb(f, root, joints, upper, lower, shade, foot=False):
    a, b = joints
    f.seg(root, a, upper, shade)
    f.seg(a, b, lower, shade)
    if foot:
        f.put(rnd(b[0]), rnd(b[1]), SHOE, 1 if shade else 0)
        f.put(rnd(b[0]) + 1, rnd(b[1]), SHOE, 1 if shade else 0)
        f.put(rnd(b[0]), rnd(b[1]) - 1, SHOE, 2 if shade else 0)
    else:
        f.put(rnd(b[0]), rnd(b[1]), SKIN, 3 if shade else 1)


def figure(hip, sh, head, arm_n, arm_f, leg_n, leg_f, dy=0):
    sh_f = (sh[0] - 0.5, sh[1])
    f = Fig()
    def m(p):
        return (p[0], p[1] + dy + LIFT)
    hip, sh, head, sh_f = m(hip), m(sh), m(head), m(sh_f)
    arm_n, arm_f = [m(p) for p in arm_n], [m(p) for p in arm_f]
    leg_n, leg_f = [m(p) for p in leg_n], [m(p) for p in leg_f]
    waist = (sh[0] + (hip[0] - sh[0]) * 0.62, sh[1] + (hip[1] - sh[1]) * 0.62)
    limb(f, sh_f, arm_f, JERSEY, SKIN, 0)
    limb(f, (hip[0] - 0.5, hip[1]), leg_f, PANTS, JERSEY, 0, foot=True)
    f.seg(waist, hip, PANTS, 2, 3)
    f.seg(sh, waist, JERSEY, 2, 4)
    f.disc(sh[0], sh[1], 2.2, JERSEY, 2)
    limb(f, (hip[0] + 0.5, hip[1]), leg_n, PANTS, JERSEY, 2, foot=True)
    f.helmet(head[0], head[1])
    limb(f, sh, arm_n, JERSEY, SKIN, 2)
    f.light()
    return f


def run(i, n=6):
    p = i / n * 2 * math.pi
    def leg(ph):
        th = 0.95 * math.sin(ph)
        shin = th - 1.25 * max(0.0, math.cos(ph)) - 0.1
        knee = (math.sin(th) * 3.2, math.cos(th) * 3.2)
        foot = (knee[0] + math.sin(shin) * 3.2, knee[1] + math.cos(shin) * 3.2)
        return knee, foot
    def arm(ph):
        up = -0.85 * math.sin(ph)
        fore = up + 1.35
        elbow = (math.sin(up) * 2.4, math.cos(up) * 2.4)
        hand = (elbow[0] + math.sin(fore) * 2.4, elbow[1] + math.cos(fore) * 2.4)
        return elbow, hand
    ln, lf = leg(p), leg(p + math.pi)
    low = max(ln[1][1], lf[1][1])
    hip = (9.0, GROUND - low - (0.6 if abs(math.cos(p)) > 0.8 else 0.0))
    sh = (hip[0] + 1.6, hip[1] - 5.0)
    head = (sh[0] + 1.2, sh[1] - 3.0)
    def at(o, j):
        return [(o[0] + q[0], o[1] + q[1]) for q in j]
    return figure(hip, sh, head, at(sh, arm(p)), at(sh, arm(p + math.pi)), at(hip, ln), at(hip, lf))


def poses():
    out = []
    out.append(figure((10, 12), (10.5, 7), (11, 4), [(11.5, 9.5), (13, 11)], [(10.5, 10), (12, 11.5)],
                      [(10.8, 15), (10.5, 18)], [(9, 15), (8.5, 18)]))
    out.append(figure((7, 12.5), (12, 10.5), (14.5, 8.5), [(12.8, 13.5), (13.5, 17.5)], [(11, 13), (10, 14.5)],
                      [(9.5, 15), (8, 18)], [(7.5, 15.5), (5.5, 18)]))
    out += [run(i) for i in range(6)]
    out.append(figure((10, 12), (10, 7), (11, 4), [(8, 6), (7, 3.5)], [(12, 8), (14.5, 8)],
                      [(11.5, 15), (12.5, 18)], [(8.5, 15), (7, 18)]))
    out.append(figure((10, 12), (11, 7), (12, 4), [(13, 5.5), (15.5, 4)], [(9.5, 9.5), (8.5, 11.5)],
                      [(11.5, 15), (13, 18)], [(8.5, 15), (7.5, 18)]))
    out.append(figure((10, 12), (10.5, 7), (11, 4), [(12.8, 6), (14.2, 3.5)], [(12.2, 7.5), (13.6, 5)],
                      [(11, 15), (11.5, 18)], [(9, 15), (8, 18)]))
    out.append(figure((9, 12.5), (11, 8), (12.5, 5), [(13.5, 9), (16, 8.5)], [(13, 10.5), (15.5, 10.5)],
                      [(10.8, 15.5), (11.8, 18)], [(7.5, 15.5), (6, 18)]))
    out.append(figure((7.5, 14), (12, 13), (15, 12), [(15, 14.5), (17.5, 14.5)], [(15, 12.5), (17.5, 12)],
                      [(5, 15), (2.5, 15.5)], [(5, 13.5), (2.5, 13)]))
    out.append(figure((8, 16.5), (13, 16.5), (16, 16), [(12, 17.5), (10, 17.5)], [(14, 15), (15.5, 13.5)],
                      [(5.5, 17), (3, 17.5)], [(5.5, 15), (3.5, 17)]))
    out.append(figure((10, 12), (10, 7), (10, 4), [(12.5, 5.5), (13.5, 2.5)], [(7.5, 5.5), (6.5, 2.5)],
                      [(11, 15), (11.5, 18)], [(9, 15), (8.5, 18)]))
    out.append(figure((10, 12), (10, 7), (10, 4), [(12.5, 5), (14, 2.5)], [(7.5, 5), (6, 2.5)],
                      [(11.8, 14), (11, 16.5)], [(8.2, 14), (9, 16.5)], dy=-2))
    return out


def layers(f):
    """Returns body images for each skin tone, then the jersey and helmet tint layers."""
    solid = f.part != NONE
    wide = np.pad(solid, 1)
    edge = (wide[:-2, 1:-1] | wide[2:, 1:-1] | wide[1:-1, :-2] | wide[1:-1, 2:]) & ~solid
    bodies = []
    for tone in SKINS:
        img = np.zeros((CH, CW, 4), np.uint8)
        img[edge] = INK
        for y in range(CH):
            for x in range(CW):
                p, s = f.part[y, x], f.shade[y, x]
                if p == SKIN:
                    img[y, x] = tone[s]
                elif p in FIXED:
                    img[y, x] = FIXED[p][s]
        bodies.append(img)
    tints = []
    for part in (JERSEY, HELMET):
        img = np.zeros((CH, CW, 4), np.uint8)
        for y in range(CH):
            for x in range(CW):
                if f.part[y, x] == part:
                    g = GREYS[f.shade[y, x]]
                    img[y, x] = (g, g, g, 255)
        tints.append(img)
    return bodies + tints


BALLS = [
    (".......", ".......", ".bbwbb.", "bbbbbbb", ".ddddd.", ".......", "......."),
    (".......", "....bb.", "...bwb.", "..bbbd.", ".bbbd..", ".bdd...", "......."),
    ("...b...", "..bbd..", "..bwd..", "..bwd..", "..bbd..", "...d...", "......."),
    (".......", ".bb....", ".bwb...", ".dbbb..", "..dbbb.", "...ddb.", "......."),
]
BALL_COL = {"b": hexc("#a8663c"), "d": hexc("#6b3f26"), "w": hexc("#f6e7c1")}


def ball(rows):
    img = np.zeros((BALL, BALL, 4), np.uint8)
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch != ".":
                img[y, x] = BALL_COL[ch]
    return img


def tinted(grey, color):
    out = grey.astype(float)
    out[..., :3] *= np.array(color[:3]) / 255.0
    return Image.fromarray(out.astype(np.uint8), "RGBA")


def main():
    figs = poses()
    n = len(figs)
    sheet = np.zeros((CH * 4 + BALL, CW * n, 4), np.uint8)
    for i, f in enumerate(figs):
        for row, img in enumerate(layers(f)):
            sheet[row * CH:(row + 1) * CH, i * CW:(i + 1) * CW] = img
    for i, rows in enumerate(BALLS):
        sheet[CH * 4:CH * 4 + BALL, i * BALL:(i + 1) * BALL] = ball(rows)
    ASSETS.mkdir(parents=True, exist_ok=True)
    out = Image.fromarray(sheet, "RGBA")
    out.save(ASSETS / "gridiron.png")
    write_lua(ASSETS / "gridiron.lua", "-- Generated by pixel-art/gridiron/build.py\n"
              f"return {{ cw = {CW}, ch = {CH}, ox = {OX}, oy = {CH - 1}, "
              "rows = { skin = { 0, 1 }, jersey = 2, helmet = 3 }, "
              "frames = { stand = 0, set = 1, run = 2, runN = 6, wind = 8, throw = 9, catch = 10, block = 11, "
              "dive = 12, down = 13, cheer = 14, cheerN = 2 }, "
              f"ball = {{ y = {CH * 4}, size = {BALL}, n = {len(BALLS)} }} }}\n")

    kits = [((226, 59, 68), (255, 205, 117), 0), ((41, 54, 111), (148, 176, 194), 1)]
    prev = Image.new("RGBA", (CW * n, CH * len(kits) + BALL + 2), (56, 150, 84, 255))
    for k, (jersey, helmet, tone) in enumerate(kits):
        for i in range(n):
            def cell(row):
                return out.crop((i * CW, row * CH, (i + 1) * CW, (row + 1) * CH))
            prev.alpha_composite(cell(tone), (i * CW, k * CH))
            prev.alpha_composite(tinted(np.array(cell(2)), jersey), (i * CW, k * CH))
            prev.alpha_composite(tinted(np.array(cell(3)), helmet), (i * CW, k * CH))
    prev.alpha_composite(out.crop((0, CH * 4, BALL * len(BALLS), CH * 4 + BALL)), (1, CH * len(kits) + 1))
    prev.resize((prev.width * 6, prev.height * 6), Image.NEAREST).save(HERE / "preview.png")


main()
