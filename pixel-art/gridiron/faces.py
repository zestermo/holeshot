from pathlib import Path
import numpy as np
from PIL import Image

# Player portraits for Gridiron Dynasty, in layers the game stacks and tints: shoulders (club colour), head
# (three jaws in four skin tones), beard and hair (both grey, tinted to the player's hair colour).
# Run: python pixel-art/gridiron/faces.py   (writes assets/gridiron_faces.png and .lua, and a preview here)
HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "holeshotgames" / "app" / "assets"
N = 28
INK = (14, 15, 23)
TONES = [(240, 200, 160), (217, 160, 102), (168, 104, 60), (110, 68, 40)]
HAIRS, BEARDS, JAWS = 8, 4, 3

ys, xs = np.mgrid[0:N, 0:N]
X = (xs + 0.5) / N * 2 - 1
Y = (ys + 0.5) / N * 2 - 1


def oval(cx, cy, rx, ry):
    return ((X - cx) / rx) ** 2 + ((Y - cy) / ry) ** 2 <= 1


def box(x0, y0, x1, y1):
    return (X >= x0) & (X <= x1) & (Y >= y0) & (Y <= y1)


def shift(m, dx, dy):
    out = np.zeros_like(m)
    h, w = m.shape
    out[max(0, dy):min(h, h + dy), max(0, dx):min(w, w + dx)] = m[max(0, -dy):min(h, h - dy), max(0, -dx):min(w, w - dx)]
    return out


def dilate(m):
    return m | shift(m, 1, 0) | shift(m, -1, 0) | shift(m, 0, 1) | shift(m, 0, -1)


def mix(c, d, k):
    return tuple(int(round(c[i] + (d[i] - c[i]) * k)) for i in range(3))


def put(img, mask, c, a=255):
    img[mask] = (c[0], c[1], c[2], a)


def skull(jaw):
    top = oval(0, -0.1, 0.5, 0.5)
    if jaw == 0:
        low = oval(0, 0.06, 0.46, 0.56)
    elif jaw == 1:
        low = box(-0.44, -0.05, 0.44, 0.4) | (box(-0.44, 0.4, 0.44, 0.62) & (np.abs(X) <= 0.44 - (Y - 0.4) * 0.8))
    else:
        low = oval(0, 0.12, 0.4, 0.58)
    return top | low


def head(jaw, tone):
    img = np.zeros((N, N, 4), np.uint8)
    skin = TONES[tone]
    dark, light = mix(skin, INK, 0.3), mix(skin, (255, 255, 255), 0.22)
    face = skull(jaw)
    ears = oval(-0.5, 0.02, 0.1, 0.13) | oval(0.5, 0.02, 0.1, 0.13)
    neck = box(-0.22, 0.4, 0.22, 0.86)
    whole = face | ears | neck
    put(img, dilate(whole) & ~whole, INK)
    put(img, neck, dark)
    put(img, ears, dark)
    put(img, face, skin)
    put(img, face & ~shift(face, -2, 0) & (X > 0), dark)
    put(img, face & ~shift(face, 0, -1) & (Y > 0.2), dark)
    put(img, face & ~shift(face, 2, 2) & (X < 0.1) & (Y < 0.1), light)
    put(img, box(0.0, -0.02, 0.07, 0.18), dark)
    put(img, box(-0.3, -0.24, -0.1, -0.19) | box(0.1, -0.24, 0.3, -0.19), mix(skin, INK, 0.62))
    put(img, box(-0.3, -0.12, -0.1, -0.02) | box(0.1, -0.12, 0.3, -0.02), (244, 244, 244))
    put(img, box(-0.22, -0.12, -0.14, -0.02) | box(0.18, -0.12, 0.26, -0.02), INK)
    put(img, box(-0.16, 0.3, 0.16, 0.35), mix(skin, INK, 0.5))
    return img


def grey(mask, clip=None):
    """A tintable layer: light at the top left, darker underneath, with an ink edge."""
    img = np.zeros((N, N, 4), np.uint8)
    put(img, dilate(mask) & ~mask, INK)
    put(img, mask, (196, 196, 196))
    put(img, mask & ~shift(mask, 1, 1), (250, 250, 250))
    put(img, mask & ~shift(mask, -1, -1), (128, 128, 128))
    if clip is not None:
        img[~clip] = 0
    return img


