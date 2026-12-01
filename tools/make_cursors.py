"""Dibuja los cursores del juego en assets/ui/cursor_*.png (48x48, con borde oscuro para verse sobre
cualquier fondo).

Uso:
    python3 tools/make_cursors.py

Necesita Pillow. Se dibuja a 4x y se reduce para que los bordes queden suaves.
"""
import math
import os

from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "ui")
SIZE = 48
K = 4  # sobremuestreo
S = SIZE * K

DARK = (8, 10, 14, 235)
LIGHT = (236, 242, 250, 255)
CYAN = (90, 200, 255, 255)
ORANGE = (240, 150, 60, 255)
RED = (255, 70, 60, 255)
GREEN = (110, 230, 140, 255)


def canvas():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


def p(x, y):
    return (x * K, y * K)


def save(img, name):
    img.resize((SIZE, SIZE), Image.LANCZOS).save(os.path.join(OUT, "cursor_%s.png" % name))


def ring(d, cx, cy, r, width, color, gaps=0, gap_deg=0.0, rot=0.0):
    """Anillo; con gaps, lo corta en arcos."""
    box = [(cx - r) * K, (cy - r) * K, (cx + r) * K, (cy + r) * K]
    if gaps == 0:
        d.ellipse(box, outline=color, width=int(width * K))
        return
    step = 360.0 / gaps
    for i in range(gaps):
        a0 = rot + i * step + gap_deg / 2
        d.arc(box, a0, a0 + step - gap_deg, fill=color, width=int(width * K))


def outlined(draw_fn):
    """Dibuja la forma dos veces: gruesa y oscura de borde, fina y de color encima."""
    img = canvas()
    d = ImageDraw.Draw(img)
    draw_fn(d, True)
    draw_fn(d, False)
    return img


def arrow():
    pts = [(3, 3), (3, 35), (11, 27), (17, 40), (22, 38), (16, 25), (27, 25)]

    def f(d, edge):
        poly = [p(x, y) for x, y in pts]
        if edge:
            d.polygon(poly, fill=DARK)
            d.line(poly + [poly[0]], fill=DARK, width=5 * K, joint="curve")
        else:
            d.polygon(poly, fill=LIGHT)
            d.line([p(5, 8), p(5, 28)], fill=ORANGE, width=2 * K)  # filo de color
    return outlined(f)


def crosshair(color):
    c = SIZE / 2

    def f(d, edge):
        w = 5.5 if edge else 2.5
        col = DARK if edge else color
        ring(d, c, c, 13, w, col, gaps=4, gap_deg=40, rot=0)
        for a in range(4):
            ang = math.radians(a * 90)
            x0, y0 = c + math.cos(ang) * 8, c + math.sin(ang) * 8
            x1, y1 = c + math.cos(ang) * 21, c + math.sin(ang) * 21
            d.line([p(x0, y0), p(x1, y1)], fill=col, width=int(w * K))
        r = 2.6 if edge else 1.6
        d.ellipse([(c - r) * K, (c - r) * K, (c + r) * K, (c + r) * K], fill=col)
    return outlined(f)


def move():
    c = SIZE / 2

    def f(d, edge):
        w = 5.0 if edge else 2.4
        col = DARK if edge else CYAN
        # rombo de destino en el suelo y chevrones que apuntan hacia él
        d.ellipse([(c - 12) * K, (c + 4) * K, (c + 12) * K, (c + 14) * K], outline=col, width=int(w * K))
        for dy in (-14, -6):
            d.line([p(c - 7, c + dy), p(c, c + dy + 6), p(c + 7, c + dy)], fill=col, width=int(w * K), joint="curve")
    return outlined(f)


def forbidden():
    c = SIZE / 2

    def f(d, edge):
        w = 5.5 if edge else 3.0
        col = DARK if edge else RED
        ring(d, c, c, 11, w, col)
        o = 11 * math.cos(math.radians(45))
        d.line([p(c - o, c + o), p(c + o, c - o)], fill=col, width=int(w * K))
    return outlined(f)


def drag():
    c = SIZE / 2

    def f(d, edge):
        w = 5.0 if edge else 2.4
        col = DARK if edge else LIGHT
        for a in range(4):
            ang = math.radians(a * 90)
            ux, uy = math.cos(ang), math.sin(ang)
            vx, vy = -uy, ux
            tip = (c + ux * 18, c + uy * 18)
            d.line([p(c + ux * 5, c + uy * 5), p(*tip)], fill=col, width=int(w * K))
            d.line([p(tip[0] - ux * 6 + vx * 5, tip[1] - uy * 6 + vy * 5), p(*tip),
                    p(tip[0] - ux * 6 - vx * 5, tip[1] - uy * 6 - vy * 5)], fill=col, width=int(w * K), joint="curve")
        r = 3.2 if edge else 2.0
        d.ellipse([(c - r) * K, (c - r) * K, (c + r) * K, (c + r) * K], fill=col if not edge else DARK)
    return outlined(f)


def main():
    os.makedirs(OUT, exist_ok=True)
    save(arrow(), "flecha")
    save(move(), "mover")
    save(crosshair(RED), "atacar")
    save(crosshair(GREEN), "habilidad")
    save(forbidden(), "bloqueado")
    save(drag(), "arrastrar")
    print("OK cursores en", os.path.abspath(OUT))


main()
