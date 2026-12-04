"""Génère l'icône de l'application (Windows .ico, Android mipmaps).

Motif : carré arrondi en dégradé indigo (couleur d'accent de l'appli),
coche blanche et deux traits de note. Usage : python3 tool/make_icon.py (Pillow requis).
"""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
BG_TOP = (122, 122, 240)
BG_BOTTOM = (79, 79, 196)
FG = (255, 255, 255, 255)
FG2 = (255, 255, 255, 179)


def draw(size: int, rounded: bool = True) -> Image.Image:
    k = 8  # suréchantillonnage pour des bords lisses
    s = size * k
    # Dégradé diagonal, découpé par un masque arrondi.
    grad = Image.new("RGBA", (s, s))
    gp = grad.load()
    for y in range(0, s, 4):
        for x in range(0, s, 4):
            t = (x + y) / (2 * s)
            c = tuple(int(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOTTOM))
            for dy in range(4):
                for dx in range(4):
                    if x + dx < s and y + dy < s:
                        gp[x + dx, y + dy] = c + (255,)
    mask = Image.new("L", (s, s), 0)
    md = ImageDraw.Draw(mask)
    if rounded:
        md.rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * 0.24), fill=255)
    else:
        md.ellipse([0, 0, s - 1, s - 1], fill=255)
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    img.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(img)
    w = int(s * 0.085)
    pts = [(s * 0.22, s * 0.45), (s * 0.36, s * 0.59), (s * 0.58, s * 0.31)]
    d.line(pts, fill=FG, width=w, joint="curve")
    for x, y in pts[::2]:
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=FG)
    t = int(s * 0.075)
    for (x1, y), x2 in (((s * 0.67, s * 0.40), s * 0.79), ((s * 0.22, s * 0.72), s * 0.79)):
        layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
        ld = ImageDraw.Draw(layer)
        ld.line([(x1, y), (x2, y)], fill=FG2, width=t)
        for x in (x1, x2):
            ld.ellipse([x - t / 2, y - t / 2, x + t / 2, y + t / 2], fill=FG2)
        img.alpha_composite(layer)
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    big = draw(256)
    big.save(
        ROOT / "windows/runner/resources/app_icon.ico",
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )
    for name, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        draw(px).save(ROOT / f"android/app/src/main/res/mipmap-{name}/ic_launcher.png")
    draw(512).save(ROOT / "docs/captures/icone.png")


if __name__ == "__main__":
    main()