def hair(style):
    cap = oval(0, -0.1, 0.56, 0.56)
    brow = oval(0, 0.1, 0.44, 0.6)
    if style == 0:  # buzz cut
        m = cap & (Y < -0.36)
    elif style == 1:  # short back and sides
        m = (cap & (Y < -0.3)) | (cap & ~brow & (Y < 0.0))
    elif style == 2:  # flat top
        m = box(-0.48, -0.76, 0.48, -0.36) | (cap & ~brow & (Y < -0.1))
    elif style == 3:  # big and round
        m = oval(0, -0.3, 0.68, 0.56) & ~oval(0, 0.12, 0.42, 0.52) & (Y < 0.06)
    elif style == 4:  # long, to the shoulders
        m = (cap & (Y < -0.3)) | ((np.abs(X) > 0.4) & (np.abs(X) < 0.66) & (Y > -0.4) & (Y < 0.56))
    elif style == 5:  # strip down the middle
        m = box(-0.13, -0.84, 0.13, -0.34)
    elif style == 6:  # shaved
        m = np.zeros(X.shape, bool)
    else:  # swept to one side
        m = (cap & (Y < -0.3)) | (cap & (Y < -0.3 + (X + 0.5) * 0.1) & (X < 0.4))
    return grey(m)


def beard(style, jaw_union):
    low = jaw_union & (Y > 0.16)
    mouth = box(-0.2, 0.24, 0.2, 0.4)
    if style == 0:  # full
        m = (low & ~oval(0, 0.1, 0.34, 0.3)) | (box(-0.2, 0.2, 0.2, 0.26))
        m &= ~box(-0.12, 0.28, 0.12, 0.36)
    elif style == 1:  # goatee
        m = box(-0.2, 0.2, 0.2, 0.26) | (oval(0, 0.44, 0.2, 0.16) & ~box(-0.12, 0.28, 0.12, 0.36))
    elif style == 2:  # moustache
        m = box(-0.22, 0.2, 0.22, 0.27)
    else:  # stubble
        m = low & ~mouth & ((xs + ys) % 2 == 0) & ~oval(0, 0.08, 0.3, 0.26)
        img = np.zeros((N, N, 4), np.uint8)
        put(img, m, (150, 150, 150), 150)
        return img
    return grey(m)


def shoulders():
    m = (Y > 0.56) & (np.abs(X) <= 0.34 + (Y - 0.56) * 2.4)
    img = grey(m)
    put(img, m & (np.abs(X) < 0.3) & (Y < 0.7), (120, 120, 120))
    put(img, m & (np.abs(np.abs(X) - 0.62) < 0.05) & (Y > 0.8), (250, 250, 250))
    return img


def main():
    cols = max(JAWS * len(TONES), HAIRS)
    sheet = np.zeros((N * 4, N * cols, 4), np.uint8)
    for jaw in range(JAWS):
        for tone in range(len(TONES)):
            i = jaw * len(TONES) + tone
            sheet[0:N, i * N:(i + 1) * N] = head(jaw, tone)
    for i in range(HAIRS):
        sheet[N:N * 2, i * N:(i + 1) * N] = hair(i)
    union = skull(0) & skull(1) & skull(2)
    for i in range(BEARDS):
        sheet[N * 2:N * 3, i * N:(i + 1) * N] = beard(i, union)
    sheet[N * 3:N * 4, 0:N] = shoulders()
    ASSETS.mkdir(parents=True, exist_ok=True)
    out = Image.fromarray(sheet, "RGBA")
    out.save(ASSETS / "gridiron_faces.png")
    (ASSETS / "gridiron_faces.lua").write_text(
        "-- Generated by pixel-art/gridiron/faces.py\n"
        f"return {{ size = {N}, jaws = {JAWS}, tones = {len(TONES)}, hairs = {HAIRS}, beards = {BEARDS} }}\n",
        encoding="utf-8", newline="\n")

    def cell(row, i):
        return out.crop((i * N, row * N, (i + 1) * N, (row + 1) * N))

    def tint(im, c):
        a = np.array(im).astype(float)
        for k in range(3):
            a[..., k] = a[..., k] * c[k] / 255
        return Image.fromarray(a.astype(np.uint8), "RGBA")

    colours = [(40, 34, 34), (90, 58, 40), (138, 90, 59), (230, 180, 34), (190, 80, 40), (148, 176, 194)]
    kits = [(177, 62, 83), (37, 113, 121), (59, 93, 201), (230, 180, 34), (56, 183, 100), (41, 54, 111)]
    k, per = 5, 12
    prev = Image.new("RGBA", (per * (N + 2), 3 * (N + 2)), (26, 28, 44, 255))
    rng = np.random.default_rng(7)
    for i in range(per * 3):
        x, y = (i % per) * (N + 2) + 1, (i // per) * (N + 2) + 1
        prev.alpha_composite(tint(cell(3, 0), kits[i % len(kits)]), (x, y))
        prev.alpha_composite(cell(0, int(rng.integers(JAWS * len(TONES)))), (x, y))
        hc = colours[int(rng.integers(len(colours)))]
        if rng.random() < 0.5:
            prev.alpha_composite(tint(cell(2, int(rng.integers(BEARDS))), hc), (x, y))
        prev.alpha_composite(tint(cell(1, int(rng.integers(HAIRS))), hc), (x, y))
    prev.resize((prev.width * k, prev.height * k), Image.NEAREST).save(HERE / "faces_preview.png")


main()
