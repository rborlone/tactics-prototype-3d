"""Genera las texturas del suelo (placas metálicas) para el juego.

Uso:
    python3 tools/make_textures.py <carpeta_salida>

Produce floor_0.png ... floor_3.png (256x256, repetibles por casilla):
    0 = placa lisa con remaches        2 = reja con ranuras
    1 = placa con desgaste y marcas    3 = placa con franja de peligro
Es determinista (semilla fija): volver a ejecutarlo da las mismas imágenes.
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

N = 256
OUT = sys.argv[1] if len(sys.argv) > 1 else "."
BASE = np.array([76, 82, 92], dtype=np.float32)  # gris azulado


def smooth_noise(rng, cells, strength):
    """Ruido suave: una cuadrícula aleatoria pequeña ampliada con interpolación."""
    small = (rng.random((cells, cells)) * 255).astype("uint8")
    big = Image.fromarray(small).resize((N, N), Image.BICUBIC)
    return (np.asarray(big, dtype=np.float32) / 255.0 - 0.5) * strength


def base_plate(rng):
    arr = np.tile(BASE, (N, N, 1))
    arr += smooth_noise(rng, 6, 26)[..., None]          # manchas grandes
    arr += smooth_noise(rng, 48, 14)[..., None]         # grano fino
    arr += (rng.random((N, N, 1)) - 0.5) * 8            # ruido de píxel
    # Suciedad acumulada en los bordes de la placa
    ys, xs = np.mgrid[0:N, 0:N]
    edge = np.minimum(np.minimum(xs, N - 1 - xs), np.minimum(ys, N - 1 - ys)).astype(np.float32)
    arr -= np.clip(1.0 - edge / 28.0, 0, 1)[..., None] * 22
    return arr


def to_image(arr):
    return Image.fromarray(np.clip(arr, 0, 255).astype("uint8"), "RGB")


def draw_frame(img):
    """Ranura marcada alrededor de la placa, con un filo de luz."""
    d = ImageDraw.Draw(img)
    d.rectangle([5, 5, N - 6, N - 6], outline=(28, 30, 36), width=4)
    d.rectangle([9, 9, N - 10, N - 10], outline=(104, 111, 124), width=1)
    d.rectangle([2, 2, N - 3, N - 3], outline=(38, 41, 48), width=2)


def draw_rivets(img):
    d = ImageDraw.Draw(img)
    for cx, cy in ((24, 24), (N - 25, 24), (24, N - 25), (N - 25, N - 25)):
        d.ellipse([cx - 7, cy - 7, cx + 7, cy + 7], fill=(34, 36, 42))
        d.ellipse([cx - 5, cy - 5, cx + 5, cy + 5], fill=(88, 94, 106))
        d.ellipse([cx - 3, cy - 4, cx + 1, cy], fill=(150, 158, 172))


def scratches(img, rng, count):
    layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _ in range(count):
        x, y = rng.integers(14, N - 14, 2)
        ang = rng.random() * np.pi
        ln = rng.integers(10, 46)
        x2, y2 = x + np.cos(ang) * ln, y + np.sin(ang) * ln
        light = rng.random() < 0.55
        col = (190, 198, 212, 70) if light else (18, 20, 24, 90)
        d.line([x, y, x2, y2], fill=col, width=1)
    img.paste(layer, (0, 0), layer)


def plate_variant(seed):
    rng = np.random.default_rng(seed)
    img = to_image(base_plate(rng))
    draw_frame(img)
    draw_rivets(img)
    scratches(img, rng, 14)
    return img


def worn_variant(seed):
    rng = np.random.default_rng(seed)
    arr = base_plate(rng)
    arr -= np.clip(smooth_noise(rng, 5, 90), 0, None)[..., None] * 0.9   # zonas oscuras de grasa
    arr[..., 0] += np.clip(smooth_noise(rng, 7, 60), 0, None) * 0.6      # óxido
    img = to_image(arr)
    draw_frame(img)
    draw_rivets(img)
    scratches(img, rng, 48)
    d = ImageDraw.Draw(img)
    # Marcas de pintura desgastada (flecha direccional)
    d.polygon([(128, 70), (160, 118), (140, 118), (140, 186), (116, 186), (116, 118), (96, 118)],
              fill=(168, 150, 70))
    return img.filter(ImageFilter.GaussianBlur(0.4))


def grate_variant(seed):
    rng = np.random.default_rng(seed)
    img = to_image(base_plate(rng))
    draw_frame(img)
    d = ImageDraw.Draw(img)
    for y in range(34, N - 30, 18):                      # ranuras horizontales
        d.rectangle([34, y, N - 35, y + 9], fill=(16, 17, 21))
        d.line([34, y + 10, N - 35, y + 10], fill=(110, 117, 130), width=1)
    scratches(img, rng, 10)
    return img


def hazard_variant(seed):
    rng = np.random.default_rng(seed)
    img = to_image(base_plate(rng))
    stripe = Image.new("RGB", (N, 40), (200, 160, 30))
    sd = ImageDraw.Draw(stripe)
    for x in range(-60, N + 60, 36):                     # diagonales negras
        sd.polygon([(x, 0), (x + 18, 0), (x + 18 - 40, 40), (x - 40, 40)], fill=(22, 22, 26))
    arr = np.asarray(stripe, dtype=np.float32)
    arr = arr * (0.62 + 0.30 * (rng.random((40, N, 1))))  # pintura desgastada
    img.paste(Image.fromarray(np.clip(arr, 0, 255).astype("uint8"), "RGB"), (0, N - 62))
    draw_frame(img)
    draw_rivets(img)
    scratches(img, rng, 22)
    return img


def main():
    os.makedirs(OUT, exist_ok=True)
    makers = [plate_variant, worn_variant, grate_variant, hazard_variant]
    for i, make in enumerate(makers):
        path = os.path.join(OUT, "floor_%d.png" % i)
        make(1000 + i).save(path)
        print("OK", path)


main()
