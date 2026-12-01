"""Génère l'icône de l'application (Windows .ico, Android mipmaps).

Motif : carré arrondi gris anthracite, coche blanche et deux traits de
note. Usage : python3 tool/make_icon.py (Pillow requis).
"""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
BG = (42, 42, 46, 255)
FG = (245, 245, 242, 255)
FG2 = (168, 168, 172, 255)


def draw(size: int, rounded: bool = True) -> Image.Image:
    k = 8  # suréchantillonnage pour des bords lisses
    s = size * k
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if rounded:
        d.rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * 0.24), fill=BG)
    else:
        d.ellipse([0, 0, s - 1, s - 1], fill=BG)
    w = int(s * 0.085)
    pts = [(s * 0.22, s * 0.45), (s * 0.36, s * 0.59), (s * 0.58, s * 0.31)]
    d.line(pts, fill=FG, width=w, joint="curve")
    for x, y in pts[::2]:
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=FG)
    t = int(s * 0.075)
    for (x1, y), x2 in (((s * 0.67, s * 0.40), s * 0.79), ((s * 0.22, s * 0.72), s * 0.79)):
        d.line([(x1, y), (x2, y)], fill=FG2, width=t)
        for x in (x1, x2):
            d.ellipse([x - t / 2, y - t / 2, x + t / 2, y + t / 2], fill=FG2)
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
